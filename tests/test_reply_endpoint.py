import io
import json
import types
import unittest
from unittest.mock import Mock
from chat_server_mlx import Handler
from mlx_engine.reply_generator import ModelUnavailable, DraftBusy, DraftCancelled


class ReplyEndpointTests(unittest.TestCase):
    def handler(self, payload):
        handler = Handler.__new__(Handler)
        handler.path = '/api/reply/draft'
        raw = json.dumps(payload).encode()
        handler.headers = {'Content-Length': str(len(raw))}
        handler.rfile = io.BytesIO(raw)
        handler.server = types.SimpleNamespace(replies=types.SimpleNamespace(draft=Mock(return_value='A preliminary reply.')))
        handler.reply = Mock()
        handler.client_disconnected = lambda: False
        return handler
    def test_real_answers_shape_and_success(self):
        payload = {'message': 'Refund please', 'answers': {'refund_requested': {'type': 'noul', 'noul': .9}}, 'tone': 'friendly'}
        h = self.handler(payload); h.do_POST()
        status, data = h.reply.call_args.args
        self.assertEqual(status, 200)
        self.assertEqual(data['status'], 'success')
        self.assertGreaterEqual(data['latency_ms'], 0)
        self.assertEqual(h.server.replies.draft.call_args.args, ('Refund please', payload['answers'], 'friendly'))
    def test_error_statuses(self):
        for error, expected in [(ValueError('bad request'),400), (ModelUnavailable('not loaded'),503),
                                (DraftBusy('busy'),429), (TimeoutError('timeout'),504)]:
            with self.subTest(expected=expected):
                h = self.handler({}); h.server.replies.draft.side_effect = error; h.do_POST()
                status, body = h.reply.call_args.args
                self.assertEqual(status, expected)
                self.assertEqual(body, {'status': 'error', 'error': str(error)})
    def test_invalid_object_origin_and_cancellation(self):
        h = self.handler([]); h.do_POST(); self.assertEqual(h.reply.call_args.args[0], 400)
        h = self.handler({}); h.headers['Origin'] = 'https://example.com'; h.do_POST()
        self.assertEqual(h.reply.call_args.args[0], 403); h.server.replies.draft.assert_not_called()
        h = self.handler({}); h.server.replies.draft.side_effect = DraftCancelled(); h.do_POST()
        h.reply.assert_not_called()

    def test_host_and_auth_token_validation(self):
        # 1. Invalid Host header
        h = self.handler({})
        h.headers['Host'] = 'evil.com'
        h.do_POST()
        self.assertEqual(h.reply.call_args.args[0], 400)
        self.assertIn('Invalid Host header', h.reply.call_args.args[1]['error'])

        # 2. Token required when server.auth_token is configured
        h = self.handler({})
        h.headers['Host'] = '127.0.0.1:7861'
        h.server.auth_token = 'secret_abc_123'
        
        # Missing token -> 401
        h.do_POST()
        self.assertEqual(h.reply.call_args.args[0], 401)
        self.assertIn('Unauthorized', h.reply.call_args.args[1]['error'])

        # Wrong token -> 401
        h.headers['X-Axon-Token'] = 'wrong_token'
        h.do_POST()
        self.assertEqual(h.reply.call_args.args[0], 401)

        # Valid X-Axon-Token -> succeeds
        h.headers['X-Axon-Token'] = 'secret_abc_123'
        h.do_POST()
        self.assertEqual(h.reply.call_args.args[0], 200)

        # Valid fallback X-Laya-Token -> also succeeds
        del h.headers['X-Axon-Token']
        h.headers['X-Laya-Token'] = 'secret_abc_123'
        h.rfile.seek(0)
        h.do_POST()
        self.assertEqual(h.reply.call_args.args[0], 200)
