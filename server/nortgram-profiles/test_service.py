import concurrent.futures
import json
import os
import tempfile
import unittest
from unittest.mock import patch
import service as api


class ProfileTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        api.DB = tmp.name + '/test.sqlite'
        api.init()
        api.badge_cache.clear()
        self.headers={'X-NortGram-Account':'10','Authorization':'Bearer '+'a'*64}
        auth=patch.object(api,'fetch',return_value=b'{"verified":true}')
        auth.start()
        self.addCleanup(auth.stop)
        api.verified.clear()

    def call(self,path,method='GET',body=None):
        return api.dispatch(method,path,self.headers,json.dumps(body).encode())

    def test_owner(self):
        data={'style':{'layout':{'title':{'x':1}}}, 'bubbles':True}
        self.call('/profile','PUT',data)
        self.call('/profile','PUT',{'bio':'hello'})
        item=self.call('/profile?ids=10,11')['items'][0]
        self.assertEqual(item['style'],data['style'])
        self.assertNotIn('verified',item)
        self.assertRaises(api.Problem,self.call,'/profile','PUT',{'id':'11'})
        self.call('/profile','DELETE')
        self.assertNotIn('style',self.call('/profile/me'))

    def test_unverified(self):
        with patch.object(api,'fetch',return_value=b'{"verified":false}'):
            self.assertFalse(self.call('/profile/me')['verified'])
            for path,method in [('/profile','PUT'),('/profile','DELETE'),('/gifts','POST'),('/wallet','GET')]:
                self.assertRaises(api.Problem,self.call,path,method,{})
        self.headers.clear()
        self.assertRaises(api.Problem,self.call,'/profile','DELETE')

    def test_member_has_no_privileges(self):
        self.headers.pop('Authorization')
        self.headers['X-NortGram-Device']='b'*64
        self.call('/member','PUT')
        self.assertTrue(self.call('/member?id=10')['member'])
        self.assertFalse(self.call('/profile/me')['verified'])
        self.call('/member','DELETE')
        self.assertFalse(self.call('/member?id=10')['member'])

    def test_wallet(self):
        def send(i):
            return self.call('/gifts','POST',dict(kind='moon',target='12',nonce='a'*32))
        with concurrent.futures.ThreadPoolExecutor(5) as pool:
            self.assertEqual([x['grams'] for x in pool.map(send,range(5))],[8]*5)
        self.assertEqual(self.call('/gifts?id=12')['received'],{'moon':1})
        self.assertRaises(api.Problem,self.call,'/gifts','POST',dict(kind='rose',target='12',nonce='a'*32))
        for i in range(2):
            self.call('/gifts','POST',dict(kind='rose',target='12',nonce=str(i)*32))
        self.assertRaises(api.Problem,self.call,'/gifts','POST',dict(kind='star',target='12',nonce='b'*32))
        self.assertEqual(self.call('/wallet')['stars'],0)

    def test_background(self):
        self.headers['Content-Type']='image/jpeg'
        payload=bytes.fromhex('ffd8ff')+b'data'
        result=api.dispatch('PUT','/profile/background?slot=s3',self.headers,payload)
        path=result['stickers']['s3']['url'].removeprefix(api.BASE)
        self.assertRaises(api.Problem,self.call,'/profile/background?slot=s3','PUT',{})
        self.assertEqual(self.call(path),('image/jpeg',payload))
        self.call('/profile/background?slot=s3','DELETE')
        self.assertRaises(api.Problem,self.call,path)

    def test_playback_expiry_and_limits(self):
        with patch.object(api.time,'time',return_value=2000):
            track = self.call('/profile/nowplaying','PUT',{'title':'Hello','at':0})
            self.assertEqual(track['nowPlaying']['at'], 2000000)
            self.assertEqual(track['limits']['video'], api.LIMIT)
        with patch.object(api.time,'time',return_value=3201):
            self.assertNotIn('nowPlaying', self.call('/profile?ids=10')['items'][0])
        self.assertNotIn('nowPlaying', self.call('/profile/nowplaying','DELETE'))

    def test_numbers_are_unique(self):
        self.assertRaises(api.Problem,self.call,'/profile','PUT',{'number':'1234'})
        self.call('/profile','PUT',{'number':'+88812345678'})
        self.headers['X-NortGram-Account']='20'
        with self.assertRaises(api.Problem) as failure:
            self.call('/profile','PUT',{'number':'+88812345678'})
        self.assertEqual(failure.exception.status,409)
        self.assertEqual(self.call('/profile/number?n=%2B88812345678')['id'],'10')

    def test_weather(self):
        fact=dict(condition='clear',wind_speed=5,temp=2,humidity=70)
        result=api.forecast(dict(fact=fact,info=dict(tzinfo=dict(name='UTC')),forecasts=[dict(hours=[dict(fact,hour_ts=7200)])]),7350)
        self.assertEqual(result['hourly']['wind_speed_10m'],[18])
        self.assertEqual(result['current']['weather_code'],0)
        with patch.dict(os.environ,{},clear=True):
            self.assertFalse(self.call('/health')['maps'])
            self.assertRaises(api.Problem,self.call,'/tiles/1/1/0')
            self.assertRaises(api.Problem,self.call,'/weather?lat=20&lon=10')

    def test_badges_are_read_through_vmusic_without_private_fields(self):
        payload = json.dumps({
            'role': 'developer', 'until': 0,
            'grants': {'developer': 0, 'member': 0},
            'emoji': '123456789', 'expires': 0,
            'profileHash': 'must-not-leak'
        }).encode()
        with patch.object(api, 'fetch', return_value=payload) as upstream:
            item = api.dispatch('GET', '/badges/10', self.headers, b'')
            self.assertEqual(item['id'], '10')
            self.assertEqual(item['role'], 'developer')
            self.assertEqual(item['grants'], {'developer': 0, 'member': 0})
            self.assertNotIn('profileHash', item)
            # The second read is served by the short in-memory cache.
            self.assertEqual(api.dispatch('GET', '/badges/10', self.headers, b''), item)
            upstream.assert_called_once()
            batch = api.dispatch('GET', '/badges?ids=10,11', self.headers, b'')
            self.assertEqual([x['id'] for x in batch['items']], ['10', '11'])
            self.assertEqual(upstream.call_count, 2)
        with self.assertRaises(api.Problem) as failure:
            api.dispatch('GET', '/badges?ids=0', self.headers, b'')
        self.assertEqual(failure.exception.status, 400)

    def test_badges_invalid_response_is_not_a_revocation(self):
        for raw in [b'{}', b'null', b'bad json', b'{"role":"none","grants":[]}',
                    b'{"role":"owner","grants":{}}', b'{"role":"admin","grants":{"admin":false}}']:
            with patch.object(api, 'fetch', return_value=raw), self.assertRaises(api.Problem) as failure:
                self.call('/badges/10')
            self.assertEqual(failure.exception.status, 502)
            self.assertNotIn('10', api.badge_cache)
        with patch.object(api, 'fetch', return_value=b'{"role":"none","grants":{}}'):
            self.assertEqual(self.call('/badges/10')['grants'], {})

    def test_badges_cache_respects_expiry_and_priority(self):
        data = dict(role='admin', grants=dict(admin=1001000, premium=0, member=0),
                    emoji='123456789', expires=1002000)
        with patch.object(api, 'fetch', return_value=json.dumps(data).encode()) as upstream:
            with patch.object(api.time, 'time', return_value=1000):
                self.assertEqual(self.call('/badges/10')['role'], 'admin')
            with patch.object(api.time, 'time', return_value=1001):
                item = self.call('/badges/10')
                self.assertEqual(item['role'], 'premium')
                self.assertEqual(item['emoji'], data['emoji'])
            with patch.object(api.time, 'time', return_value=1002):
                self.assertNotIn('emoji', self.call('/badges/10'))
            upstream.assert_called_once()

    def test_badges_load_shedding(self):
        with patch.object(api, 'badge_slots', api.threading.BoundedSemaphore(0)):
            with self.assertRaises(api.Problem) as failure:
                self.call('/badges/10')
            self.assertEqual(failure.exception.status, 503)
            self.assertTrue(self.call('/health')['ok'])
        with patch.object(api.time, 'monotonic', side_effect=[100, 101, 109]), \
                patch.object(api, 'badge_details', return_value={}) as lookup, self.assertRaises(api.Problem) as failure:
            self.call('/badges?ids=10,11')
        self.assertEqual(failure.exception.status, 504)
        lookup.assert_called_once_with('10')
