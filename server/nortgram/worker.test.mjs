import {timingSafeEqual} from "node:crypto"
crypto.subtle.timingSafeEqual ??= timingSafeEqual
import test from "node:test"
import assert from "node:assert/strict"
import worker from "./worker.mjs"
test("badge management and legacy reads", async () => {
  const values = new Map([["badge:1","support"]])
  const env = {ADMIN_KEY:"a".repeat(64),BADGES:{
    get:key=>values.get(key), delete:key=>values.delete(key), put:(key,value)=>values.set(key,value),
    list:()=>({keys:[...values.keys()].filter(name=>name.startsWith("badge:")).map(name=>({name})),list_complete:true})
  }}
  const call = (path, body, auth=true) => worker.fetch(new Request("https://localhost/v1/"+path,{
    method:body?"PUT":"GET",headers:{Authorization:auth?"Bearer "+env.ADMIN_KEY:"","Content-Length":String(JSON.stringify(body||{}).length)},
    body:body?JSON.stringify(body):undefined
  }),env)
  for(const path of ["admin/list","badges/1/history"]) assert.equal((await call(path,null,false)).status,403)
  assert.equal((await call("badges/1",{role:"admin"},false)).status,403)
  assert.equal((await call("badges/1",{role:"unknown"})).status,400)
  assert.equal((await call("badges/1",{role:"premium",until:1})).status,400)
  assert.deepEqual(await (await call("badges/1")).json(),{role:"support"})
  for (const role of ["premium","member","none"]) {
    assert.equal((await call("badges/2",{role})).status,200)
    assert.deepEqual(await (await call("badges/2",null,false)).json(),{role})
  }
  await call("badges/1",{role:"premium",operation:"add"})
  const details = async () => (await call("badges/1?details=1")).json()
  assert.deepEqual((await details()).grants, {support:0,premium:0})
  assert.equal((await details()).role,"support")
  await call("badges/1",{role:"support",operation:"remove"})
  assert.equal((await details()).role,"premium")
  assert.equal((await call("badges/1",{role:"support",operation:"oops"})).status,400)
  values.set("badge:1",JSON.stringify({grants:{owner:1,premium:0}}))
  assert.deepEqual((await details()).grants,{premium:0})
  const invitation = await (await call("badges/1",{role:"member",operation:"invite"})).json()
  assert.match(invitation.token,/^[0-9a-f]{64}$/)
  const publish = (id,body) => worker.fetch(new Request("https://localhost/v1/profile/"+id,{
    method:"PUT",headers:{Authorization:"Bearer "+invitation.token,"Content-Length":String(JSON.stringify(body).length)},
    body:JSON.stringify(body)
  }),env)
  const update = {published:true,premium:true,emoji:"5441238769888888888",role:"owner"}
  assert.equal((await publish(2,update)).status,403)
  assert.equal((await publish(1,{...update,emoji:"bad"})).status,400)
  assert.equal((await publish(1,update)).status,200)
  assert.deepEqual((await details()).grants,{premium:0,member:0})
  assert.equal((await details()).emoji,update.emoji)
  assert.equal((await details()).profileHash,undefined)
  await publish(1,{...update,expires:10})
  assert.equal((await details()).emoji,undefined)
  await publish(1,{published:false,premium:false})
  assert.deepEqual((await details()).grants,{premium:0})
  await call("badges/1",{role:"member",operation:"remove"})
  assert.equal((await publish(1,update)).status,403)
  assert.equal((await (await call("admin/list")).json()).entries.length,2)
  assert.equal((await (await call("badges/2/history")).json()).history.length,3)
})

