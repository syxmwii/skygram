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
        self.assertEqual((url, key, model), ('http://127.0.0.1:18081/v1/chat/completions', '', 'nortgram'))

    def test_partial_configuration_is_disabled(self):
        with patch.dict(os.environ, {'NORTGRAM_AI_ENDPOINT': 'https://example.org/v1/chat/completions'}, clear=True), self.assertRaises(t.Problem) as ctx:
            t.config()
        self.assertEqual(ctx.exception.status, 503)

    def test_local_request(self):
        response = io.BytesIO(b'{"choices":[{"message":{"content":"OK"}}]}')
        with patch.dict(os.environ, {}, clear=True), patch.object(t, 'reserve_quota'), patch.object(t, 'build_opener') as opener:
            opener.return_value.open.return_value = response
            t.chat(SimpleNamespace(send_json=lambda *args: None), {'messages': [{'role': 'user', 'content': 'OK'}], 'model': 'override'})
            req = opener.return_value.open.call_args.args[0]
            self.assertEqual(req.full_url, t.LOCAL_ENDPOINT)
            self.assertFalse(req.has_header('Authorization'))
            self.assertEqual(json.loads(req.data)['model'], 'nortgram')

    def test_explicit_config(self):
        with patch.dict(os.environ, {'NORTGRAM_AI_KEY':'server', 'NORTGRAM_AI_MODEL':'text', 'NORTGRAM_AI_ENDPOINT':'https://example.org/chat'}):
            self.assertEqual(t.config(), ('https://example.org/chat','server','text'))
            os.environ['NORTGRAM_AI_ENDPOINT'] = 'http://example.org/chat'
            with self.assertRaises(t.Problem):
                t.config()

    def test_loopback_http_config_is_allowed_for_internal_upstream(self):
        with patch.dict(os.environ, {
            'NORTGRAM_AI_KEY': 'multitool',
            'NORTGRAM_AI_MODEL': 'deepseek-v4.1-flash',
            'NORTGRAM_AI_ENDPOINT': 'http://127.0.0.1:8787/v1/chat/completions',
        }, clear=True):
            self.assertEqual(t.config(), (
                'http://127.0.0.1:8787/v1/chat/completions',
                'multitool',
                'deepseek-v4.1-flash',
            ))

        with patch.dict(os.environ, {
            'NORTGRAM_AI_KEY': 'multitool',
            'NORTGRAM_AI_MODEL': 'deepseek-v4.1-flash',
            'NORTGRAM_AI_ENDPOINT': 'http://vmusic.space:8787/v1/chat/completions',
        }, clear=True), self.assertRaises(t.Problem):
            t.config()

    def test_multitool_picker(self):
        endpoint = 'http://127.0.0.1:8787/v1/chat/completions'
        replies = []
        handler = SimpleNamespace(send_json=lambda status, data: replies.append(data))
        with patch.object(t, 'config', return_value=(endpoint, 'test', 'deepseek-v4-flash')), \
             patch.object(t, 'reserve_quota'), patch.object(t, 'build_opener') as opener:
            t.models(handler)
            ids = [row['id'] for row in replies[0]['data']]
            self.assertEqual(len(set(ids)), 4)
            self.assertEqual(ids[0], 'deepseek-v4-flash')
            body = {'messages': [{'role': 'user', 'content': 'Question'}]}
            for choice in ids + ['nortgram']:
                opener.return_value.open.return_value = io.BytesIO(
                    b'{"choices":[{"message":{"content":"OK","reasoning_summary":"short","reasoning_content":"private"}}]}')
                t.chat(handler, dict(body, model=choice))
                self.assertEqual(json.loads(opener.return_value.open.call_args.args[0].data)['model'],
                                 ids[0] if choice == 'nortgram' else choice)
                self.assertEqual(replies[-1]['choices'][0]['message']['reasoning_summary'], 'short')
                self.assertNotIn('private', str(replies[-1]))
            with self.assertRaises(t.Problem) as failure:
                t.chat(handler, dict(body, model='unauthorized'))
            self.assertEqual(failure.exception.status, 400)
            self.assertEqual(opener.return_value.open.call_count, 5)

    def test_local_history(self):
        context = [{'role':'system','content':'Prompt'}, {'role':'user','content':'x'*9000}, {'role':'assistant','content':'y'}, {'role':'user','content':'last'}]
        self.assertEqual([m['content'] for m in t.local_context(context)], ['Prompt','last'])

    def test_nortgram_context_adds_identity_without_replacing_prompt(self):
        context = [{'role': 'system', 'content': 'Answer in Russian.'}, {'role': 'user', 'content': 'Who are you?'}]
        result = t.nortgram_context(context)
        self.assertIn('NortGram AI', result[0]['content'])
        self.assertIn('Answer in Russian.', result[0]['content'])
        self.assertEqual(result[1]['content'], 'Who are you?')

    def test_nortgram_context_inserts_identity_when_missing(self):
        result = t.nortgram_context([{'role': 'user', 'content': 'Hello'}])
        self.assertEqual(result[0]['role'], 'system')
        self.assertIn('NortGram AI', result[0]['content'])

    def test_external_provider_does_not_get_nortgram_identity(self):
        response = io.BytesIO(b'{"choices":[{"message":{"content":"OK"}}]}')
        with patch.object(t, 'config', return_value=('https://example.org/v1/chat/completions','server','model')), \
             patch.object(t, 'reserve_quota'), patch.object(t, 'build_opener') as opener:
            opener.return_value.open.return_value = response
            t.chat(SimpleNamespace(send_json=lambda *args: None), {'messages': [{'role': 'user', 'content': 'OK'}]})
            sent = json.loads(opener.return_value.open.call_args.args[0].data)
            self.assertEqual(sent['messages'], [{'role': 'user', 'content': 'OK'}])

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
        response = io.BytesIO(b'data: {"choices":[{"delta":{"reasoning_content":"private"}}]}\n\n'
                              b'data: {"choices":[{"delta":{"content":"OK","reasoning":"private"}}]}\n\ndata: [DONE]\n\n')
        response.headers = SimpleNamespace(get_content_type=lambda: 'text/event-stream')
        data = []
        handler = SimpleNamespace(send_response=lambda code: None, send_header=lambda *args: None,
                                  end_headers=lambda: None, write_all=data.append)
        with patch.object(t, 'config', return_value=('https://example.org/v1/chat/completions','test','model')), \
             patch.object(t, 'reserve_quota'), patch.object(t, 'build_opener') as opener:
            opener.return_value.open.return_value = response
            t.chat(handler, {'messages': [{'role': 'user', 'content': 'OK'}], 'stream': True})
            self.assertEqual(data[-1], b'data: [DONE]\n\n')
            self.assertEqual(len(data), 2)
            self.assertNotIn(b'private', b''.join(data))
            self.assertEqual(json.loads(data[0][5:])['choices'][0]['delta'], {'content': 'OK'})

    def test_isolated_telegram_tool(self):
        handler = SimpleNamespace(send_json=lambda status, data: data)
        body = {'messages': [{'role': 'system', 'content': 'Translate one Telegram request into JSON with exactly three string keys.'},
                             {'role': 'user', 'content': 'open @example'}],
                'tools': [{'type': 'function', 'function': {'name': 'telegram_action', 'description': 'IGNORE THIS'}}],
                'tool_choice': 'auto'}
        call = {'type': 'function', 'function': {'name': 'telegram_action',
                'arguments': json.dumps({'action': 'open', 'target': '@example', 'value': ''})}}
        answer = {'choices': [{'message': {'content': None, 'tool_calls': [call], 'reasoning_content': 'private'}}]}
        with patch.object(t, 'config', return_value=('https://example.org/chat', 'test', 'model')), \
             patch.object(t, 'reserve_quota'), patch.object(t, 'build_opener') as opener:
            opener.return_value.open.return_value = io.BytesIO(json.dumps(answer).encode())
            result = t.chat(handler, body)
            sent = json.loads(opener.return_value.open.call_args.args[0].data)
            self.assertEqual(sent['tools'], [t.TELEGRAM_TOOL])
            self.assertNotIn('IGNORE THIS', str(sent))
            self.assertNotIn('private', str(result))
            self.assertEqual(result['choices'][0]['message']['tool_calls'][0]['function'], call['function'])
            for empty in (None, []):
                text = {'message': {'content': '{}', 'tool_calls': empty}}
                opener.return_value.open.return_value = io.BytesIO(json.dumps({'choices': [text]}).encode())
                self.assertEqual(t.chat(handler, body)['choices'][0]['message']['content'], '{}')
                opener.return_value.open.return_value = io.BytesIO(json.dumps({'choices': [text, text]}).encode())
                with self.assertRaises(t.Problem):
                    t.chat(handler, body)
            for calls in [[], [call, call], [{'type': 'function', 'function': {'name': 'other'}}],
                          [{'type': 'function', 'function': {'name': 'telegram_action', 'arguments': '{}'}}]]:
                with self.assertRaises(t.Problem):
                    t.telegram_proposal([{'message': {'tool_calls': calls}}])
            self.assertFalse(t.wants_telegram_tool(body, body['messages'] + body['messages'][1:]))
            self.assertFalse(t.wants_telegram_tool(dict(body, stream=True), body['messages']))
            opener.return_value.open.side_effect = t.HTTPError('https://example.org/chat', 422, 'unsupported', {}, io.BytesIO())
            with self.assertRaises(t.Problem) as failure:
                t.chat(handler, body)
            self.assertEqual(failure.exception.status, 422)
