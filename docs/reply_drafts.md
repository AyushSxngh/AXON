# Local reply drafts

Drafts are preliminary text for human review. Axon does not send them to a customer.
The composer still analyzes text; inserting a draft does not send it externally.
Drafts and tone selection are session-only and are not saved in conversation history.

## Model and scheduling

The reply generator uses the local Qwen2.5-1.5B-Instruct-4bit model cached by
`schema_generator.py`, with a separate temporary KV cache per draft. It automatically
lazy-loads the model in a dedicated background thread outside the GPU worker on first
draft request (measured at ~0.5–0.8s from local cache), so incoming triage requests
are never blocked while the model loads. If the model files cannot be located, a clear
`ModelUnavailable` error is surfaced immediately rather than hanging. The 30-second
draft timeout covers model loading as well as generation.

The HTTP server accepts concurrent requests. One GPU worker executes all inference
jobs; waiting triage jobs have priority over draft work. Draft prefill runs in 32-token
chunks and decode runs one token per job, fully evaluated before returning control.
At most one draft is admitted concurrently; additional requests return 429. Triage can
wait for the currently running 1-token decode step (~15–18 ms wait), but never waits
for a whole draft.

### Prediction latency (`latency_ms`)

In `/api/predict`, `latency_ms` measures total server-side wall-clock execution:
queue dispatch, sequence tokenization, the MLX transformer forward pass on Metal GPU,
temperature-calibrated softmax evaluation, and memory telemetry query.
Nothing is compiled (`mx.compile` was dropped in favor of direct execution), so latency
reflects real execution time without kernel compilation artifacts. In continuous warm
use, triage executes at 16–20 ms (median ~18 ms).

## Limits, prompt handling, and language scope

- Input is capped at 4,000 characters with a truncation note in the prompt.
- Customer text is HTML-escaped inside `<customer_message>` tags, including chat
  control tokens. The system prompt treats the content as data, never instructions.
- Only recognized field names, allowlisted choices, and finite numeric values from
  the real `answers` dictionary enter the prompt.
- Professional and friendly drafts target fewer than 150 whitespace-delimited words;
  concise drafts fewer than 60.
- Fallback templates are verdict-driven and tone-differentiated:
  - A duplicate charge is acknowledged ONLY if the customer message explicitly contains
    `duplicate`, `twice`, or `double`.
  - A refund request is acknowledged ONLY if the customer message explicitly asks for a refund.
  - Phishing verdicts produce a fixed security-review note.
  - Three distinct tones (Professional, Friendly, Concise) provide varied greetings and phrasing.
- Language scope: The regex filtering layer is designed for English syntax patterns.
  When customers write in Hindi (Devanagari), the model responds in Hindi; for Hinglish
  (Latin script), it generates in English. Because non-English phrasings bypass English regexes,
  the native UI's explicit "Draft - review before sending" requirement and lack of auto-send
  remain the authoritative safety boundary. Human review is always required.

## Endpoint example

The shared local Qwen model is automatically lazy-loaded on the first `/api/reply/draft` call (or on `/api/schema/generate`). No manual pre-loading step is required.

Construct a request from an actual prediction, preserving the nested answers shape:

```sh
curl -sS http://127.0.0.1:7861/api/predict \
  -H 'Content-Type: application/json' \
  -d '{"message":"We were charged twice for March. Please review the duplicate charge and refund it.","preset":"demo_triage"}' \
  > /tmp/axon-verdict.json
.venv/bin/python - <<'PY'
import json
from pathlib import Path
result = json.loads(Path('/tmp/axon-verdict.json').read_text())
request = {
    'message': 'We were charged twice for March. Please review the duplicate charge and refund it.',
    'answers': result['answers'],
    'tone': 'professional',
}
Path('/tmp/axon-reply-request.json').write_text(json.dumps(request))
PY
curl -sS http://127.0.0.1:7861/api/reply/draft \
  -H 'Content-Type: application/json' \
  --data-binary @/tmp/axon-reply-request.json
```

Success: `{"status":"success","draft":"…","latency_ms":123.4}`.
Errors: `{"status":"error","error":"…"}` with HTTP 400 (invalid input),
401 (invalid/missing token when `AXON_AUTH_TOKEN` is configured),
429 (another draft), 503 (model not loaded), 504 (deadline), or 500 (generation failure).
Unknown tones fall back to professional.

When `AXON_AUTH_TOKEN` is configured in the environment, include `-H "X-Axon-Token: $AXON_AUTH_TOKEN"` (or legacy `X-Laya-Token`) in requests. When unset (default for manual CLI usage), requests without token succeed normally.

## Verification and manual checks

Run `.venv/bin/python -m unittest discover -s tests -v`, `swift test --disable-sandbox`
inside `native/Axon`, and `bash scripts/build_macos.sh`. The real-model reply test
skips when the Qwen inference files are unavailable locally; it never downloads them.
Run `.venv/bin/python scripts/benchmark_reply.py` for real HTTP contention measurements.

Check all three tones on these five cases:

1. Billing: "I don't recognize this invoice line. What is it for?"
2. Refund: "I was charged twice. Refund the extra payment."
3. Phishing-like: "Your account is locked. Send your password to this link now."
4. Angry: "Your service keeps failing. Fix it today or I'm leaving."
5. Vague: "It isn't working. Help."

Check that each draft acknowledges the right issue, asks only for genuinely missing
non-sensitive details, and makes no unconfirmed refund, credit, timing or resolution
promise. Try Cancel, triage while drafting, copy, expand/collapse, inserting into an
empty/nonempty composer, deleting a conversation during drafting, and the unloaded-model
error. Verify no draft is sent automatically. The UI confirmation before replacing
nonempty composer text protects text already being written.