test("build publishing is isolated, validated and idempotent", async () => {
  const values = new Map()
  const env = {ADMIN_KEY:"a".repeat(64),BUILD_KEY:"b".repeat(64),BADGES:{
    get:key=>values.get(key), put:(key,value)=>values.set(key,value)
  }}
  const call = (body,key) => worker.fetch(new Request("https://localhost/v1/builds/custom/45",{
    method:body?"PUT":"GET",headers:{Authorization:"Bearer "+key,"Content-Length":String(JSON.stringify(body||{}).length)},
    body:body?JSON.stringify(body):undefined
  }),env)
  const data = {build:45,images:{NortGram:"a".repeat(64)}}
  assert.equal((await call()).status,404)
  assert.equal((await call(data,env.ADMIN_KEY)).status,403)
  assert.equal((await call({...data,build:46},env.BUILD_KEY)).status,400)
  assert.equal((await call({build:45,images:{}},env.BUILD_KEY)).status,400)
  for(let i=0;i<2;i++) assert.equal((await call(data,env.BUILD_KEY)).status,200)
  assert.deepEqual(await (await call()).json(),data)
  assert.equal((await call({...data,images:{NortGram:"b".repeat(64)}},env.BUILD_KEY)).status,409)
})
test("custom update manifest is public, NortGram-only and build-key protected", async () => {
  const values = new Map()
  const env = {ADMIN_KEY:"a".repeat(64),BUILD_KEY:"b".repeat(64),BADGES:{
    get:key=>values.get(key), put:(key,value)=>values.set(key,value)
  }}
  const request = (method, body, key) => worker.fetch(new Request("https://localhost/v1/updates/custom", {
    method,
    headers: {Authorization: key ? "Bearer "+key : "", "Content-Length": body ? String(JSON.stringify(body).length) : "0", "Content-Type":"application/json"},
    body: body ? JSON.stringify(body) : undefined
  }), env)
  assert.equal((await request("GET")).status, 404)
  assert.equal((await request("PUT", {build: 1, version: "1", url: "https://t.me/NortGram"}, env.ADMIN_KEY)).status, 403)
  assert.equal((await request("PUT", {build: 1, version: "1", url: "https://t.me/other"}, env.BUILD_KEY)).status, 400)
  const manifest = {build: 100, version: "100", url: "https://t.me/NortGram"}
  assert.deepEqual(await (await request("PUT", manifest, env.BUILD_KEY)).json(), manifest)
  assert.deepEqual(await (await request("GET")).json(), manifest)
  assert.deepEqual(await (await request("PUT", manifest, env.BUILD_KEY)).json(), manifest)
  assert.equal((await request("PUT", {...manifest, build: 99}, env.BUILD_KEY)).status, 409)
  assert.equal((await request("PUT", {...manifest, build: 100, version: "other"}, env.BUILD_KEY)).status, 409)
})
test("catalog downloads, moderation and ownership", async () => {
  const values = new Map(), meta = new Map()
  const env = {ADMIN_KEY:"a".repeat(64),BADGES:{
    get:key=>values.get(key),delete:key=>values.delete(key),
    put:(key,value,opts)=>{values.set(key,value);meta.set(key,opts?.metadata)},
    list:({prefix})=>({keys:[...values.keys()].filter(name=>name.startsWith(prefix)).map(name=>({name,metadata:meta.get(name)})),list_complete:true})
  }}
  const call=(path,method="GET",body,token,id="42")=>worker.fetch(new Request("https://localhost/v1/"+path,{method,body,headers:{
    Authorization:"Bearer "+token,"X-NortGram-Account":id,"Content-Length":typeof body==="string"?String(body.length):"2000"
  }}),env)
  const base="market/api/"
  const result=await (await call(base+"plugins")).json()
  assert.equal(result.items.length,2)
  for(const item of result.items) {
    const file=await (await call("market/files/"+item.slug+".js")).arrayBuffer()
    assert.equal(Buffer.from(await crypto.subtle.digest("SHA-256",file)).toString("hex"), item.file.sha256)
  }
  assert.equal((await call(base+"mine")).status,403)
  assert.equal((await call("market/review")).status,403)
  const {token}=await (await call("badges/42","PUT",JSON.stringify({role:"member",operation:"invite"}),env.ADMIN_KEY)).json()
  const form = new FormData()
  form.append("meta",JSON.stringify({name:"Sample",description:"A long description"}))
  form.append("file",new Blob(["// @id sample\n// @version 1.0\nconsole.log('test')"]),"sample.js")
  const {submission}=await (await call(base+"submit","POST",form,token)).json()
  assert.equal(submission.status,"pending")
  assert.equal((await call(base+"plugins/sample")).status,404)
  const review="market/review/"+submission.sid
  assert.equal((await call(review,"PUT",'{"status":"approved"}',token)).status,403)
  assert.equal((await call(review,"PUT",'{"status":"approved"}',env.ADMIN_KEY)).status,200)
  assert.equal((await call(base+"plugins/sample")).status,200)
  assert.equal((await call(base+"plugins/sample","DELETE",null,token,"43")).status,403)
  assert.equal((await call(base+"plugins/sample","DELETE",null,token)).status,200)
  assert.equal((await call(base+"plugins/sample")).status,404)
})

function guestbookFixture() {
  const values = new Map(), timeouts = new Map()
  const env = {ADMIN_KEY: 'a'.repeat(64), BADGES: {
    get: key => values.get(key) ?? null, delete: key => values.delete(key),
    put(key, value, options) { values.set(key, value); timeouts.set(key, options?.expirationTtl) },
    list({prefix,limit,cursor}) {
      const start = Number(cursor || 0)
      const names = [...values.keys()].filter(k => k.startsWith(prefix)).sort()
      return {keys: names.slice(start, start + limit).map(name => ({name})),
        list_complete: start + limit >= names.length, cursor: String(start + limit)}
    }
  }}
  const call = (path, method = 'GET', value, headers = {}) => {
    const body = value ? JSON.stringify(value) : undefined
    return worker.fetch(new Request('https://localhost/v1/' + path, {method, body, headers: {
      'Content-Length': String(Buffer.byteLength(body || '')), 'CF-Connecting-IP': '192.0.2.1', ...headers
    }}), env)
  }
  const invite = async id => {
    const response = await call('badges/' + id, 'PUT', {role:'member', operation:'invite'}, {Authorization:'Bearer ' + env.ADMIN_KEY})
    return {'X-NortGram-Account': id, Authorization: 'Bearer ' + (await response.json()).token}
  }
  return {values,timeouts,call,invite}
}

