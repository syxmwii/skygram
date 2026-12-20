// SkyTok's public badge API and TikTok profile format are documented in
// https://git.skytok.site/skytok/SkyTok/src/branch/main/server (SkyTok, @nebeesny).
// Optional service run by the SkyTok operator, alongside their existing badge server.
import {createServer} from "node:http"
import {timingSafeEqual, createHash} from "node:crypto"
import {pathToFileURL} from "node:url"

const feed = "http://127.0.0.1:8787/badges.json"
const options = () => ({redirect:"manual", signal:AbortSignal.timeout(9000)})
const validUID = uid => typeof uid === "string" && /^[1-9]\d{4,24}$/.test(uid)
function tikTokName(input) {
  if (typeof input !== "string") return null
  const name = input.trim().replace(/^@/,"").toLowerCase()
  return /^[a-z0-9._]{2,24}$/.test(name) && !name.endsWith(".") ? name : null
}

// Resolve once, before checkout. A subsequent rename must never move a paid grant.
async function resolveProfile(name) {
  const response = await fetch("https://www.tiktok.com/@" + name, options())
  if (response.status === 404) return null
  if (!response.ok) throw new Error("Cannot verify TikTok profile")
  const html = await response.text()
  const data = /<script[^>]*\bid="__UNIVERSAL_DATA_FOR_REHYDRATION__"[^>]*>([\s\S]*?)<\/script>/.exec(html)
  if (!data) throw new Error("TikTok profile unavailable")
  const detail = JSON.parse(data[1]).__DEFAULT_SCOPE__?.["webapp.user-detail"]
  const user = detail?.userInfo?.user
  if (!validUID(user?.id) || tikTokName(user.uniqueId) !== name) return null
  return {uid:user.id, name}
}

async function registry() {
  const response = await fetch(feed, {...options(), headers:{"Cache-Control":"no-cache"}})
  if (!response.ok) throw new Error("SkyTok registry unavailable")
  const text = await response.text()
  // SkyTok compares If-Match against the SHA-256 of the current document.
  const etag = '"' + createHash("sha256").update(text).digest("hex") + '"'
  if (response.headers.get("etag")?.replace(/^W\//, "") !== etag) throw new Error("Missing SkyTok revision")
  const doc = JSON.parse(text)
  if (!validUID(doc?._owner) || !doc[doc._owner]?.name) throw new Error("Unexpected SkyTok registry")
  return {doc,etag}
}

async function prepareSkyTok(name) {
  const target = await resolveProfile(name)
  if (!target) return {error:"not_found"}
  const {doc} = await registry()
  if (doc[target.uid]?.badges?.includes("supporter")) return {error:"already_granted"}
  return {target}
}

async function grantSkyTok(env, target) {
  if (!validUID(target?.uid) || !target.name || tikTokName(target.name) !== target.name) {
    throw new Error("Invalid SkyTok grant")
  }
  for (let attempt = 0; attempt < 3; attempt++) {
    const {doc,etag} = await registry()
    const previous = doc[target.uid] ?? {badges:[],name:target.name}
    if (!Array.isArray(previous.badges)) throw new Error("Unexpected SkyTok user")
    if (previous.badges.includes("supporter")) return
    const grant = {by:doc._owner, byName:doc[doc._owner].name, at:Math.floor(Date.now()/1000)}
    doc[target.uid] = {...previous, badges:[...previous.badges,"supporter"],
      grants:{...previous.grants,supporter:grant}}
    const saved = await fetch(feed, {...options(), method:"PUT", headers:{
      "Content-Type":"application/json", "If-Match":etag, Authorization:"Bearer " + env.OWNER_WRITE_TOKEN
    }, body:JSON.stringify(doc)})
    if (saved.status === 412) continue
    if (!saved.ok || (await saved.json()).ok !== true) throw new Error("SkyTok grant failed")
    return
  }
  throw new Error("SkyTok registry changed")
}

// Only the SkyTok operator provisions this distinct key. The existing admin and
// owner credentials are never valid client credentials on this interface.
export async function handle(request, env) {
  const secret = env.SKYTOK_SUPPORTER_KEY
  if (!env.OWNER_WRITE_TOKEN || !/^[0-9a-f]{64}$/.test(secret || "") || secret === env.OWNER_WRITE_TOKEN ||
      (env.WRITE_TOKENS || "").split(",").some(key => key.trim() === secret)) return Response.json({}, {status:503})
  const header = Buffer.from(request.headers.get("authorization") || "")
  const expected = Buffer.from("Bearer " + secret)
  if (header.length !== expected.length || !timingSafeEqual(header, expected)) return Response.json({}, {status:403})
  const path = new URL(request.url).pathname
  if (request.method !== "POST") return Response.json({}, {status:405})
  const data = await request.json().catch(()=>null)
  const name = tikTokName(data?.name)
  if (!name || name !== data.name) return Response.json({}, {status:400})
  if (path === "/nortgram-supporter/resolve") {
    const result = await prepareSkyTok(name)
    return Response.json(result, {status:result.error ? 422 : 200})
  }
  if (path !== "/nortgram-supporter/grant" || !validUID(data.uid)) return Response.json({}, {status:400})
  await grantSkyTok(env, {uid:data.uid,name})
  return Response.json({granted:true, uid:data.uid})
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  createServer(async (req,res) => {
    res.setHeader("Cache-Control","no-store")
    res.setHeader("Content-Type","application/json")
    try {
      if (req.method !== "POST") return res.writeHead(405).end("{}")
      if (Number(req.headers["content-length"]) > 512) return res.writeHead(413).end("{}")
      const chunks = []
      let size = 0
      for await (const chunk of req) {
        size += chunk.length
        if (size > 512) return res.writeHead(413).end("{}")
        chunks.push(chunk)
      }
      const result = await handle(new Request("http://localhost" + req.url, {
        method:"POST", headers:{authorization:req.headers.authorization || ""}, body:Buffer.concat(chunks)
      }),process.env)
      res.writeHead(result.status).end(await result.text())
    } catch { res.writeHead(502).end("{}") }
  }).listen(8791,"127.0.0.1")
}
