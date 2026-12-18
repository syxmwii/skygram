"""Standalone text chat API. No music service dependencies or user credentials."""
import json
import os
import sqlite3
import ssl
import threading
import time
from collections import OrderedDict
from http.client import HTTPException
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlsplit
from urllib.request import Request, build_opener, HTTPRedirectHandler


class Problem(Exception):
    def __init__(self, status, code):
        self.status, self.code = status, code


AI_SLOTS = threading.BoundedSemaphore(2)
LOCK = threading.Lock()
COUNTERS = OrderedDict()
DEFAULT_ENDPOINT = 'https://text.pollinations.ai/openai'
DEFAULT_MODEL = 'openai/gpt-6-luna-classic'


def throttle(ip, group, limit):
    now = int(time.monotonic() / 60)
    with LOCK:
        key = ip, group, now
        COUNTERS[key] = COUNTERS.get(key, 0) + 1
        if len(COUNTERS) > 8192:
            COUNTERS.popitem(last=False)
        if COUNTERS[key] > limit:
            raise Problem(429, 'rate')


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def config():
    configured_key = os.getenv('NORTGRAM_AI_KEY', '').strip()
    configured_model = os.getenv('NORTGRAM_AI_MODEL', '').strip()
    configured_url = os.getenv('NORTGRAM_AI_ENDPOINT', '').strip()
    # Keep a zero-configuration path for fresh installations. Explicit
    # settings still take precedence and must be complete and HTTPS-only.
    if not configured_key and not configured_model and not configured_url:
        key, model, url = '', DEFAULT_MODEL, DEFAULT_ENDPOINT
    else:
        key, model, url = configured_key, configured_model, configured_url
    parsed = urlsplit(url)
    if (configured_url or configured_model or configured_key) and not key:
        raise Problem(503, 'ai_not_configured')
    if not model or parsed.scheme != 'https' or not parsed.hostname or parsed.username or parsed.password or parsed.query or parsed.fragment:
        raise Problem(503, 'ai_not_configured')
    return url, key, model


def models(handler):
    try:
        model = config()[2]
    except Problem as error:
        return handler.send_json(error.status, {'error': {'message': error.code}})
    handler.send_json(200, {'object': 'list', 'data': [{'id': model, 'object': 'model'}]})


