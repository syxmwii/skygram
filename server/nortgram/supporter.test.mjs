import {createHash,timingSafeEqual} from "node:crypto"
import test from "node:test"
import assert from "node:assert/strict"
import {handle as skyService} from "../skytok-supporter/server.mjs"
import worker, {SupporterAccount} from "./worker.mjs"
crypto.subtle.timingSafeEqual ??= timingSafeEqual

const id = 5123456789
const confirmation = "https://yoomoney.ru/checkout"
function fixture(t, testShop = false) {
  const values = new Map(), actors = new Map(), notices = [], creates = []
  const env = {
    ADMIN_KEY:"a".repeat(64), TELEGRAM_WEBHOOK_SECRET:"s".repeat(40),
    TELEGRAM_BOT_NAME:"example_bot", TELEGRAM_BOT_TOKEN:"fake",
    YOOKASSA_SHOP_ID:"42", YOOKASSA_SECRET_KEY:"secret", YOOKASSA_TEST:String(testShop),
    BADGES:{get:key=>values.get(key), put:(key,value)=>values.set(key,value), delete:key=>values.delete(key)},
    SUPPORTERS:{getByName(name) {
      if (!actors.has(name)) {
        const data = new Map()
        const storage = {
          get:async k=>structuredClone(data.get(k)),
          put:async (k,v)=> {
            if (typeof k === "string") data.set(k,structuredClone(v))
            else for (const [key,value] of Object.entries(k)) data.set(key,structuredClone(value))
          },
          delete:async k=>data.delete(k), setAlarm:async when=>data.set("alarm",when), deleteAlarm:async()=>data.delete("alarm")
        }
        const actor = new SupporterAccount({storage},env)
        actors.set(name,{data, alarm:()=>actor.alarm(), fetch:(url,opts)=>actor.fetch(new Request(url,opts))})
      }
      return actors.get(name)
    }}
  }
  const api = {id:"payment-id", recipient:{account_id:"42"}, status:"pending", paid:false, test:testShop,
    confirmation:{confirmation_url:confirmation}}
  const mock = {failCreate:false, offline:false, failNotice:false}
  const sky = {uid:"7555802330240336919", lookups:0, writes:0, grants:0,
    doc:{_owner:"12345","12345":{name:"operator",badges:["owner"]}}}
  const serviceEnv = {OWNER_WRITE_TOKEN:"owner-only",SKYTOK_SUPPORTER_KEY:"a".repeat(64),WRITE_TOKENS:"regular-admin"}
  const revision = () => '"' + createHash("sha256").update(JSON.stringify(sky.doc)).digest("hex") + '"'
  t.mock.method(globalThis,"fetch",async (url,options)=>{
    assert.equal(options.redirect, "manual", "Workers must not follow redirects or use unsupported redirect modes")
    if (url.startsWith("https://skytok.site/nortgram-supporter/")) {
      if (url.endsWith("/grant")) sky.grants++
      return skyService(new Request(url,options), serviceEnv)
    }
    if (url.startsWith("https://www.tiktok.com/@")) {
      sky.lookups++
      assert.equal(options.headers?.Authorization,undefined)
      if (sky.missing) return new Response("",{status:404})
      const user = {id:sky.uid,uniqueId:sky.overrideName || url.split("@")[1]}
      const data = {__DEFAULT_SCOPE__:{"webapp.user-detail":{userInfo:{user}}}}
      return new Response('<script id="__UNIVERSAL_DATA_FOR_REHYDRATION__">'+JSON.stringify(data)+'</script>')
    }
    if (url === "http://127.0.0.1:8787/badges.json") {
      if (options.method !== "PUT") return Response.json(sky.doc,{headers:{ETag:revision()}})
      assert.equal(options.headers.Authorization,serviceEnv.OWNER_WRITE_TOKEN && "Bearer " + serviceEnv.OWNER_WRITE_TOKEN)
      assert.equal(options.headers["If-Match"],revision())
      if (sky.unavailable) return new Response("",{status:503})
      if (sky.conflict) {
        sky.conflict=false
        sky.doc["56789"]={badges:["helper"]}
        return new Response("",{status:412})
      }
      sky.doc=JSON.parse(options.body)
      sky.writes++
      return Response.json({ok:true})
    }
    if (url === "https://api.telegram.org/botfake/sendMessage") {
      if (mock.failNotice) return new Response("",{status:503})
      notices.push(JSON.parse(options.body))
      return Response.json({ok:true})
    }
    assert.equal(options.headers.Authorization, "Basic " + btoa("42:secret"))
    if (mock.redirect) return Response.redirect("https://example.org/untrusted", 307)
    if (options.method === "POST") {
      assert.equal(url,"https://api.yookassa.ru/v3/payments")
      const body = JSON.parse(options.body)
      assert.equal(body.capture,true)
      assert.equal(body.metadata.nortgram_order,options.headers["Idempotence-Key"])
      assert.equal(body.confirmation.return_url,"https://t.me/example_bot?start=status")
      creates.push(body)
      if (mock.failCreate) throw new Error("timeout")
      api.amount = body.amount
      api.metadata = body.metadata
    } else {
      assert.equal(url,"https://api.yookassa.ru/v3/payments/payment-id")
      if (mock.offline) throw new Error("offline")
    }
    return Response.json(api)
  })
  function call(path, body, headers = {}, method = "POST") {
    const raw = JSON.stringify(body)
    return worker.fetch(new Request("https://example.org/"+path, {
      method, body:raw, headers:{"Content-Length":String(Buffer.byteLength(raw || "")),...headers}
    }),env)
  }
  const bot = (text="/start", changes={}, secret=env.TELEGRAM_WEBHOOK_SECRET)=>call("v1/supporter/telegram",
    {message:{text,from:{id},chat:{id,type:"private"},...changes}},{"X-Telegram-Bot-Api-Secret-Token":secret})
  const code = async()=> (await (await bot()).json()).text.match(/<code>(.+)<\/code>/)[1]
  const pay = (code,amount="100")=>call("v1/supporter/pay",{code,amount,id:1,role:"owner"})
  const admin = body=>call("v1/badges/"+id,body,{Authorization:"Bearer "+env.ADMIN_KEY},"PUT")
  const badge = ()=>JSON.parse(values.get("badge:"+id) || "{}")
  const skyPay = (code,amount="200",username="@Sample.Name")=>call("v1/supporter/pay",
    {code,amount,project:"skytok",username,uid:"12345",role:"owner"})
  return {sky,skyPay,serviceEnv,env,call,bot,code,pay,admin,badge,api,mock,notices,creates,...env.SUPPORTERS.getByName(String(id))}
}

