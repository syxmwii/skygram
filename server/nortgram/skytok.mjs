// The SkyTok owner provisions a dedicated supporter-only endpoint. No SkyTok
// admin/owner token or access to the full badge registry is needed here.
export const skyTokEnabled = env => /^[0-9a-f]{64}$/.test(env.SKYTOK_SUPPORTER_KEY || "")

export function tikTokName(input) {
  if (typeof input !== "string") return null
  const name = input.trim().replace(/^@/,"").toLowerCase()
  return /^[a-z0-9._]{2,24}$/.test(name) && !name.endsWith(".") ? name : null
}

async function requestSkyTok(env, action, data) {
  if (!skyTokEnabled(env)) throw new Error("SkyTok disabled")
  const response = await fetch("https://skytok.site/nortgram-supporter/" + action, {
    method:"POST", redirect:"manual", signal:AbortSignal.timeout(12000),
    headers:{Authorization:"Bearer " + env.SKYTOK_SUPPORTER_KEY, "Content-Type":"application/json"},
    body:JSON.stringify(data)
  })
  if (action === "resolve" && response.status === 422) {
    const {error} = await response.json()
    if (error === "not_found" || error === "already_granted") return {error}
  }
  if (!response.ok) throw new Error("SkyTok unavailable")
  return response.json()
}

export async function prepareSkyTok(env, name) {
  const result = await requestSkyTok(env, "resolve", {name})
  if (result?.error) return result
  const target = result.target
  if (target?.name !== name || typeof target.uid !== "string" || !/^[1-9]\d{4,24}$/.test(target.uid)) throw new Error("Unexpected TikTok profile")
  return {target:{uid:target.uid, name}}
}

export async function grantSkyTok(env, target) {
  const result = await requestSkyTok(env, "grant", target)
  if (result?.granted !== true || result.uid !== target.uid) throw new Error("SkyTok grant unconfirmed")
}
