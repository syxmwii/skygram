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