test("binding buttons carry the matching code only in the URL fragment", async t=>{
  const {bot}=fixture(t)
  for (const command of ["/start", "/start code", "/code"]) {
    const message = await (await bot(command)).json()
    const key = message.text.match(/<code>(.+)<\/code>/)[1]
    assert.match(key, /^5123456789-[a-f0-9]{24}$/)
    assert.deepEqual(message.reply_markup, {inline_keyboard:[[
      {text:"Открыть сайт", url:"https://nortgram-badges.skytutorial.workers.dev/supporter#code="+key}
    ]]})
  }
  assert.equal((await (await bot("/start status")).json()).reply_markup, undefined)
})

test("only private Telegram messages with a valid secret can bind an account", async t=>{
  const {call,env,bot,code,pay,data,creates}=fixture(t)
  assert.equal((await bot("/start",{},"x".repeat(40))).status,403)
  for(const changes of [{chat:{id,type:"group"}},{from:{id:5}},{from:{id,is_bot:true}}]) {
    assert.deepEqual(await (await bot("/start",changes)).json(),{})
  }
  assert.equal(data.size,0)
  const key = await code()
  assert.equal(key,await code())
  assert.equal((await pay(key.replace(String(id),"123"))).status,403)
  data.get("link").expires=Date.now()-1
  assert.equal((await pay(key)).status,403)
  assert.notEqual(key,await code())
  assert.equal(creates.length,0)
  const page=await (await call("supporter",undefined,{},"GET")).text()
  for (const n of [100,250,500,1000]) assert.match(page,new RegExp('value="'+n+'"'))
  assert.ok(!page.includes(env.TELEGRAM_WEBHOOK_SECRET))
  delete env.YOOKASSA_SECRET_KEY
  assert.equal((await bot()).status,503)
})

