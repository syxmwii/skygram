"""NortGram cosmetic data. Independent of Telegram payments and the music API."""
import hashlib
import json
import math
import os
import re
import secrets
import sqlite3
import ssl
import threading
import time
from collections import Counter
from contextlib import closing
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.error import HTTPError, URLError
from urllib.parse import parse_qs, urlencode, urlsplit
from urllib.request import build_opener, HTTPRedirectHandler, ProxyHandler, Request

BASE = 'https://vmusic.space:8444'
DB = os.path.join(os.environ.get('STATE_DIRECTORY', '.'), 'profiles.sqlite')
WORKER = 'https://nortgram-badges.skytutorial.workers.dev/v1/market/api/mine'
BADGES_WORKER = os.environ.get('NORTGRAM_BADGES_WORKER', 'https://nortgram-badges.skytutorial.workers.dev/v1/badges')
ID = re.compile('[1-9][0-9]{0,15}')
SLOTS = {'main', 'list', *('s'+str(i) for i in range(6))}
GIFTS = {'star': ('stars', 25), 'rose': ('stars', 50), 'moon': ('grams', 2), 'planet': ('grams', 5)}
LIMIT = 12 * 1024 * 1024
lock = threading.Lock()
rates = Counter()
verified = {}
badge_cache = {}
badge_slots = threading.BoundedSemaphore(4)
BADGE_ROLES = ('owner', 'admin', 'developer', 'support', 'designer', 'tester',
               'early', 'supporter', 'premium', 'member')
minute = 0


class Problem(Exception):
    def __init__(self, status, message):
        self.status, self.message = status, message


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def fetch(url, headers, limit):
    opener = build_opener(NoRedirect(), ProxyHandler({}))
    with opener.open(Request(url, headers=headers), timeout=7) as response:
        payload = response.read(limit + 1)
        if response.status != 200 or len(payload) > limit:
            raise Problem(502, 'upstream')
        return payload


def public_badges(uid, value):
    # Recompute priority even on cache hits, so a temporary grant cannot
    # outlive its expiry. Never pass through arbitrary Worker fields.
    now = int(time.time() * 1000)
    grants = {k: value['grants'][k] for k in BADGE_ROLES
              if k in value['grants'] and (value['grants'][k] == 0 or value['grants'][k] > now)}
    role = next(iter(grants), 'none')
    result = dict(id=uid, role=role, until=grants.get(role, 0), grants=grants)
    emoji, expires = value.get('emoji'), value.get('expires', 0)
    if ('premium' in grants and isinstance(emoji, str) and re.fullmatch('[1-9][0-9]{0,18}', emoji)
            and int(emoji) < 2**63 and type(expires) is int and (expires == 0 or expires > now)):
        result.update(emoji=emoji, expires=expires)
    return result


def badge_details(uid):
    if not ID.fullmatch(uid):
        raise Problem(400, 'id')
    with lock:
        cached = badge_cache.get(uid)
    if cached and cached[0] > time.monotonic():
        return public_badges(uid, cached[1])
    # Reserve capacity for profiles, gifts and membership during upstream stalls.
    if not badge_slots.acquire(False):
        raise Problem(503, 'badges_busy')
    try:
        raw = fetch(BADGES_WORKER.rstrip('/') + '/' + uid + '?details=1',
                    {'User-Agent': 'NortGram-VMusic/1.0'}, 16384)
        value = json.loads(raw)
    except (OSError, ValueError, RecursionError):
        raise Problem(502, 'badges_upstream')
    finally:
        badge_slots.release()
    # A missing or malformed grants object is not a revocation.
    grants = value.get('grants') if isinstance(value, dict) else None
    if (not isinstance(grants, dict) or
            any(type(v) is not int or not 0 <= v <= 4102444800000 for v in grants.values()) or
            value.get('role') != next((k for k in BADGE_ROLES if k in grants), 'none')):
        raise Problem(502, 'badges_upstream')
    result = public_badges(uid, value)
    with lock:
        if len(badge_cache) >= 1024:
            badge_cache.clear()
        badge_cache[uid] = (time.monotonic() + 60, result)
    return result


def authorized(uid, token):
    if not ID.fullmatch(uid) or not re.fullmatch('Bearer [a-f0-9]{64}', token):
        return False
    # Only profile codes. This endpoint checks the existing NortGram KV binding
    # even when the profile and guestbook aren't public. No codes on disk.
    key = hashlib.sha256((uid + ':' + token).encode()).digest()
    with lock:
        if verified.get(key, 0) > time.monotonic():
            return True
    try:
        data = fetch(WORKER, {'X-NortGram-Account': uid, 'Authorization': token}, 1024*1024)
    except HTTPError as e:
        if e.code == 403:
            return False
        raise
    if json.loads(data).get('verified') is not True:
        return False
    with lock:
        if len(verified) >= 1024:
            verified.clear()
        verified[key] = time.monotonic() + 60
    return True


