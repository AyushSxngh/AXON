"""Response contract test with stub MLX; no GPU or model load needed."""
import io
import json
import types
import unittest
from unittest.mock import Mock, patch

from chat_server_mlx import Handler


class TelemetryTests(unittest.TestCase):
    def test_predict_preserves_verdict_and_adds_memory_in_megabytes(self):
        original = {'model': 'laya-mlx', 'answers': {'refund_requested': {'type': 'noul', 'noul': .9}},
                    'usage': {'input_tokens': 20, 'output_tokens': 0}}
        for endpoint in ('/api/predict', '/v1/systemone'):
            with self.subTest(endpoint=endpoint):
                handler = Handler.__new__(Handler)
                handler.path = endpoint
                body = json.dumps({'message': 'Refund please'}).encode()
                handler.headers = {'Content-Length': str(len(body))}
                handler.rfile = io.BytesIO(body)
                handler.server = types.SimpleNamespace(agent=types.SimpleNamespace(predict=Mock(return_value=dict(original))))
                handler.reply = Mock()
                core = types.ModuleType('mlx.core')
                core.get_active_memory = Mock(return_value=123_400_000)
                core.get_peak_memory = Mock(return_value=234_500_000)
                mlx = types.ModuleType('mlx')
                mlx.core = core
                with patch.dict('sys.modules', {'mlx': mlx, 'mlx.core': core}):
                    handler.do_POST()
                status, response = handler.reply.call_args.args
                self.assertEqual(status, 200)
                for key, value in original.items():
                    self.assertEqual(response[key], value)
                self.assertEqual(response['status'], 'success')
                self.assertGreaterEqual(response['latency_ms'], 0)
                self.assertEqual(response['active_memory_mb'], 123.4)
                self.assertEqual(response['peak_memory_mb'], 234.5)