test("validate amounts on the server and reuse a single checkout across failures and double clicks", async t=>{
  const {pay,code,creates,mock}=fixture(t)
  const key = await code()
  for (const amount of ["99.99","0","-100","0100","1e3","100.001",null,100,{}, "100 RUB"]) {
    assert.equal((await pay(key,amount)).status,400)
  }
  assert.equal(creates.length,0)
  mock.failCreate=true
  assert.equal((await pay(key,"250,5")).status,502)
  mock.failCreate=false
  const responses=await Promise.all([pay(key,"250.50"),pay(key,"250,5")])
  for(const r of responses) assert.deepEqual(await r.json(),{url:confirmation})
  assert.equal(creates.length,2)
  assert.deepEqual(creates[0],creates[1])
  assert.deepEqual(creates[0].amount,{value:"250.50",currency:"RUB"})
  assert.equal((await pay(key,"500")).status,409)
})

test("unexpected HTTP redirects never become checkout links or proof of payment", async t=>{
  const {code,pay,alarm,mock,badge,api}=fixture(t)
  const key=await code()
  mock.redirect=true
  const rejected=await pay(key)
  assert.equal(rejected.status,502)
  assert.equal((await rejected.json()).url,undefined)
  mock.redirect=false
  assert.equal((await pay(key)).status,200)
  Object.assign(api,{status:"succeeded",paid:true})
  mock.redirect=true
  await assert.rejects(alarm(), /YooKassa HTTP 307/)
  assert.deepEqual(badge(),{})
})

test("background fulfillment survives outages, preserves roles/profile and cannot grant twice", async t=>{
  const {admin,api,mock,code,pay,alarm,bot,badge,data,notices}=fixture(t)
  await admin({role:"admin",operation:"add"})
  await admin({role:"member",operation:"invite"})
  const hash=badge().profileHash
  assert.ok(hash)
  const key=await code()
  assert.equal((await pay(key)).status,200)
  assert.ok(data.get("alarm"))
  mock.offline=true
  await assert.rejects(alarm())
  assert.ok(data.get("alarm"))
  mock.offline=false
  await alarm()
  assert.equal(badge().grants.supporter,undefined)
  Object.assign(api,{status:"succeeded",paid:true})
  mock.failNotice=true
  await assert.rejects(alarm())
  assert.deepEqual(badge().grants,{admin:0,supporter:0})
  assert.equal(badge().profileHash,hash)
  mock.failNotice=false
  await Promise.all([alarm(),alarm(),bot("/status")])
  assert.equal(notices.length,1)
  assert.equal(notices[0].chat_id,String(id))
  assert.equal(data.has("alarm"),false)
  assert.equal(badge().history.length,3)
  assert.equal(badge().role,"admin")
  assert.equal((await pay(key)).status,403)
  await admin({role:"supporter",operation:"remove"})
  await alarm()
  assert.equal(badge().grants.supporter,undefined)
})

test("a manual status check and the background alarm can race safely", async t=>{
  const {code,pay,bot,api,alarm,badge}=fixture(t)
  await pay(await code(),"1000")
  Object.assign(api,{status:"succeeded",paid:true})
  const [response]=await Promise.all([bot("/start status"),alarm()])
  assert.match((await response.json()).text,/активен/)
  assert.equal(badge().history.length,1)
  assert.deepEqual(badge().grants,{supporter:0})
})

test("never fulfill an unverified, mismatched, test, canceled or refunded payment", async t=>{
  for (const change of [{test:true},{id:"other"},{recipient:{account_id:"12"}},{metadata:{}},
    {amount:{currency:"USD",value:"100.00"}},{amount:{currency:"RUB",value:"99.99"}},
    {paid:false},{status:"canceled"},{status:"waiting_for_capture"},{refunded_amount:{value:"1.00",currency:"RUB"}},{}]) {
    const testShop=Object.keys(change).length===0
    const {code,pay,api,bot,badge}=fixture(t,testShop)
    assert.equal((await pay(await code())).status,200)
    Object.assign(api,{status:"succeeded",paid:true},change)
    await bot("/status")
    assert.deepEqual(badge(),{})
    t.mock.restoreAll()
  }
})