def init():
    with closing(sqlite3.connect(DB)) as db:
        db.executescript('''
        PRAGMA journal_mode=WAL;
        CREATE TABLE IF NOT EXISTS profiles(uid TEXT PRIMARY KEY, body TEXT NOT NULL);
        CREATE TABLE IF NOT EXISTS media(uid TEXT, slot TEXT, name TEXT UNIQUE, mime TEXT, data BLOB, PRIMARY KEY(uid,slot));
        CREATE TABLE IF NOT EXISTS members(uid TEXT, device TEXT, seen INTEGER, PRIMARY KEY(uid,device));
        CREATE TABLE IF NOT EXISTS wallet(uid TEXT PRIMARY KEY, stars INTEGER DEFAULT 100, grams INTEGER DEFAULT 10);
        CREATE TABLE IF NOT EXISTS gifts(sender TEXT, nonce TEXT, target TEXT, kind TEXT, sent INTEGER, PRIMARY KEY(sender,nonce));
        CREATE INDEX IF NOT EXISTS received ON gifts(target,sent);
        ''')


def profile(db, uid):
    row = db.execute('SELECT body FROM profiles WHERE uid=?', (uid,)).fetchone()
    data = json.loads(row[0]) if row else {'id': uid}
    if (data.get('nowPlaying') or {}).get('at',0) < (time.time()-1200)*1000:
        data.pop('nowPlaying',None)
    return data


def own_profile(data, verified):
    return dict(data, verified=verified, claimed=verified, limits={'video': LIMIT, 'photo': 1572864})


def save(db, data):
    if 'number' in data:
        if not re.fullmatch(r'\+888[0-9]{8}', data['number']):
            raise Problem(400, 'bad_number')
        other = db.execute("SELECT uid FROM profiles WHERE uid<>? AND json_extract(body,'$.number')=? LIMIT 1",
                           (data['id'], data['number'])).fetchone()
        if other:
            raise Problem(409, 'number_taken')
    data['updatedAt'] = int(time.time()*1000)
    content = json.dumps(data, ensure_ascii=False, allow_nan=False)
    if len(content.encode()) > 65536:
        raise Problem(413, 'profile_too_large')
    db.execute('INSERT OR REPLACE INTO profiles VALUES(?,?)', (data['id'], content))


def patch(data, body):
    fields = {'nfts': list, 'usernames': list, 'status': dict, 'bubbles': bool, 'style': dict,
              'hiddenGifts': list, 'hideReal': bool, 'bio': str, 'number': str, 'background': dict}
    for key, value in body.items():
        if key not in fields or (value is not None and not isinstance(value, fields[key])):
            raise Problem(400, 'invalid_field')
        if key == 'background':
            light = (value or {}).get('brightness')
            if not isinstance(light, (float, int)) or not math.isfinite(light):
                raise Problem(400, 'brightness')
            data['brightness'] = max(-1, min(light, 1))
        elif value is None:
            data.pop(key, None)
        elif key in ('nfts','usernames','hiddenGifts'):
            if len(value) > {'nfts':30,'usernames':10,'hiddenGifts':300}[key] or not all(
                    isinstance(v, dict if key == 'nfts' else str) for v in value):
                raise Problem(400, 'invalid_list')
            data[key] = value
        elif key == 'bio' and len(value) > 1024:
            raise Problem(422, 'too_long')
        else:
            data[key] = value


def wallet(db, uid):
    db.execute('INSERT OR IGNORE INTO wallet(uid) VALUES(?)', (uid,))
    stars, grams = db.execute('SELECT stars,grams FROM wallet WHERE uid=?', (uid,)).fetchone()
    return {'stars': stars, 'grams': grams}


def send_gift(db, uid, body):
    target, kind, nonce = (body.get(k) for k in ('target','kind','nonce'))
    if not all(isinstance(v, str) for v in (target,kind,nonce)) or not ID.fullmatch(target) or target == uid or kind not in GIFTS or not re.fullmatch('[a-fA-F0-9-]{32,40}', nonce):
        raise Problem(400, 'invalid_gift')
    wallet(db, uid)
    previous = db.execute('SELECT target,kind FROM gifts WHERE sender=? AND nonce=?', (uid,nonce)).fetchone()
    if previous and previous != (target,kind):
        raise Problem(409, 'nonce_reused')
    if not previous:
        currency, price = GIFTS[kind]
        if not db.execute(f'UPDATE wallet SET {currency}={currency}-? WHERE uid=? AND {currency}>=?', (price,uid,price)).rowcount:
            raise Problem(409, 'insufficient')
        db.execute('INSERT INTO gifts VALUES(?,?,?,?,?)', (uid,nonce,target,kind,int(time.time())))
    return wallet(db, uid)


