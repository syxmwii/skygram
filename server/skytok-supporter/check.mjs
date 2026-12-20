// Read-only check. Never call /grant or follow redirects with the credential.
const key = process.env.SKYTOK_SUPPORTER_KEY
if (!/^[0-9a-f]{64}$/.test(key || "")) throw new Error("Проверьте SKYTOK_SUPPORTER_KEY")
const name = (process.argv[2] || "tiktok").toLowerCase().replace(/^@/,"")
if (!/^[a-z0-9._]{2,24}$/.test(name) || name.endsWith(".")) throw new Error("Укажите ник TikTok")
const base = process.argv[3] === "--public" ? "https://skytok.site" : "http://127.0.0.1:8791"
const response = await fetch(base + "/nortgram-supporter/resolve", {
  method:"POST", redirect:"manual", signal:AbortSignal.timeout(12000),
  headers:{Authorization:"Bearer " + key, "Content-Type":"application/json"},
  body:JSON.stringify({name})
})
const data = await response.json().catch(()=>null)
if (response.status === 422 && data?.error === "already_granted") {
  console.log("Профиль найден. Бейдж уже есть. Записей не выполнялось.")
} else if (response.ok && data?.target?.name === name && typeof data.target.uid === "string" && /^[1-9]\d{4,24}$/.test(data.target.uid)) {
  console.log("Профиль найден. Реестр доступен. Записей не выполнялось.")
} else {
  console.error("Не удалось проверить профиль. HTTP " + response.status)
  process.exitCode = 1
}
