#!/usr/bin/env python3
"""Synchronized component profiling; no engine changes or new compilation.

K=1 bypasses public question validation solely to exercise the model fallback.
Component synchronization changes scheduling: use unfenced totals for user latency.
"""
import argparse
import inspect
import json
import os
from pathlib import Path
import sys
import textwrap
import threading
import time
import urllib.request
from http.server import HTTPServer

os.environ.setdefault('MLX_ENABLE_TF32', '0')
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import mlx.core as mx
import numpy as np
import mlx_engine as engine
from mlx_engine.rendering import build_sequence


def stats(values):
    return {'median': float(np.median(values)), 'p95': float(np.percentile(values, 95))}


def postprocessor():
    # Execute the current predict() serialization unchanged, without duplicating
    # its policy here. The prefix (batch, forward, action softmax) is timed below.
    source = textwrap.dedent(inspect.getsource(engine.MLXAgent.predict))
    tail = source[source.index('    logits=np.array(logits);'):]
    namespace = dict(vars(engine))
    exec('def post(self, questions, qs, items, logits, acts):\n' + tail, namespace)
    return namespace['post']


def inputs(agent, state, questions, single):
    if not single:
        return agent.batch(state, questions)
    # Same packing as MLXAgent.batch, but without its K>=2 validation.
    qs = [{'t': 'choice', 'ins': q['instructions'], 'crit': q['criteria']}
          for q in questions.values()]
    items = [build_sequence(agent.tok, state, q, agent.cfg['max_len'],
                            agent.cfg['head_max_len']) for q in qs]
    n, length = len(items), max(len(s) for s, _ in items)
    ids = np.full((n, length), agent.tok.pad_token_id, np.int32)
    mask = np.zeros((n, length), bool)
    positions = np.zeros((n, 1), np.int32)
    for i, (seq, markers) in enumerate(items):
        assert len(markers) == 1
        ids[i, :len(seq)] = seq
        mask[i, :len(seq)] = True
        positions[i] = markers
    return qs, items, dict(input_ids=mx.array(ids), attention_mask=mx.array(mask),
                          marker_pos=mx.array(positions), marker_mask=mx.ones((n, 1), dtype=mx.bool_),
                          qtype=mx.zeros((n,), dtype=mx.int32))


def fixture(agent, length, batch, k):
    # Real department labels, short instructions to fit the 32-token case.
    labels = ['billing', 'technical', 'sales', 'other'][:k]
    questions = {f'q{i}': {'type': 'choice', 'instructions': 'Department?',
                           'criteria': dict.fromkeys(labels)} for i in range(batch)}
    q = {'t': 'choice', 'ins': 'Department?', 'crit': dict.fromkeys(labels)}
    for n in range(length + 1):
        state = 'refund' + ' payment' * n
        seq, _ = build_sequence(agent.tok, state, q, agent.cfg['max_len'], agent.cfg['head_max_len'])
        if len(seq) == length:
            return state, questions
    raise RuntimeError(f'Cannot construct exact length {length}')


