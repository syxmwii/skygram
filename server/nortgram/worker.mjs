import {guestbook} from "./guestbook.mjs"
import {services} from "./services.mjs"
const roles = new Set(["owner", "admin", "developer", "support", "tester", "designer", "premium", "early", "member", "none"])
const reply = (value, status = 200) => Response.json(value, {status, headers:{"Cache-Control":"no-store","X-Content-Type-Options":"nosniff"}})
const updateManifestKey = "update:custom"
const updateChannelURL = "https://t.me/NortGram"
async function authorized(request, env) {
  if (!env.ADMIN_KEY || env.ADMIN_KEY.length < 40) return false
  const hash = value => crypto.subtle.digest("SHA-256", new TextEncoder().encode(value))
  const [a,b] = await Promise.all([hash(request.headers.get("Authorization") || ""),hash("Bearer " + env.ADMIN_KEY)])
  return crypto.subtle.timingSafeEqual(a,b)
}
function decode(raw) {
  if (roles.has(raw)) return {role:raw}
  try { return JSON.parse(raw) || {} } catch { return {} }
}
const priority = ["owner","admin","developer","support","designer","tester","early","premium","member"]
function visible(record) {
  const values = record.grants || {[record.role]:record.until || 0}
  const grants = {}
  for (const role of priority) {
    if (values[role] === 0 || values[role] > Date.now()) grants[role] = values[role]
  }
  const role = Object.keys(grants)[0] || "none"
  return {role, until:grants[role] || 0, grants}
}
const digest = async value => {
  const bytes = await crypto.subtle.digest("SHA-256",new TextEncoder().encode(value))
  return Array.from(new Uint8Array(bytes), x => x.toString(16).padStart(2,"0")).join("")
}
async function publicDetails(env, id, record) {
  const current = visible(record)
  if (record.profileHash) {
    const profile = decode(await env.BADGES.get("profile:"+id+":"+record.profileHash))
    if (profile.published) {
      current.grants.member = 0
      if (profile.premium) current.grants.premium = 0
      const result = visible(current)
      if (profile.premium && profile.emoji && (!profile.expires || profile.expires > Date.now())) {
        result.emoji = profile.emoji
        result.expires = profile.expires
      }
      return result
    }
  }
  return current
}
export default {
  async fetch(request, env) {
    const url = new URL(request.url)
    const path = url.pathname
    if (path.startsWith("/v1/guestbooks/")) return guestbook(request, env, digest)
    if (path === "/v1/updates/custom") {
      if (request.method === "GET") {
        const manifest = await env.BADGES.get(updateManifestKey)
        return manifest ? new Response(manifest, {status: 200, headers: {"Content-Type": "application/json", "Cache-Control": "no-store", "X-Content-Type-Options": "nosniff"}}) : reply({}, 404)
      }
      if (request.method !== "PUT" || !(await authorized(request, {ADMIN_KEY: env.BUILD_KEY}))) return reply({}, 403)
      if (Number(request.headers.get("content-length") || Infinity) > 4096) return reply({}, 413)
      const body = await request.json().catch(() => null)
      const build = typeof body?.build === "number" ? body.build : Number(body?.build)
      const version = typeof body?.version === "string" ? body.version.trim() : ""
      if (!Number.isSafeInteger(build) || build <= 0 || build > 999999999999 || !version || version.length > 64 || body?.url !== updateChannelURL) return reply({}, 400)
      const manifest = {build, version, url: updateChannelURL}
      const previous = await env.BADGES.get(updateManifestKey)
      if (previous) {
        const old = JSON.parse(previous)
        if (old.build > build) return reply({}, 409)
        if (old.build === build && JSON.stringify(old) !== JSON.stringify(manifest)) return reply({}, 409)
      }
      if (!previous || JSON.stringify(JSON.parse(previous)) !== JSON.stringify(manifest)) await env.BADGES.put(updateManifestKey, JSON.stringify(manifest))
      return reply(manifest)
    }
    if (path.startsWith("/v1/builds/") || path.startsWith("/v1/market/")) return services(request,env,authorized)
    if (path === "/v1/admin" || path === "/v1/admin/list") {
      if (!(await authorized(request,env))) return reply({},403)
      if (request.method !== "GET") return reply({},405)
      if (path === "/v1/admin") return reply({})
      const cursor = url.searchParams.get("cursor") || undefined
      const result = await env.BADGES.list({prefix:"badge:", limit:40, cursor})
      const entries = await Promise.all(result.keys.map(async key => {
        const record = key.metadata || decode(await env.BADGES.get(key.name))
        return {id:key.name.slice(6), ...await publicDetails(env,key.name.slice(6),record), updated:record.updated || 0}
      }))
      return reply({entries,cursor:result.list_complete ? "" : result.cursor})
    }
    const profile = /^\/v1\/profile\/([1-9][0-9]{0,15})$/.exec(path)
    if (profile && request.method === "PUT") {
      const token = /^Bearer ([0-9a-f]{64})$/.exec(request.headers.get("Authorization") || "")
      if (!token) return reply({},403)
      const id = profile[1]
      const hash = await digest(token[1])
      const record = decode(await env.BADGES.get("badge:"+id))
      if (record.profileHash !== hash) return reply({},403)
      if (Number(request.headers.get("content-length") || Infinity) > 256) return reply({},413)
      const {published,premium,emoji="",expires=0} = await request.json().catch(() => null) || {}
      if (typeof published !== "boolean" || typeof premium !== "boolean" || typeof emoji !== "string" ||
          (emoji && (!/^[1-9][0-9]{0,18}$/.test(emoji) || BigInt(emoji) > 9223372036854775807n)) ||
          !Number.isSafeInteger(expires) || expires < 0 || expires > 4102444800000) return reply({},400)
      const value = published ? {published,premium,emoji:premium ? emoji : "",expires} : {published:false}
      await env.BADGES.put("profile:"+id+":"+hash,JSON.stringify(value))
      return reply({published})
    }
    const match = /^\/v1\/badges\/([1-9][0-9]{0,15})(\/history)?$/.exec(path)
    if (!match) return reply({},404)
    const key = "badge:" + match[1]
    if (request.method === "GET" && !match[2]) {
      const current = await publicDetails(env,match[1],decode(await env.BADGES.get(key)))
      return reply(url.searchParams.get("details") === "1" ? current : {role: current.role})
    }
    if (!(await authorized(request,env))) return reply({},403)
    if (request.method === "GET" && match[2]) {
      const record = decode(await env.BADGES.get(key))
      return reply({history:record.history || []})
    }
    if (request.method !== "PUT" || match[2]) return reply({},405)
    if (Number(request.headers.get("content-length") || Infinity) > 256) return reply({},413)
    const {role,until=0,operation="replace"} = await request.json().catch(() => null) || {}
    if (!["replace","add","remove","invite"].includes(operation) || (operation === "invite" && role !== "member") || !roles.has(role) || !Number.isSafeInteger(until) || (until !== 0 && (until <= Date.now() || until > 4102444800000))) return reply({},400)
    const previous = decode(await env.BADGES.get(key))
    const grants = operation === "replace" || role === "none" ? {} : visible(previous).grants
    let profileHash = previous.profileHash
    let token
    if (operation === "invite") {
      token = Array.from(crypto.getRandomValues(new Uint8Array(32)), x => x.toString(16).padStart(2,"0")).join("")
      profileHash = await digest(token)
    } else if (role === "none" || (operation === "remove" && role === "member")) {
      delete grants.member
      profileHash = undefined
    } else if (operation === "remove") delete grants[role]
    else if (role !== "none") grants[role] = until
    const updated = Date.now()
    const entry = {role, operation, until:role === "none" || operation === "remove" ? 0 : until, updated}
    const history = [entry,...(previous.history || [])].slice(0,30)
    const metadata = {...visible({grants}), updated, profileHash}
    await env.BADGES.put(key, JSON.stringify({...metadata,history}), {metadata})
    if (previous.profileHash && previous.profileHash !== profileHash) {
      await env.BADGES.delete("profile:"+match[1]+":"+previous.profileHash)
    }
    return reply({role, grants:metadata.grants, token})
  }
}
