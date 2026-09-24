# AXON for macOS

A native SwiftUI + AppKit application with a resident Python MLX decision engine. The app uses no HTML, CSS, WebView, or Electron. Existing PyTorch files remain available for reference and fallback by explicit choice.

## Run on this Mac

Open `dist/AXON.app` after building:

```sh
python3 -m venv .venv
.venv/bin/python -m pip install -r requirements-mlx.txt
bash scripts/build_macos.sh
open dist/AXON.app
```

Requires Apple Silicon, macOS 14+, and Xcode with the macOS 26+ SDK to compile Liquid Glass. Native glass is used on macOS 26+; older systems use native materials. System font, SF Symbols, semantic colors, native toolbar, sidebar, menus, settings and accessibility controls are used throughout. Reduced Motion disables custom scroll/pane animations.

The build stores this repository's location in the app bundle. The app starts `.venv/bin/python chat_server_mlx.py` automatically, loads the multilingual model, and connects only to `127.0.0.1:7861`. Change the repository location in **AXON → Settings** if you move it. Quit the app to stop the service it launched. An independently running service is left alone.

You do not need to start the server manually for normal use. The sidebar shows engine status and a native **Start Engine** or **Restart Engine** button. If the repository has moved, **Choose Project Folder…** appears there. The app also tries to restart a failed engine. Its HTTP endpoint is a loopback bridge between SwiftUI and the Python MLX runtime; it is not a remote chat service and the app does not send messages to a cloud endpoint.

This is a locally signed development application. It currently needs the repository, Python environment and model cache; it is not a self-contained, notarized distribution. No paid signing credentials are needed for this local build.

## System Integration & Security (Stage 4)

AXON integrates directly into macOS workflows through native system hooks:

- **Menu Bar HUD**: A waveform icon in the system status bar provides instant access to a compact Quick Triage HUD (`NSPopover` owned by `AppDelegate`). The popover shares the exact same interface across the menu bar icon, global hotkey, deep links, and Services menu.
- **Global Hotkey (`Control + Option + L`)**: Toggle the Quick Triage HUD from any application using Carbon's `RegisterEventHotKey` API. Works with ad-hoc code signing without requiring Accessibility permissions (`AXIsProcessTrusted`). Configurable presets (`⌃⌥L`, `⌃⌘L`, `⌥⇧L`, `⌃⌥T`, `Disabled`) in **AXON → Settings**, displaying an inline error if conflict occurs.
- **URL Scheme (`axon://triage?text=...`)**: Launch quick triage via deep links (e.g. `open "axon://triage?text=Need%20help%20with%20billing"`). Queries are percent-decoded, capped at 2,000 characters, unknown hosts/parameters are ignored, and links never trigger auto-drafting or exports. (Legacy `laya://triage` links are also accepted).
- **macOS Services ("Triage with AXON")**: Highlight text in any application (Safari, Mail, Notes, Slack), right-click, and select **Services → Triage with AXON** to open the HUD with the selection triaged.
- **Per-Session Auth Token (`AXON_AUTH_TOKEN`)**: When launched by AXON, the app generates a cryptographically secure 16-byte random token (`SecRandomCopyBytes`) passed via the `AXON_AUTH_TOKEN` environment variable (never on the CLI, preventing leaks in `ps`). The client transmits this in `X-Axon-Token` (with fallback to `X-Laya-Token`) for all inference requests. The server keeps this token optional so manual CLI runs, curl scripts, and tests continue to work without a token.
- **Host Header & CORS Isolation**: The HTTP server enforces that `Host` headers match `127.0.0.1` or `localhost`, strictly binds to loopback, sends no permissive CORS headers, and rejects browser `Origin` headers to protect against DNS rebinding and cross-site scripting.
- **Process Lifecycle & Port Conflict**: A background parent watcher thread in Python monitors `os.getppid()`. If AXON quits normally or is force-killed (`kill -9`), the engine terminates immediately. If port 7861 is occupied, AXON detects whether an existing engine is ours, selects an alternative port (e.g. 7862), or reports a clear error.

## Model weights

The repository's 134-byte `model.safetensors` files are Git LFS pointers. The loader uses real local weights when available, otherwise the existing Hugging Face cache. It does not download at inference time.

For a new machine, download only the multilingual checkpoint:

```sh
.venv/bin/python -c "from huggingface_hub import snapshot_download; snapshot_download('convaiinnovations/laya', allow_patterns=['multilingual/*'])"
```

Native safetensors loading avoids PyTorch during normal inference. Encoder architecture, GLU, global/local RoPE, padding masks, the ReLU transformer decision head, marker scores, act head, temperature calibration and typed answer format follow the original model. The multilingual checkpoint is the validated target. Other architecture-compatible checkpoints can be selected in the Python API but require their own parity run.

