// Public catalog entries are bundled with the Worker or explicitly approved by a moderator.
// No plugin is evaluated on the server. Code runs locally after user installation.
const packaged = [
  ["nortgram.datetime", "Дата и время", "Команды /date и /time вставляют сегодняшнюю дату или местное время при отправке.",
   `wg.intercept("message.beforeSend", function (message) {
    if (message.text !== "/date" && message.text !== "/time") return wg.HookResult.continue();
    var now = new Date();
    var pad = function (n) { return ("0" + n).slice(-2); };
    return wg.HookResult.modify({text: message.text === "/date"
        ? pad(now.getDate()) + "." + pad(now.getMonth()+1) + "." + now.getFullYear()
        : pad(now.getHours()) + ":" + pad(now.getMinutes())});
});`],
  ["nortgram.checklist", "Чек-лист", "Начните сообщение с /list и новой строки. Плагин добавит ☐ перед каждым пунктом.",
   `wg.intercept("message.beforeSend", function (message) {
    if (message.text.indexOf("/list\\n") !== 0) return wg.HookResult.continue();
    var text = message.text.slice(6).split("\\n").map(function (line) {
        return line.trim() ? "☐ " + line : "";
    }).join("\\n");
    return text.trim() && text.length <= 4096 ? wg.HookResult.modify({text:text}) : wg.HookResult.continue();
});`]
]
const hash = async data => Array.from(new Uint8Array(await crypto.subtle.digest("SHA-256",data)), b=>b.toString(16).padStart(2,"0")).join("")
const encoder = new TextEncoder()
const json = (obj,status=200)=>Response.json(obj,{status,headers:{"Cache-Control":"no-store","X-Content-Type-Options":"nosniff"}})
const error = (reason,status=400)=>json({error:reason},status)
const read = async (kv,key)=>JSON.parse(await kv.get(key) || "null")
const inspect = source => {
  const findings = []
  if (/\beval\s*\(|\bFunction\s*\(/.test(source)) findings.push({level:"danger",text:"Динамическое выполнение кода"})
  if (/messages\.intercept|messages\.read/.test(source)) findings.push({level:"warn",text:"Плагин получает доступ к сообщениям"})
  if (/https?:\/\/|network\.|wg\.http/.test(source)) findings.push({level:"warn",text:"Возможны сетевые запросы"})
  return {verdict:findings.some(x=>x.level==="danger")?"danger":"warn",findings:[...findings,{level:"info",text:"Статическая проверка не гарантирует безопасность. Проверьте разрешения."}]}
}
const builtins = () => Promise.all(packaged.map(async ([slug,name,description,code])=>{
  const source = ["// @id "+slug,"// @name "+name,"// @version 1.0","// @author NortGram","// @description "+description,"// @permissions messages.intercept",code].join("\n")
  const data = encoder.encode(source)
  return {source,entry:{slug,name,description,author:{name:"NortGram"},version:"1.0",permissions:["messages.intercept"],domains:[],scan:inspect(source),file:{ext:"js",size:data.length,sha256:await hash(data)}}}
}))
function asset(bytes,type) {
  return new Response(bytes,{headers:{"Content-Type":type,"X-Content-Type-Options":"nosniff","Content-Security-Policy":"default-src 'none'; sandbox","Cache-Control":"no-store"}})
}
export async function services(request,env,authorized) {
  const url = new URL(request.url), method = request.method, kv = env.BADGES
  const path = url.pathname.slice(3)
  const build = /^\/builds\/(custom|standard)\/([1-9]\d{0,11})$/.exec(path)
  if (build) {
    const key = "integrity:"+build[1]+":"+build[2]
    if (method === "GET") {
      const current = await read(kv,key)
      return current ? json(current) : error("not_found",404)
    }
    if (method !== "PUT" || !await authorized(request,{ADMIN_KEY:env.BUILD_KEY})) return error("forbidden",403)
    if (Number(request.headers.get("content-length")||Infinity)>262143) return error("too_large",413)
    const value = await request.json().catch(()=>null)
    if (value?.build !== Number(build[2]) || !value.images || typeof value.images!=="object" || Array.isArray(value.images)) return error("bad_build")
    const entries = Object.entries(value.images)
    if (!entries.some(([name])=>!name.includes("/")) || entries.some(([name,d])=>!name || name.includes("..") || typeof d!=="string" || !/^[a-f0-9]{64}$/.test(d))) return error("bad_images")
    const normalized = {build:value.build,images:Object.fromEntries(entries.sort(([a],[b])=>a.localeCompare(b)))}
    const prior = await read(kv,key)
    if (prior && JSON.stringify(prior)!==JSON.stringify(normalized)) return error("build_exists",409)
    if (!prior) await kv.put(key,JSON.stringify(normalized))
    return json({build:value.build})
  }
  if (!path.startsWith("/market/")) return error("not_found",404)
  const base = url.origin+"/v1/market"
  const respond = entry=>({...entry,downloadUrl:base+"/files/"+entry.slug+".js",pageUrl:"https://t.me/NortGram",
    media:(entry.media||[]).map((type,i)=>({kind:type.startsWith("video")?"video":"image",url:base+"/media/"+entry.sid+"/"+i}))})
  const catalog = await builtins()
  const slugPath = /^\/market\/(api\/plugins|files)\/([a-z0-9_.-]{1,84})$/.exec(path)
  const slug = slugPath?.[1]==="files" ? slugPath[2].replace(/\.js$/,"") : slugPath?.[2]
  const files = async () => {
    const result = []
    let cursor
    do {
      const page = await kv.list({prefix:"live:",limit:200,cursor})
      for (const key of page.keys) if (key.metadata) result.push(key.metadata)
      cursor = page.list_complete ? null : page.cursor
    } while (cursor && result.length<1000)
    return result
  }
  if (method==="GET" && path==="/market/api/plugins") {
    const q=(url.searchParams.get("q")||"").trim().toLowerCase()
    const items=[...catalog.map(p=>p.entry),...await files()].filter(p=>[p.name,p.description,p.slug,p.author?.name].join(" ").toLowerCase().includes(q))
    items.sort((a,b)=>url.searchParams.get("sort")==="popular" ? (b.downloads||0)-(a.downloads||0) : (b.updatedAt||0)-(a.updatedAt||0))
    return json({items:items.map(respond)})
  }
  if (method==="GET" && slug) {
    const builtin = catalog.find(p=>p.entry.slug===slug)
    const entry = builtin?.entry || await read(kv,"live:"+slug)
    if (!entry) return error("not_found",404)
    if (slugPath[1]==="api/plugins") return json({plugin:respond(entry)})
    const data = builtin?.source || await kv.get("source:"+entry.sid)
    return data ? asset(data,"application/octet-stream") : error("not_found",404)
  }
  const media = /^\/market\/media\/([a-f0-9-]{36})\/([0-3])$/.exec(path)
  if (method==="GET" && media) {
    const entry = await read(kv,"submission:"+media[1])
    if (!entry || (await read(kv,"live:"+entry.slug))?.sid!==entry.sid || !entry.media[media[2]]) return error("not_found",404)
    return asset(await kv.get("media:"+entry.sid+":"+media[2],"arrayBuffer"),entry.media[media[2]])
  }
  const review = /^\/market\/review(?:\/([a-f0-9-]{36}))?$/.exec(path)
  if (review) {
    if (!await authorized(request,env)) return error("forbidden",403)
    if (!review[1] && method==="GET") {
      const page=await kv.list({prefix:"submission:",cursor:url.searchParams.get("cursor")||undefined,limit:40})
      return json({entries:page.keys.map(k=>k.name.slice(11)),cursor:page.cursor||""})
    }
    const key="submission:"+review[1], entry=await read(kv,key)
    if (!entry) return error("not_found",404)
    if (method==="GET") return json({entry,source:await kv.get("source:"+entry.sid)})
    if (method!=="PUT") return error("method",405)
    const body=await request.json().catch(()=>null)
    if (!["approved","rejected"].includes(body?.status) || entry.status!=="pending") return error("bad_review")
    if (body.status==="approved") {
      const current=await read(kv,"live:"+entry.slug)
      if (current && current.author.id!==entry.author.id) return error("slug_taken",409)
      const metadata={slug:entry.slug,sid:entry.sid,name:entry.name,description:entry.description,author:entry.author,version:entry.version,updatedAt:Date.now()/1000,file:entry.file}
      if (encoder.encode(JSON.stringify(metadata)).length>1024) return error("too_large",413)
      await kv.put("live:"+entry.slug,JSON.stringify({...entry,status:"live",updatedAt:metadata.updatedAt}),{metadata})
    }
    await kv.put(key,JSON.stringify({...entry,status:body.status,reason:String(body.reason||"").slice(0,200)}))
    return json({status:body.status})
  }
  if (path==="/market/api/scan" && method==="POST") {
    if (Number(request.headers.get("content-length")||Infinity)>2097152) return error("file_too_large",413)
    const source=await request.text()
    return json({scan:inspect(source)})
  }
  const id=request.headers.get("X-NortGram-Account")||""
  const token=/^Bearer ([a-f0-9]{64})$/.exec(request.headers.get("Authorization")||"")
  if (!/^[1-9]\d{0,15}$/.test(id) || !token || (await read(kv,"badge:"+id))?.profileHash!==await hash(encoder.encode(token[1]))) return error("unverified",403)
  if (path==="/market/api/mine" && method==="GET") {
    const list=await kv.list({prefix:"mine:"+id+":",limit:30})
    const submissions=await Promise.all(list.keys.map(k=>read(kv,"submission:"+k.name.split(":")[2])))
    return json({verified:true,plugins:(await files()).filter(p=>p.author.id===id).map(respond),submissions:submissions.filter(Boolean)})
  }
  if (slug && method==="DELETE" && slugPath[1]==="api/plugins") {
    if ((await read(kv,"live:"+slug))?.author.id!==id) return error("forbidden",403)
    await kv.delete("live:"+slug)
    return json({removed:true})
  }
  if (path!=="/market/api/submit" || method!=="POST") return error("not_found",404)
  if (Number(request.headers.get("content-length")||Infinity)>16000000) return error("too_large",413)
  if ((await kv.list({prefix:"quota:"+id+":",limit:6})).keys.length>=5) return error("rate_limited",429)
  const form=await request.formData().catch(()=>null), file=form?.get("file")
  if (!file || typeof file==="string" || !/\.js$/i.test(file.name) || !file.size || file.size>2097152) return error("bad_plugin")
  let meta
  try { meta=JSON.parse(form.get("meta")) } catch { return error("bad_plugin") }
  if (!meta || typeof meta.name!=="string" || !meta.name.trim() || meta.name.length>60) return error("bad_name")
  if (typeof meta.description!=="string" || meta.description.trim().length<10 || meta.description.length>300) return error("bad_description")
  const source=await file.text(), scan=inspect(source)
  if (scan.verdict==="danger" || source.includes("\0")) return error("bad_plugin")
  const fields=Object.fromEntries([...source.split("\n").slice(0,60).join("\n").matchAll(/^\/\/\s*@([a-z]+) (.+)$/gm)].map(m=>[m[1],m[2].trim()]))
  const name=fields.id
  if (!/^[a-z0-9][a-z0-9._-]{1,79}$/.test(name||"") || name.startsWith("nortgram.")) return error("bad_plugin_id")
  const existing=await read(kv,"live:"+name)
  if (existing && existing.author.id!==id) return error("slug_taken",409)
  const uploads=form.getAll("media")
  if (uploads.length>4 || uploads.some(f=>!["image/jpeg","video/mp4","video/quicktime"].includes(f.type))) return error("unsupported_media")
  const sid=crypto.randomUUID(), createdAt=Date.now()/1000
  const entry={sid,slug:name,name:meta.name.trim(),description:meta.description.trim(),about:String(meta.about||"").slice(0,4000),changelog:String(meta.changelog||"").slice(0,2000),
    file:{size:encoder.encode(source).length,ext:"js",sha256:await hash(encoder.encode(source))},author:{id,name:String(meta.author?.name||id).slice(0,60)},status:"pending",createdAt,
    version:(fields.version||"1.0").slice(0,24),permissions:(fields.permissions||"").split(/[ ,]+/).filter(Boolean),domains:(fields.domains||"").split(/[ ,]+/).filter(Boolean),media:uploads.map(f=>f.type),scan}
  await kv.put("quota:"+id+":"+sid,"1",{expirationTtl:86400})
  await kv.put("source:"+sid,source)
  for (const [i,f] of uploads.entries()) await kv.put("media:"+sid+":"+i,await f.arrayBuffer())
  await kv.put("submission:"+sid,JSON.stringify(entry))
  await kv.put("mine:"+id+":"+sid,"1")
  return json({submission:entry})
}