def media(db, data, slot, payload, headers):
    if slot not in SLOTS:
        raise Problem(400, 'slot')
    uid = data['id']
    obj, field = (data, 'background' if slot == 'main' else 'listBackground') if slot in ('main','list') else (data.setdefault('stickers',{}), slot)
    db.execute('DELETE FROM media WHERE uid=? AND slot=?', (uid,slot))
    obj.pop(field, None)
    if payload is None:
        return
    mime = headers.get('Content-Type','').split(';')[0]
    if mime.startswith('image/') and len(payload) > 1572864:
        raise Problem(413, 'photo_too_large')
    if mime == 'image/jpeg' and payload.startswith(bytes.fromhex('ffd8ff')):
        ext = 'jpg'
    elif mime == 'image/png' and payload.startswith(bytes.fromhex('89504e470d0a1a0a')):
        ext = 'png'
    elif mime in ('video/mp4','video/quicktime') and payload[4:8] == b'ftyp':
        ext = 'mp4' if mime == 'video/mp4' else 'mov'
    else:
        raise Problem(415, 'unsupported')
    size = [int(headers.get('X-AyuGram-'+k,0)) for k in ('Width','Height')]
    if min(size) < 0 or max(size) > 8192:
        raise Problem(422, 'bad_size')
    if db.execute('SELECT COALESCE(SUM(length(data)),0) FROM media').fetchone()[0] + len(payload) > 4*1024**3:
        raise Problem(507, 'full')
    name = secrets.token_hex(16)+'.'+ext
    db.execute('INSERT INTO media VALUES(?,?,?,?,?)', (uid,slot,name,mime,payload))
    obj[field] = dict(type='video' if mime.startswith('video/') else 'photo', mime=mime, width=size[0],
                      height=size[1], url=f'{BASE}/profile/media/{uid}/{name}', size=len(payload), updatedAt=int(time.time()*1000))


