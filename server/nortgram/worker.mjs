const roles = new Set(["owner", "admin", "developer", "support", "tester", "designer", "none"])
const reply = (value, status = 200) => Response.json(value, {status, headers:{"Cache-Control":"no-store","X-Content-Type-Options":"nosniff"}})
async function authorized(request, env) {
  if (!env.ADMIN_KEY || env.ADMIN_KEY.length < 40) return false
  const hash = value => crypto.subtle.digest("SHA-256", new TextEncoder().encode(value))
  const [a,b] = await Promise.all([hash(request.headers.get("Authorization") || ""),hash("Bearer " + env.ADMIN_KEY)])
  return crypto.subtle.timingSafeEqual(a,b)
}
export default {
  async fetch(request, env) {
    const path = new URL(request.url).pathname
    if (path === "/v1/admin" && request.method === "GET") return reply({}, await authorized(request,env) ? 200 : 403)
    const match = /^\/v1\/badges\/([1-9][0-9]{0,15})$/.exec(path)
    if (!match) return reply({},404)
    const key = "badge:" + match[1]
    if (request.method === "GET") {
      const role = await env.BADGES.get(key)
      return reply({role: roles.has(role) ? role : "none"})
    }
    if (request.method !== "PUT") return reply({},405)
    if (!(await authorized(request,env))) return reply({},403)
    if (Number(request.headers.get("content-length") || Infinity) > 256) return reply({},413)
    const role = (await request.json().catch(() => null))?.role
    if (!roles.has(role)) return reply({},400)
    if (role === "none") await env.BADGES.delete(key)
    else await env.BADGES.put(key,role)
    return reply({role})
  }
}