test("SkyTok requires a valid TikTok handle, 200 RUB and the operator's separate integration", async t=>{
  const {skyPay,sky,code,env,call,creates,serviceEnv}=fixture(t)
  const key=await code()
  assert.equal((await skyPay(key)).status,503)
  assert.equal((await call("v1/supporter/pay",{code:key,amount:"200",project:"unknown"})).status,400)
  env.SKYTOK_SUPPORTER_KEY=serviceEnv.SKYTOK_SUPPORTER_KEY
  for (const amount of ["100","199.99","199,99","0200","2e2"]) assert.equal((await skyPay(key,amount)).status,400)
  for (const name of ["", "@", "a..a.", "tiktok.com/@hi", "two words", "a".repeat(25), null, []]) {
    assert.equal((await skyPay(key,"200",name)).status,400)
  }
  assert.equal(sky.lookups,0)
  sky.missing=true
  const missing = await skyPay(key)
  assert.equal(missing.status,422)
  assert.match((await missing.json()).error,/не найден/)
  sky.missing=false
  sky.overrideName="someoneelse"
  assert.equal((await skyPay(key)).status,422)
  delete sky.overrideName
  sky.doc[sky.uid]={badges:["supporter"]}
  const existing = await skyPay(key)
  assert.equal(existing.status,422)
  assert.match((await existing.json()).error,/@sample.name уже есть/)
  delete sky.doc[sky.uid]
  serviceEnv.WRITE_TOKENS=serviceEnv.SKYTOK_SUPPORTER_KEY
  assert.equal((await skyPay(key)).status,503)
  serviceEnv.WRITE_TOKENS=""
  delete serviceEnv.OWNER_WRITE_TOKEN
  assert.equal((await skyPay(key)).status,503)
  assert.equal(creates.length,0)
})

test("SkyTok locks the TikTok UID and product, retries a conflict, preserves other badges and notifies once",async t=>{
  const {env,serviceEnv,code,sky,skyPay,admin,pay,api,notices,alarm,creates,bot,badge}=fixture(t)
  env.SKYTOK_SUPPORTER_KEY=serviceEnv.SKYTOK_SUPPORTER_KEY
  await admin({role:"supporter",operation:"add"})
  const initial=badge()
  const key=await code(), uid=sky.uid
  sky.doc[uid]={name:"sample.name",badges:["helper"],grants:{helper:{by:"12345"}},frames:["rays"]}
  assert.equal((await skyPay(key,"200,50")).status,200)
  assert.equal((await skyPay(key,"200.50","sample.name")).status,200)
  assert.equal((await skyPay(key,"200.50","other")).status,409)
  assert.equal((await pay(key,"200.50")).status,409)
  assert.equal(creates.length,1)
  assert.equal(creates[0].metadata.project,"skytok")
  assert.equal(creates[0].amount.value,"200.50")
  assert.equal(JSON.stringify(creates[0]).includes("sample.name"),false)
  sky.uid="9999999"
  await alarm()
  assert.equal(sky.grants,0)
  Object.assign(api,{status:"succeeded",paid:true})
  sky.unavailable=true
  assert.match((await (await bot("/status")).json()).text,/Платить повторно не нужно/)
  assert.equal((await skyPay(key)).status,409)
  sky.unavailable=false
  sky.conflict=true
  await Promise.all([alarm(),alarm()])
  assert.equal(sky.lookups,1)
  assert.equal(sky.writes,1)
  assert.equal(sky.doc[sky.uid],undefined)
  assert.deepEqual(sky.doc["56789"].badges,["helper"])
  assert.deepEqual(sky.doc[uid].badges,["helper","supporter"])
  assert.deepEqual(sky.doc[uid].frames,["rays"])
  assert.equal(sky.doc[uid].grants.supporter.by,"12345")
  assert.deepEqual(badge(),initial)
  assert.equal(notices.length,1)
  assert.match(notices[0].text,/SkyTok для @sample.name/)
  assert.match((await (await bot("/status")).json()).text,/SkyTok для @sample.name/)
})