def forecast(raw, now):
    codes = {'clear':0,'partly-cloudy':2,'cloudy':3,'overcast':3,'drizzle':51,'light-rain':61,
             'rain':63,'moderate-rain':63,'heavy-rain':65,'continuous-heavy-rain':65,'showers':81,
             'wet-snow':68,'light-snow':71,'snow':73,'snow-showers':85,'hail':96,'thunderstorm':95,
             'thunderstorm-with-rain':95,'thunderstorm-with-hail':99}
    def values(h):
        speed = h.get('wind_speed')
        return dict(temperature_2m=h.get('temp'), weather_code=codes.get(h.get('condition'),-1),
                    wind_speed_10m=speed*3.6 if speed is not None else None)
    fact = raw['fact']
    hours = sorted((h for day in raw['forecasts'] for h in day.get('hours',[])
                    if int(h['hour_ts']) >= now//3600*3600), key=lambda h:int(h['hour_ts']))[:24]
    if not hours:
        raise Problem(502,'no_hours')
    rows = [dict(values(h), time=int(h['hour_ts']), precipitation_probability=h.get('prec_prob'),
                 apparent_temperature=h.get('feels_like'), uv_index=h.get('uv_index'),
                 is_day=int(h['daytime']=='d') if h.get('daytime') else None) for h in hours]
    return dict(provider='yandex', timezone=raw['info']['tzinfo']['name'],
                current=dict(values(fact),relative_humidity_2m=fact['humidity']),
                hourly={k:[r[k] for r in rows] for k in rows[0]})


def weather(lat, lon):
    if not -90 <= lat <= 90 or not -180 <= lon <= 180:
        raise Problem(400,'location')
    key = os.getenv('YANDEX_WEATHER_KEY')
    if not key:
        raise Problem(503,'unconfigured')
    query = urlencode(dict(lat=round(lat,3),lon=round(lon,3),hours='true',limit=2,lang='ru_RU'))
    raw = fetch('https://api.weather.yandex.ru/v2/forecast?'+query, {'X-Yandex-Weather-Key':key}, 1024*1024)
    return forecast(json.loads(raw),int(time.time()))


def dispatch(method, path, headers, payload):
    parts = urlsplit(path)
    route = parts.path
    query = {k:v[0] for k,v in parse_qs(parts.query, max_num_fields=8).items()}
    if method == 'GET' and route == '/health':
        return {'ok':True, 'weather':bool(os.getenv('YANDEX_WEATHER_KEY')), 'maps':bool(os.getenv('YANDEX_MAPS_KEY'))}
    badge = re.fullmatch(r'/badges/([1-9][0-9]{0,15})', route)
    if method == 'GET' and badge:
        return badge_details(badge.group(1))
    if method == 'GET' and route == '/badges':
        ids = list(dict.fromkeys(filter(None, query.get('ids', '').split(','))))
        if not 1 <= len(ids) <= 100 or not all(ID.fullmatch(value) for value in ids):
            raise Problem(400, 'ids')
        deadline = time.monotonic() + 8
        items = []
        for value in ids:
            if time.monotonic() > deadline:
                raise Problem(504, 'badges_timeout')
            items.append(badge_details(value))
        return {'items': items}
    if method == 'GET' and route == '/weather':
        return weather(float(query['lat']), float(query['lon']))
    tile = re.fullmatch('/tiles/([0-9]{1,2})/([0-9]{1,8})/([0-9]{1,8})', route)
    if method == 'GET' and tile:
        key = os.getenv('YANDEX_MAPS_KEY')
        if not key:
            raise Problem(503,'unconfigured')
        z,x,y = map(int,tile.groups())
        if z>21 or max(x,y)>=2**z:
            raise Problem(400,'tile')
        params = dict(x=x,y=y,z=z,lang='ru_RU',l='map',projection='web_mercator',apikey=key)
        content = fetch('https://tiles.api-maps.yandex.ru/v1/tiles/?'+urlencode(params),{},1024*1024)
        if not content.startswith(bytes.fromhex('89504e47')):
            raise Problem(502,'tile')
        return 'image/png', content
    uid = headers.get('X-NortGram-Account', '')
    with closing(sqlite3.connect(DB, timeout=4)) as db, db:
        if method == 'GET':
            match = re.fullmatch(r'/profile/media/([1-9][0-9]{0,15})/([0-9a-f]{32}\.[a-z0-9]+)',route)
            if match:
                row = db.execute('SELECT mime,data FROM media WHERE uid=? AND name=?',match.groups()).fetchone()
                if not row:
                    raise Problem(404,'missing')
                return row
            if route == '/profile':
                ids = list(dict.fromkeys(query.get('ids','').split(',')))
                if not 1<=len(ids)<=100 or not all(ID.fullmatch(v) for v in ids):
                    raise Problem(400,'ids')
                return {'items': [profile(db,v) for v in ids]}
            if route == '/profile/holders':
                rows = db.execute("""SELECT DISTINCT uid,json_extract(g.value,'$.pinned')
                    FROM profiles,json_each(body,'$.nfts') g WHERE lower(json_extract(g.value,'$.slug'))=lower(?) LIMIT 100""",(query['slug'],))
                return {'items':[dict(id=k,pinned=bool(v)) for k,v in rows]}
            if route == '/profile/number':
                row = db.execute("SELECT uid FROM profiles WHERE json_extract(body,'$.number')=? LIMIT 1",(query['n'],)).fetchone()
                return {'id':row[0] if row else None}
            if route == '/gifts' and ID.fullmatch(query.get('id','')):
                rows = db.execute('SELECT kind,count(*) FROM gifts WHERE target=? GROUP BY kind',(query['id'],))
                return {'received':dict(rows)}
            if route == '/member' and ID.fullmatch(query.get('id','')):
                active = db.execute('SELECT 1 FROM members WHERE uid=? AND seen>? LIMIT 1',(query['id'],int(time.time())-30*86400)).fetchone()
                return {'member':bool(active)}
        if route == '/member' and method in ('PUT','DELETE') and ID.fullmatch(uid):
            # A device heartbeat is only a cosmetic client indicator. It is
            # never authority for a role, editing a profile or spending.
            device = headers.get('X-NortGram-Device','')
            if not re.fullmatch('[a-f0-9]{64}', device):
                raise Problem(403,'device')
            device = hashlib.sha256((uid+device).encode()).hexdigest()
            db.execute('DELETE FROM members WHERE uid=? AND device=?',(uid,device))
            if method == 'PUT':
                db.execute('DELETE FROM members WHERE seen<?',(int(time.time())-30*86400,))
                db.execute('INSERT INTO members VALUES(?,?,?)',(uid,device,int(time.time())))
            return {'ok':True}
        if route not in ('/profile/me','/profile/verify/status','/profile','/profile/nowplaying','/profile/background','/wallet','/gifts'):
            raise Problem(404,'missing')
        if not ID.fullmatch(uid):
            raise Problem(403,'unverified')
        verified_user = authorized(uid, headers.get('Authorization',''))
        if method == 'GET' and route in ('/profile/me','/profile/verify/status'):
            return own_profile(profile(db,uid), verified_user)
        if not verified_user:
            raise Problem(403,'unverified')
        db.execute('BEGIN IMMEDIATE')
        if method == 'GET' and route == '/wallet':
            return wallet(db,uid)
        if method == 'POST' and route == '/gifts':
            return send_gift(db,uid,read_json(payload))
        if method not in ('PUT','DELETE'):
            raise Problem(405,'method')
        data = profile(db,uid)
        if route == '/profile/background':
            media(db,data,query.get('slot','main'),payload if method=='PUT' else None,headers)
        elif route == '/profile/nowplaying':
            if method == 'DELETE':
                data.pop('nowPlaying', None)
            else:
                track = read_json(payload)
                title = track.get('title')
                if not isinstance(title, str) or not title.strip() or len(title) > 1024:
                    raise Problem(400, 'invalid_track')
                data['nowPlaying'] = {k:track[k] for k in ('title','artist','source','duration','cover') if k in track}
                data['nowPlaying']['at'] = int(time.time()*1000)
        elif route == '/profile':
            if method == 'DELETE':
                db.execute('DELETE FROM media WHERE uid=?',(uid,))
                db.execute('DELETE FROM profiles WHERE uid=?',(uid,))
                return own_profile({'id':uid}, True)
            patch(data,read_json(payload))
        else:
            raise Problem(405,'method')
        save(db,data)
        return own_profile(data, True)


def read_json(payload):
    if len(payload)>65536:
        raise Problem(413,'limit')
    data=json.loads(payload)
    if not isinstance(data,dict):
        raise Problem(400,'object')
    return data


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def handle_api(self):
        global minute
        status = 200
        try:
            if len(self.path)>4096 or self.headers.get('Transfer-Encoding') or self.headers.get('Origin'):
                raise Problem(400,'request')
            with lock:
                window = int(time.monotonic()//60)
                if minute != window:
                    minute=window
                    rates.clear()
                group = 'read' if self.command=='GET' else 'write'
                key=(self.client_address[0],group)
                cost = 1
                if self.path.startswith('/badges?'):
                    ids = parse_qs(urlsplit(self.path).query, max_num_fields=8).get('ids', [''])[0]
                    cost = min(100, 1 + ids.count(','))
                rates[key] += cost
                if rates[key]>(480 if group=='read' else 40):
                    raise Problem(429,'limit')
            size=int(self.headers.get('Content-Length',0))
            if not 0<=size<=(LIMIT if self.path.startswith('/profile/background') else 65536):
                raise Problem(413,'limit')
            body=self.rfile.read(size)
            if len(body)!=size:
                raise Problem(400,'truncated')
            value=dispatch(self.command,self.path,self.headers,body)
        except Problem as e:
            status,value=e.status,{'error':e.message}
        except (URLError,TimeoutError,ConnectionError):
            status,value=502,{'error':'upstream'}
        except (KeyError,ValueError,TypeError,OverflowError,RecursionError):
            status,value=400,{'error':'invalid'}
        except sqlite3.Error:
            status,value=503,{'error':'storage'}
        if isinstance(value,tuple):
            mime,raw=value
        else:
            mime,raw='application/json',json.dumps(value).encode()
        self.send_response(status)
        self.send_header('Content-Type',mime)
        self.send_header('Content-Length',str(len(raw)))
        self.send_header('X-Content-Type-Options','nosniff')
        self.send_header('Cache-Control','private, no-store')
        self.end_headers()
        self.wfile.write(raw)

    do_GET = do_POST = do_DELETE = do_PUT = handle_api


class Server(ThreadingHTTPServer):
    slots=threading.BoundedSemaphore(12)

    def process_request(self,request,address):
        if not self.slots.acquire(False):
            request.close()
            return
        request.settimeout(20)
        super().process_request(request,address)

    def process_request_thread(self,request,address):
        try:
            with self.context.wrap_socket(request,server_side=True) as tls:
                self.finish_request(tls,address)
        except (OSError,ssl.SSLError):
            pass
        finally:
            request.close()
            self.slots.release()


if __name__=='__main__':
    init()
    certs=os.environ['CREDENTIALS_DIRECTORY']
    server=Server(('0.0.0.0',8444),Handler)
    server.context=ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    server.context.load_cert_chain(certs+'/cert',certs+'/key')
    server.serve_forever()
