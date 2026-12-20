// Run from server/nortgram after deploying the Worker. Never print tokens or API error bodies.
import {spawnSync} from "node:child_process"
import {randomBytes} from "node:crypto"
import {readFileSync} from "node:fs"
import {parseEnv} from "node:util"

const origin = "https://nortgram-badges.skytutorial.workers.dev"
const webhook = origin + "/v1/supporter/telegram"
const {TELEGRAM_BOT_TOKEN, YOOKASSA_SHOP_ID, YOOKASSA_SECRET_KEY} = parseEnv(readFileSync(".env.supporter","utf8"))
if (!TELEGRAM_BOT_TOKEN || !YOOKASSA_SHOP_ID || !YOOKASSA_SECRET_KEY) throw new Error("Заполните .env.supporter")

async function api(url, options) {
  try {
    const response = await fetch(url, {...options, redirect:"error", signal:AbortSignal.timeout(25000)})
    if (!response.ok) throw new Error()
    return await response.json()
  } catch {
    throw new Error("Проверьте доступность API и ключи. Данные запроса скрыты.")
  }
}
async function telegram(method, body = {}) {
  const result = await api("https://api.telegram.org/bot" + TELEGRAM_BOT_TOKEN + "/" + method, {
    method:"POST", headers:{"Content-Type":"application/json"}, body:JSON.stringify(body)
  })
  if (!result.ok) throw new Error(method + " failed")
  return result.result
}
const bot = await telegram("getMe")
const before = await telegram("getWebhookInfo")
if (before.url && before.url !== webhook) throw new Error("У бота уже настроен другой webhook")
const shop = await api("https://api.yookassa.ru/v3/me", {
  headers:{Authorization:"Basic " + btoa(YOOKASSA_SHOP_ID + ":" + YOOKASSA_SECRET_KEY)}
})
if (shop.account_id !== YOOKASSA_SHOP_ID || shop.status !== "enabled" || typeof shop.test !== "boolean" || shop.fiscalization_enabled) {
  throw new Error("Проверьте магазин и настройки фискализации. Отправка состава чека не реализована.")
}
const secret = randomBytes(32).toString("hex")
const secrets = {TELEGRAM_BOT_TOKEN, TELEGRAM_BOT_NAME:bot.username, TELEGRAM_WEBHOOK_SECRET:secret,
  YOOKASSA_SHOP_ID, YOOKASSA_SECRET_KEY, YOOKASSA_TEST:String(shop.test)}
const wrangler = spawnSync("npx", ["wrangler@4","secret","bulk"], {
  input:JSON.stringify(secrets), stdio:["pipe","inherit","inherit"]
})
if (wrangler.status !== 0) throw new Error("Не удалось сохранить секреты Worker")
// Wait for the new Worker version before letting Telegram deliver updates to it.
// The response is inspected locally, so the probe never sends a Telegram message.
for (let attempt = 0; ; attempt++) {
  try {
    const probe = await api(webhook, {
      method:"POST", headers:{"Content-Type":"application/json","X-Telegram-Bot-Api-Secret-Token":secret},
      body:JSON.stringify({message:{chat:{id:bot.id,type:"private"},from:{id:bot.id},text:"/start"}})
    })
    if (probe.method !== "sendMessage" || probe.chat_id !== String(bot.id)) throw new Error()
    break
  } catch {
    if (attempt === 9) throw new Error("Worker не ответил на проверку /start")
    await new Promise(resolve => setTimeout(resolve,3000))
  }
}
await telegram("setWebhook", {url:webhook, secret_token:secret, allowed_updates:["message"]})
await telegram("setMyCommands", {commands:[
  {command:"start",description:"Получить код привязки NortGram"},
  {command:"status",description:"Проверить бейдж «Саппортер»"},
  {command:"paysupport",description:"Помощь с платежом"}
]})
const after = await telegram("getWebhookInfo")
if (after.url !== webhook) throw new Error("Проверьте webhook")
console.log("@" + bot.username, shop.test ? "Тестовый магазин" : "Боевой магазин", origin + "/supporter")
