const roles = new Set(["owner", "admin", "developer", "support", "tester", "designer", "premium", "early", "supporter", "member", "none"])
function decode(raw) {
  if (roles.has(raw)) return {role:raw}
  try { return JSON.parse(raw) || {} } catch { return {} }
}
const priority = ["owner","admin","developer","support","designer","tester","early","supporter","premium","member"]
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
export {roles, decode, visible, digest}

export async function saveBadge(env, id, previous, {role, operation, until}, storage) {
    const key = "badge:" + id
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
    const record = {...metadata,history}
    await env.BADGES.put(key, JSON.stringify(record), {metadata})
    if (storage) await storage.put("badge", record)
    if (previous.profileHash && previous.profileHash !== profileHash) {
      await env.BADGES.delete("profile:"+id+":"+previous.profileHash)
    }
    return {role, grants:metadata.grants, token}
}
