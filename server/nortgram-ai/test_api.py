import json
import io
import os
import unittest
from unittest.mock import patch
from types import SimpleNamespace
import api as t


class AITests(unittest.TestCase):
    def test_default_configuration(self):
        with patch.dict(os.environ, {}, clear=True):
            # The default route is keyless and should be usable on a fresh install.
            url, key, model = t.config()
        self.assertEqual((url, key, model), (t.DEFAULT_ENDPOINT, '', 'openai/gpt-6-luna-classic'))

    def test_partial_configuration_is_disabled(self):
        with patch.dict(os.environ, {'NORTGRAM_AI_ENDPOINT': t.DEFAULT_ENDPOINT}, clear=True), self.assertRaises(t.Problem) as ctx:
            t.config()
        self.assertEqual(ctx.exception.status, 503)

    def test_proxy(self):
        response = io.BytesIO(b'{"choices":[{"message":{"content":"OK"}}]}')
        result = []
        handler = SimpleNamespace(send_json=lambda status, data: result.append(data))
        with patch.object(t, 'config', return_value=('https://example.org/v1/chat/completions','test','model')), \
             patch.object(t, 'reserve_quota'), patch.object(t, 'build_opener') as opener:
            opener.return_value.open.return_value = response
            t.chat(handler, {'messages': [{'role': 'user', 'content': 'OK'}], 'model': 'other', 'tools': [{}]})
            sent = json.loads(opener.return_value.open.call_args.args[0].data)
            self.assertEqual(sent['model'], 'model')
            self.assertNotIn('tools', sent)
            self.assertEqual(result[0]['choices'][0]['message']['content'], 'OK')
            with self.assertRaises(t.Problem):
                t.chat(handler, {'messages': [{'role': 'user', 'content': [{'type': 'image_url'}]}]})

    def test_stream(self):
        response = io.BytesIO(b'data: {"choices":[{"delta":{"content":"OK"}}]}\n\ndata: [DONE]\n\n')
        response.headers = SimpleNamespace(get_content_type=lambda: 'text/event-stream')
        data = []
        handler = SimpleNamespace(send_response=lambda code: None, send_header=lambda *args: None,
                                  end_headers=lambda: None, write_all=data.append)
        with patch.object(t, 'config', return_value=('https://example.org/v1/chat/completions','test','model')), \
             patch.object(t, 'reserve_quota'), patch.object(t, 'build_opener') as opener:
            opener.return_value.open.return_value = response
            t.chat(handler, {'messages': [{'role': 'user', 'content': 'OK'}], 'stream': True})
            self.assertEqual(data[-1], b'data: [DONE]\n\n')