```python
from mlx_engine import load
agent = load('multilingual')
result = agent.predict({'body': 'Please refund the duplicate charge.'}, {
    'refund': {'type': 'noul', 'instructions': 'Does the user request a refund?'}
})
```

Full float32 weights and `MLX_ENABLE_TF32=0` are the defaults. Set this environment variable before importing MLX in a larger application. [MLX precision documentation](https://ml-explore.github.io/mlx/build/html/usage/precision.html) explains why float32 tensors alone do not guarantee full-precision matrix products. Quantized inference is not enabled. Performance projections from the original proposal are not measured results.

Optional conversion, keeping safetensors and strict parameter validation:

```sh
.venv/bin/python -m mlx_engine.convert_weights --checkpoint multilingual --output converted/multilingual
.venv/bin/python chat_server_mlx.py --checkpoint converted/multilingual
```

`--dtype float16` or `bfloat16` is an explicit conversion option, not a parity guarantee. Validate converted checkpoints independently.

## Native workspace

- Saved conversations, four workflows, and example messages.
- Delete a saved conversation with the sidebar trash button or its context menu. The app asks for confirmation before removing local messages.
- Build custom Yes/No, choice, and ordered-score questions in the Schema inspector. Custom questions stay with their conversation after relaunch.
- Structured choice, score and yes/no results with confidence and expandable probabilities.
- Binary decisions show Yes or No, the probability of Yes, and confidence in the more likely outcome. Other confidence bars show distribution certainty. Confidence is a model signal, not a measured chance that a decision is correct.
- Schema editor and raw JSON inspector with copy support.
- Measured request latency, token usage and MLX allocation telemetry.
- Automatic connection polling; engine restart and folder selection in Settings.
- Light, dark and system appearance; five semantic accent selections.
- ⌘Return to analyze, ⌘N for a new conversation, ⌘K to clear, ⌘1–4 for workflows.

### Give AXON your own questions

1. Select **Schema** in the right inspector. Choose **Start blank** if you want only your own questions; otherwise the builder adds to the selected workflow.
2. Click **Add Question…**. Give it a short ID such as `refund_requested`, then write a specific instruction such as “Does the message in `body` explicitly request a refund?”
3. Choose **Yes or No**, **Choose one**, or **Ordered score**. For choices, enter one `name | meaning` per line. For scores, enter one level per line from lowest to highest.
4. Paste the message into the chat composer and click Analyze. The saved question set is reused for later messages in that conversation.

The JSON editor remains available for advanced question schemas. Example:

```json
{
  "department": {
    "type": "choice",
    "instructions": "Which team should handle the message in body?",
    "criteria": {
      "billing": "payments and refunds",
      "technical": "bugs and outages",
      "other": "anything else"
    }
  },
  "refund_requested": {
    "type": "noul",
    "instructions": "Does body explicitly ask for a refund?"
  }
}
```

The UI presents decision results; it is not a generative language-model chat. Conversation history is stored locally in `~/Library/Application Support/Axon/conversations.json` (auto-migrated from `Laya`). Service logs are in the same folder as `engine.log`. MLX allocation telemetry is GPU-managed allocation, not whole-process RSS or GPU utilization.

## Validation

```sh
# Needs the existing PyTorch/Transformers environment for comparison only
.venv/bin/python scripts/verify_mlx.py
.venv/bin/python -m unittest discover -s tests -v
bash scripts/build_macos.sh
```

Verification covers choice, score, noul, French, Hindi, padding, and a long input that exercises sliding attention. It compares raw model outputs and final answers, then measures warm MLX end-to-end latency. The precision test uses a real checkpoint, not mocked answers.

Focused regression checks also cover 12-option temperature clamping, invalid temperature fallback, one-marker model inputs, structured criteria, and decoding of older saved binary answers in SwiftUI. The app applies Laya's `[0.5, 5.0]` temperature policy; any adjusted checkpoint value emits a warning because confidence for that entry has not been established as calibrated.

Apple design references: [Liquid Glass in SwiftUI](https://developer.apple.com/documentation/swiftui/view/glasseffect(_:in:)) and [Build a SwiftUI app with the new design](https://developer.apple.com/videos/play/wwdc2025/323/).

### Measured on this Mac

The five-case report is saved in `validation-mlx.json`: maximum probability difference from PyTorch was **8.53e-6**, model load **486.61 ms**, and warm two-question triage **16.62 ms** (10 iterations). Long-input latency grows with sequence length; the 1,728-character guardrails case took **265.77 ms**. These are engineering smoke benchmarks, not accuracy evaluation on a representative dataset.

The original proposal's strict **absolute raw-logit error < 1e-4** was not met: maximum raw error was **0.006104** on large action logits. Validation instead reports this explicitly and requires both `rtol=1e-4, atol=1e-4` for raw outputs and absolute probability error < 1e-4. Final choice labels agreed in all cases. No claim of dataset-wide 100% accuracy is made.