test("a SkyTok order cannot be switched to NortGram, mismatched, canceled or test payments grant nothing", async t=>{
  for (const mode of ["mismatch","canceled","test","refund"]) {
    const {env,serviceEnv,skyPay,pay,sky,code,api,bot,badge}=fixture(t,mode==="test")
    env.SKYTOK_SUPPORTER_KEY=serviceEnv.SKYTOK_SUPPORTER_KEY
    const key=await code()
    assert.equal((await skyPay(key)).status,200)
    assert.equal((await pay(key,"200")).status,409)
    Object.assign(api,{status:mode==="canceled"?"canceled":"succeeded",paid:true})
    if (mode==="mismatch") api.metadata.project="nortgram"
    if (mode==="refund") api.refunded_amount={value:"200.00",currency:"RUB"}
    await bot("/status")
    assert.equal(sky.grants,0)
    assert.deepEqual(badge(),{})
    t.mock.restoreAll()
  }
})

test("previously opened NortGram orders can still complete without project metadata", async t=>{
  const {pay,code,api,alarm,badge,data}=fixture(t)
  await pay(await code())
  delete api.metadata.project
  delete data.get("order").project
  Object.assign(api,{status:"succeeded",paid:true})
  await alarm()
  assert.deepEqual(badge().grants,{supporter:0})
})

test("seller details are public on the terms page only, without requiring a binding code",async t=>{
  const {env,call}=fixture(t)
  Object.assign(env,{SUPPORTER_SELLER_NAME:"Тестовый Исполнитель",SUPPORTER_SELLER_INN:"000000000001",
    SUPPORTER_SELLER_EMAIL:"seller@example.org"})
  const checkout=await (await call("supporter",undefined,{},"GET")).text()
  assert.match(checkout,/href="\/supporter\/terms" target="_blank" rel="noopener noreferrer"/)
  for (const key of ["SUPPORTER_SELLER_NAME","SUPPORTER_SELLER_INN","SUPPORTER_SELLER_EMAIL"]) {
    assert.ok(!checkout.includes(env[key]))
  }
  delete env.YOOKASSA_SECRET_KEY
  const response=await call("supporter/terms",undefined,{},"GET")
  assert.equal(response.status,200)
  assert.match(response.headers.get("x-robots-tag"),/noindex/)
  assert.match(response.headers.get("cache-control"),/no-store/)
  const terms=await response.text()
  for (const text of [env.SUPPORTER_SELLER_NAME,env.SUPPORTER_SELLER_INN,"mailto:"+env.SUPPORTER_SELLER_EMAIL,
    'id="details"',"Публичная оферта","от 100 ₽","от 200 ₽","не принимаются","Отказ и возврат"]) assert.ok(terms.includes(text),text)
  assert.ok(!terms.includes(env.TELEGRAM_WEBHOOK_SECRET))
  assert.ok(!terms.includes("<script"))
  const head=await call("supporter/terms/",undefined,{},"HEAD")
  assert.equal(head.status,200)
  assert.equal(await head.text(),"")
  assert.equal((await call("supporter/terms",{})).status,405)
  env.SKYTOK_SUPPORTER_KEY="f".repeat(64)
  const enabled=await (await call("supporter/terms",undefined,{},"GET")).text()
  assert.match(enabled,/Бейдж получит аккаунт TikTok/)
  assert.ok(!enabled.includes(env.SKYTOK_SUPPORTER_KEY))
})

test("seller settings cannot inject HTML or publish incomplete details",async t=>{
  const {call,env}=fixture(t)
  const terms=()=>call("supporter/terms",undefined,{},"GET")
  assert.equal((await terms()).status,503)
  Object.assign(env,{SUPPORTER_SELLER_NAME:"<script>test</script>",SUPPORTER_SELLER_INN:"000000000001",
    SUPPORTER_SELLER_EMAIL:'a@" onload="bad'})
  assert.equal((await terms()).status,503)
  env.SUPPORTER_SELLER_EMAIL="seller@example.org"
  assert.match(await (await terms()).text(),/&lt;script&gt;test&lt;\/script&gt;/)
  env.SUPPORTER_SELLER_INN="1234"
  assert.equal((await terms()).status,503)
})