def forward_profile(model, b, measure):
    h = measure('embedding', lambda: model.encoder.embeddings(b['input_ids']))
    mask = b['attention_mask']
    for layer in model.encoder.layers:
        normed = measure('encoder_mlp_norm_residual', lambda: layer.attn_norm(h))
        attention = measure('encoder_attention', lambda: layer.attn(normed, mask))
        def rest():
            x = h + attention
            return x + layer.mlp(layer.mlp_norm(x))
        h = measure('encoder_mlp_norm_residual', rest)
    h = measure('encoder_mlp_norm_residual', lambda: model.encoder.final_norm(h))
    h = measure('head_other', lambda: h + model.type_emb(b['qtype'])[:, None, :])
    for layer in model.head.layers:
        normed = measure('head_mlp_norm_residual', lambda: layer.norm1(h))
        attention = measure('head_attention', lambda: layer.self_attn(normed, mask))
        def rest():
            x = h + attention
            return x + layer.linear2(mx.maximum(layer.linear1(layer.norm2(x)), 0))
        h = measure('head_mlp_norm_residual', rest)
    def decision():
        m = mx.take_along_axis(h, b['marker_pos'][:, :, None], axis=1)
        logits = mx.where(b['marker_mask'], model.scorer(m).squeeze(-1).astype(mx.float32), -1e4)
        p = mx.softmax(logits, axis=-1)
        k = mx.maximum(b['marker_mask'].sum(-1), 2).astype(mx.float32)
        ent = -(p * mx.log(mx.maximum(p, 1e-9))).sum(-1) / mx.log(k)
        if p.shape[-1] >= 2:
            top = mx.sort(p, axis=-1)[:, -2:]
            top1, gap = top[:, -1], top[:, -1] - top[:, -2]
        else:
            top1 = p[:, -1]
            gap = top1
        feats = mx.stack([top1, gap, ent, k / 255.0], axis=-1)
        acts = model.act_head(mx.concatenate([h[:, 0], feats], axis=-1))
        return logits, mx.softmax(acts.astype(mx.float32), axis=-1)
    return measure('head_decision', decision)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--checkpoint', default='multilingual')
    parser.add_argument('--warmup', type=int, default=20)
    parser.add_argument('--runs', type=int, default=200)
    parser.add_argument('--output', default='/tmp/laya-profile.json')
    args = parser.parse_args()
    agent = engine.load(args.checkpoint)
    post = postprocessor()
    report = {'mlx_version': mx.__version__, 'checkpoint': str(agent.path),
              'warmup': args.warmup, 'runs': args.runs, 'cases': []}
    for batch, length in [(1, 32), (1, 113), (1, 300), (1, 512), (4, 113)]:
        for k in (1, 4):
            state, questions = fixture(agent, length, batch, k)
            def prepare():
                result = inputs(agent, state, questions, k == 1)
                mx.eval(result[2])
                return result
            qs, items, b = prepare()
            assert b['input_ids'].shape == (batch, length)
            # Confirm the instrumented decomposition matches the original graph.
            def evaluate(name, fn):
                result = fn()
                mx.eval(result)
                return result
            expected = agent.model(**b)
            mx.eval(expected)
            actual = forward_profile(agent.model, b, evaluate)
            np.testing.assert_allclose(np.array(actual[0]), np.array(expected[0]), rtol=1e-5, atol=1e-5)
            np.testing.assert_allclose(np.array(actual[1]), np.array(mx.softmax(expected[1], axis=-1)), rtol=1e-5, atol=1e-5)
            reference = post(agent, questions, qs, items, *actual)
            if k == 4:
                assert reference == agent.predict(state, questions)
            rows = []
            for run in range(args.warmup + args.runs):
                row = {}
                def measure(name, fn):
                    start = time.perf_counter_ns()
                    result = fn()
                    mx.eval(result)
                    row[name] = row.get(name, 0) + (time.perf_counter_ns() - start) / 1e6
                    return result
                def segmented():
                    start = time.perf_counter_ns()
                    # prepare() evaluates every produced array within this section.
                    t = time.perf_counter_ns()
                    qs, items, b = prepare()
                    row['tokenize_pack'] = (time.perf_counter_ns() - t) / 1e6
                    logits, acts = forward_profile(agent.model, b, measure)
                    t = time.perf_counter_ns()
                    result = post(agent, questions, qs, items, logits, acts)
                    mx.eval(logits, acts)
                    row['post_python'] = (time.perf_counter_ns() - t) / 1e6
                    row['segmented_total'] = (time.perf_counter_ns() - start) / 1e6
                    return result
                def normal():
                    start = time.perf_counter_ns()
                    if k == 4:
                        result = agent.predict(state, questions)
                    else:
                        qs, items, b = inputs(agent, state, questions, True)
                        logits, acts = agent.model(**b)
                        acts = mx.softmax(acts.astype(mx.float32), axis=-1)
                        mx.eval(logits, acts)
                        result = post(agent, questions, qs, items, logits, acts)
                    mx.eval()  # predict already evaluates its returned tensor dependencies.
                    row['normal_total'] = (time.perf_counter_ns() - start) / 1e6
                    return result
                # Alternate order to reduce systematic thermal/order bias.
                if run % 2:
                    ordinary, profiled = normal(), segmented()
                else:
                    profiled, ordinary = segmented(), normal()
                assert ordinary == profiled
                if run >= args.warmup:
                    rows.append(row)
            summary = {name: stats([r[name] for r in rows]) for name in rows[0]}
            fractions = [(r['encoder_mlp_norm_residual'] + r['head_mlp_norm_residual']) / r['segmented_total'] for r in rows]
            case = {'batch': batch, 'length': length, 'k': k, 'ms': summary,
                    'target_fraction_segmented': stats(fractions)}
            report['cases'].append(case)
            Path(args.output).write_text(json.dumps(report, indent=2))
            print(json.dumps(case), flush=True)
    # Exercise the actual server Handler with the same resident model. No server
    # source changes, no dependency on whether the app has started its service.
    from chat_server_mlx import Handler, PRESETS
    server = HTTPServer(('127.0.0.1', 0), Handler)
    server.agent, server.checkpoint = agent, args.checkpoint
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    payload = {'state': {'body': 'I was charged twice. Please refund the duplicate payment.'},
               'questions': PRESETS['demo_triage']['questions']}
    http_rows, prediction_rows, direct_rows = [], [], []
    try:
        for run in range(args.warmup + args.runs):
            start = time.perf_counter_ns()
            data = json.dumps(payload).encode()
            request = urllib.request.Request(f'http://127.0.0.1:{server.server_port}/api/predict', data=data,
                                             headers={'Content-Type': 'application/json'})
            with urllib.request.urlopen(request, timeout=30) as response:
                result = json.load(response)
            elapsed = (time.perf_counter_ns() - start) / 1e6
            start = time.perf_counter_ns()
            direct = agent.predict(**payload)
            mx.eval()
            direct_ms = (time.perf_counter_ns() - start) / 1e6
            assert direct['answers'] == result['answers']
            if run >= args.warmup:
                http_rows.append(elapsed)
                prediction_rows.append(result['latency_ms'])
                direct_rows.append(direct_ms)
    finally:
        server.shutdown()
        server.server_close()
        thread.join()
    _, server_items, server_batch = agent.batch(**payload)
    report['http'] = {'client_e2e': stats(http_rows), 'server_predict': stats(prediction_rows),
                      'direct_predict': stats(direct_rows),
                      'client_minus_server': stats(np.array(http_rows) - prediction_rows),
                      'batch_shape': list(server_batch['input_ids'].shape),
                      'unpadded_lengths': [len(s) for s, _ in server_items]}
    Path(args.output).write_text(json.dumps(report, indent=2))
    print(json.dumps({'http': report['http']}), flush=True)


if __name__ == '__main__':
    main()