def reserve_quota():
    # Bound total use across restarts without retaining chat text or IP addresses.
    with sqlite3.connect(Path(os.environ['STATE_DIRECTORY']) / 'quota.sqlite3', timeout=2) as db:
        db.execute('CREATE TABLE IF NOT EXISTS usage(day INTEGER PRIMARY KEY, n INTEGER)')
        day = int(time.time() // 86400)
        db.execute('DELETE FROM usage WHERE day < ?', (day,))
        db.execute('INSERT INTO usage VALUES(?,1) ON CONFLICT(day) DO UPDATE SET n=n+1', (day,))
        if db.execute('SELECT n FROM usage WHERE day=?', (day,)).fetchone()[0] > int(os.getenv('NORTGRAM_AI_DAILY', '100')):
            raise Problem(429, 'rate')


def chat(handler, data):
    url, key, model = config()
    messages = data.get('messages')
    if not isinstance(messages, list) or not 1 <= len(messages) <= 100:
        raise Problem(400, 'messages')
    safe = []
    for row in messages:
        if not isinstance(row, dict) or row.get('role') not in ('user', 'assistant', 'system') or not isinstance(row.get('content'), str):
            raise Problem(400, 'messages')
        safe.append({'role': row['role'], 'content': row['content']})
    if sum(len(x['content']) for x in safe) > 48000:
        raise Problem(413, 'large')
    stream = data.get('stream') is True
    limit = data.get('max_tokens', data.get('max_completion_tokens', 1024))
    if type(limit) is not int or limit <= 0:
        raise Problem(400, 'tokens')
    body = {'messages': safe, 'model': model, 'stream': stream, 'max_tokens': min(limit, 2048)}
    reserve_quota()
    headers = {
        'Content-Type': 'application/json',
        'Accept': 'text/event-stream' if stream else 'application/json'
    }
    if key:
        headers['Authorization'] = 'Bearer ' + key
    req = Request(url, data=json.dumps(body, ensure_ascii=False).encode(), headers=headers)
    with build_opener(NoRedirect).open(req, timeout=60) as response:
        if not stream:
            result = json.loads(response.read(1_000_000))
            content = result['choices'][0]['message']['content']
            if not isinstance(content, str):
                raise Problem(502, 'provider')
            return handler.send_json(200, {'model': model, 'choices': [{'index': 0, 'message': {'role': 'assistant', 'content': content}}]})
        if response.headers.get_content_type() != 'text/event-stream':
            raise Problem(502, 'stream')
        handler.send_response(200)
        handler.send_header('Content-Type', 'text/event-stream')
        handler.send_header('Cache-Control', 'no-store')
        handler.send_header('Connection', 'close')
        handler.end_headers()
        handler.close_connection = True
        try:
            for _ in range(12000):
                line = response.readline(65536)
                if not line:
                    break
                if line.startswith(b'data:'):
                    handler.write_all(line.strip() + b'\n\n')
                    if line[5:].strip() == b'[DONE]':
                        break
        except (OSError, HTTPException):
            return


class Handler(BaseHTTPRequestHandler):
    server_version = 'NortGram'
    sys_version = ''

    def log_message(self, *args):
        pass  # Neither request bodies nor URL parameters belong in the journal.

    def send_json(self, status, value):
        body = json.dumps(value, ensure_ascii=False).encode()
        self.send_response(status)
        self.send_header('Content-Type', 'application/json; charset=utf-8')
        self.send_header('Cache-Control', 'no-store')
        self.send_header('Content-Length', str(len(body)))
        self.end_headers()
        self.write_all(body)

    def write_all(self, data):
        self.wfile.write(data)

    def do_GET(self):
        if self.path == '/health':
            try:
                config()
                enabled = True
            except Problem:
                enabled = False
            return self.send_json(200, {'service': 'nortgram-ai', 'configured': enabled})
        if self.path == '/v1/models':
            return models(self)
        self.send_json(404, {'error': {'message': 'route'}})

    def do_POST(self):
        try:
            if self.path != '/v1/chat/completions':
                raise Problem(404, 'route')
            if self.headers.get('Origin') or self.headers.get('Sec-Fetch-Site') == 'cross-site':
                raise Problem(403, 'origin')
            if self.headers.get_content_type() != 'application/json':
                raise Problem(415, 'json')
            if self.headers.get('Transfer-Encoding') or len(self.headers.get_all('Content-Length', [])) != 1:
                raise Problem(400, 'length')
            try:
                size = int(self.headers['Content-Length'])
                if not 0 < size <= 220000:
                    raise Problem(413, 'large')
                data = json.loads(self.rfile.read(size))
                if not isinstance(data, dict):
                    raise Problem(400, 'json')
            except (ValueError, RecursionError):
                raise Problem(400, 'json') from None
            throttle(self.client_address[0], 'ai', 6)
            if not AI_SLOTS.acquire(timeout=.3):
                raise Problem(503, 'busy')
            try:
                chat(self, data)
            finally:
                AI_SLOTS.release()
        except Problem as exc:
            self.send_json(exc.status, {'error': {'message': exc.code}})
        except (OSError, HTTPException, ValueError, KeyError, IndexError, TypeError, sqlite3.Error):
            self.send_json(502, {'error': {'message': 'provider'}})


class Server(ThreadingHTTPServer):
    slots = threading.BoundedSemaphore(24)

    def process_request(self, request, address):
        if not self.slots.acquire(False):
            request.close()
            return
        request.settimeout(10)
        super().process_request(request, address)

    def process_request_thread(self, request, address):
        try:
            with self.context.wrap_socket(request, server_side=True) as tls:
                self.finish_request(tls, address)
        except (OSError, HTTPException):
            pass
        finally:
            request.close()
            self.slots.release()


if __name__ == '__main__':
    credentials = Path(os.environ['CREDENTIALS_DIRECTORY'])
    with Server(('0.0.0.0', 8443), Handler) as server:
        server.context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        server.context.minimum_version = ssl.TLSVersion.TLSv1_2
        server.context.load_cert_chain(credentials / 'cert', credentials / 'key')
        server.serve_forever()