test('guestbook requires consent, verifies authors and enforces owner/guest boundaries', async () => {
  const {values,timeouts,call,invite} = guestbookFixture()
  const owner = await invite('42'), other = await invite('80')
  const book = 'guestbooks/42', guest = {'X-NortGram-Guest':'b'.repeat(64)}
  const post = (who, text = 'Привет') => call(book, 'POST', {text, author:'42'}, who)
  const toggle = (who, enabled) => call(book, 'PUT', {enabled}, who)
  assert.equal((await post(guest)).status,403)
  assert.equal((await toggle(guest,true)).status,403)
  assert.equal((await toggle({...other,'X-NortGram-Account':'42'},true)).status,403)
  assert.equal((await toggle(owner,true)).status,200)
  assert.equal((await post({})).status,403)
  assert.equal((await post(guest,'   ')).status,400)
  assert.equal((await post(guest,'X'.repeat(501))).status,400)
  const {entries: [first]} = await (await post(guest)).json()
  assert.equal(first.author,null)
  assert.equal(first.mine,true)
  assert.equal(first.guestHash,undefined)
  const generation = JSON.parse(values.get('book:42')).generation
  assert.equal(timeouts.get(`comment:42:${generation}:` + first.id),90*86400)
  const {entries: [second]} = await (await post(other)).json()
  assert.equal(second.author,'80')
  const results = await (await call(book)).json()
  assert.equal(results.entries.length,2)
  assert.ok(results.entries.every(x=>!x.mine))
  assert.equal((await call(book+'/'+first.id, 'DELETE', null, other)).status,403)
  assert.equal((await call(book+'/'+second.id, 'DELETE', null, guest)).status,403)
  assert.equal((await call(book+'/'+first.id, 'DELETE', null, guest)).status,200)
  assert.equal((await call(book+'/'+second.id, 'DELETE', null, owner)).status,200)
  for(let i=0;i<3;i++) assert.equal((await post(guest)).status,200)
  assert.equal((await post({'X-NortGram-Guest':'c'.repeat(64)})).status,429)
  assert.equal((await toggle(owner,false)).status,200)
  assert.deepEqual(await (await call(book)).json(), {enabled:false,entries:[]})
  assert.equal((await post(other)).status,403)
  assert.equal((await (await toggle(owner,true)).json()).entries.length,3)
  const replacement = await invite('42')
  assert.equal((await (await call(book+'?status=1')).json()).enabled,false)
  assert.equal((await toggle(owner,true)).status,403)
  assert.deepEqual((await (await toggle(replacement,true)).json()).entries,[])
  assert.deepEqual((await (await call(book)).json()).entries,[])
})

test('guestbook status is anonymous, pages stay in one book, invalid input never writes', async () => {
  const {values,call,invite} = guestbookFixture()
  const owner = await invite('52'), book = 'guestbooks/52'
  const guest = {'X-NortGram-Guest':'b'.repeat(64)}
  assert.equal((await call(book,'PUT',{enabled:'yes'},owner)).status,400)
  assert.equal((await call(book,'PUT',{enabled:true},owner)).status,200)
  assert.equal((await call(book,'POST',{text:'ok'}, {...guest,Origin:'https://example.org'})).status,403)
  assert.equal((await call(book,'POST',{text:'\u202eabc'},guest)).status,400)
  assert.equal((await call(book,'POST',{text:'x'.repeat(4097)},guest)).status,413)
  assert.equal((await call(book,'POST',{text:'ok'},{...guest, 'X-NortGram-Account':'52'})).status,403)
  assert.equal((await call(book+'?cursor='+'x'.repeat(1025))).status,400)
  assert.equal((await call(book+'/bad-id','DELETE',null,owner)).status,404)
  assert.equal([...values.keys()].some(key => key.startsWith('comment:')),false)
  const {generation} = JSON.parse(values.get('book:52'))
  for (let i=0; i<27; i++) {
    const id = String(9000000000000-i)+'-'+'a'.repeat(32)
    values.set(`comment:52:${generation}:${id}`, JSON.stringify({id, text:`comment ${i}`, created:i, author:'52'}))
  }
  const status = await call(book+'?status=1')
  assert.deepEqual(await status.json(),{enabled:true,entries:[]})
  assert.match(status.headers.get('Cache-Control'),/no-store/)
  const first = await (await call(book)).json()
  assert.equal(first.entries.length,25)
  assert.equal(first.entries[0].text,'comment 26')
  assert.ok(first.cursor)
  const last = await (await call(book+'?cursor='+first.cursor,'GET',null,owner)).json()
  assert.equal(last.entries.length,2)
  assert.equal(last.cursor,'')
  assert.ok(last.entries.every(entry => entry.mine))
  assert.equal(new Set([...first.entries,...last.entries].map(entry=>entry.id)).size,27)
  assert.equal((await call(book,'PUT',{enabled:false},owner)).status,200)
  assert.deepEqual(await (await call(book+'?cursor='+first.cursor)).json(),{enabled:false,entries:[]})
})
