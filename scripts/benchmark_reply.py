#!/usr/bin/env python3
"""Measure real localhost triage idle vs concurrent bounded Qwen drafting."""
import argparse
import json
from pathlib import Path
import sys
import threading
import time
import urllib.error
import urllib.request

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import numpy as np
from chat_server_mlx import AxonServer, PRESETS
from mlx_engine.schema_generator import _get_llm, get_loaded_llm
from mlx_engine.reply_generator import MODEL_ID


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--runs', type=int, default=100)
    parser.add_argument('--output', default='/tmp/axon-reply-benchmark.json')
    args = parser.parse_args()
    server = AxonServer(('127.0.0.1', 0))
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    base = f'http://127.0.0.1:{server.server_port}'
    def post(path, payload):
        data = json.dumps(payload).encode()
        request = urllib.request.Request(base + path, data=data, headers={'Content-Type': 'application/json'})
        start = time.perf_counter()
        with urllib.request.urlopen(request, timeout=45) as response:
            result = json.load(response)
        return (time.perf_counter() - start) * 1000, result
    message = 'We were charged twice for March. Please review the duplicate charge and refund it.'
    payload = {'message': message, 'questions': PRESETS['demo_triage']['questions']}
    stop = threading.Event()
    drafts, errors = [], []
    background = None
    try:
        pair = server.gpu.run(lambda: _get_llm(MODEL_ID), priority=1)
        cached = server.gpu.run(lambda: get_loaded_llm(MODEL_ID))
        assert cached[0] is pair[0] and cached[1] is pair[1]
        for _ in range(20): post('/api/predict', payload)
        _, prediction = post('/api/predict', payload)
        reply_payload = {'message': message, 'answers': prediction['answers'], 'tone': 'professional'}
        Path('/tmp/laya-reply-request.json').write_text(json.dumps(reply_payload, indent=2))
        # One real endpoint warmup, including prompt prefill and decode.
        _, smoke = post('/api/reply/draft', reply_payload)
        def measure():
            elapsed, result = post('/api/predict', payload)
            assert result['answers'] == prediction['answers']
            return {'http_ms': elapsed, 'server_ms': result['latency_ms']}
        idle = []
        for _ in range(args.runs):
            idle.append(measure())
            time.sleep(.01)
        def generate():
            while not stop.is_set():
                try:
                    elapsed, result = post('/api/reply/draft', reply_payload)
                    drafts.append({'http_ms': elapsed, 'draft': result['draft']})
                except Exception as error:
                    errors.append(str(error)); stop.set()
        background = threading.Thread(target=generate, daemon=True)
        background.start()
        concurrent = []
        deadline = time.monotonic() + 90
        while len(concurrent) < args.runs:
            if errors or time.monotonic() > deadline:
                raise RuntimeError(f'Concurrent measurement failed: {errors}')
            # Record only requests beginning and ending while a draft owns its slot.
            if server.replies._slot._value != 0:
                time.sleep(.001); continue
            row = measure()
            if server.replies._slot._value == 0:
                concurrent.append(row)
            time.sleep(.01)  # Identical pacing gives background generation GPU turns.
        stop.set(); background.join(timeout=40)
        def summarize(rows):
            return {key: {'median': float(np.median([r[key] for r in rows])),
                          'p95': float(np.percentile([r[key] for r in rows], 95))}
                    for key in ('http_ms', 'server_ms')}
        report = {'runs_per_condition': args.runs, 'warmup': 20, 'triage_batch': 2,
                  'triage_shape': list(server.gpu.run(lambda: server.agent.batch({'body': message}, payload['questions'])[2]['input_ids'].shape)),
                  'idle': summarize(idle), 'during_draft': summarize(concurrent),
                  'drafts_completed': len(drafts), 'drafts': drafts, 'errors': errors,
                  'smoke': smoke, 'shared_model_identity_verified': True,
                  'prefill_chunk_tokens': 32, 'decode_chunk_tokens': 1,
                  'idle_samples': idle, 'concurrent_samples': concurrent}
        Path(args.output).write_text(json.dumps(report, indent=2))
        print(json.dumps({k: v for k, v in report.items() if k not in ('idle_samples', 'concurrent_samples', 'drafts')}, indent=2))
    finally:
        stop.set()
        if background: background.join(timeout=35)
        server.shutdown(); server.server_close(); thread.join()


if __name__ == '__main__': main()
