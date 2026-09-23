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
