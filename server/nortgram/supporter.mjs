import {skyTokEnabled, tikTokName, prepareSkyTok, grantSkyTok} from "./skytok.mjs"
import {decode, saveBadge, visible} from "./badges.mjs"
import {checkout} from "./checkout.mjs"

const json = (body, status = 200) => Response.json(body, {status, headers:{"Cache-Control":"no-store"}})
const error = (text, status = 400) => json({error:text}, status)
const active = "💗 Бейдж «Саппортер» активен бессрочно. Включите «Бейджи NortGram» в разделе «Поддержка» и заново откройте профиль через пару минут."
const waiting = "ЮKassa пока не подтвердила платёж. Я проверю его автоматически и пришлю результат. Для ручной проверки отправьте /status."
const siteURL = "https://nortgram-badges.skytutorial.workers.dev/supporter"
const skyGranted = name => "💗 Бейдж «Саппортер» выдан в SkyTok для @" + name + "."
const granting = "ЮKassa подтвердила оплату. Выдача бейджа SkyTok ещё идёт. Платить повторно не нужно. Если бейдж долго не появляется, отправьте /paysupport."
const minute = 60_000
const encoder = new TextEncoder()

// Keep amounts decimal throughout. A browser cannot lower the server threshold.
function rubles(value, project) {
  if (typeof value !== "string" || !/^[1-9]\d{2,8}([.,]\d{1,2})?$/.test(value)) return null
  const [whole, fraction = ""] = value.split(/[.,]/)
  if (project === "skytok" && Number(whole) < 200) return null
  return whole + "." + fraction.padEnd(2, "0")
}

export function accountRequest(env, id, action, data) {
  return env.SUPPORTERS.getByName(id).fetch("https://account/" + action, {
    method:"POST", body:JSON.stringify({id, data})
  })
}

export async function supporterRequest(request, env) {
  const {pathname} = new URL(request.url)
  if (!env.SUPPORTERS || !env.TELEGRAM_BOT_TOKEN || !/^[A-Za-z0-9_]{5,32}$/.test(env.TELEGRAM_BOT_NAME || "") ||
      !/^[A-Za-z0-9_-]{32,256}$/.test(env.TELEGRAM_WEBHOOK_SECRET || "") ||
      !env.YOOKASSA_SHOP_ID || !env.YOOKASSA_SECRET_KEY || !["true","false"].includes(env.YOOKASSA_TEST)) {
    return error("Приём платежей пока не настроен.", 503)
  }
  if (pathname === "/supporter" && request.method === "GET") return checkout(env)
  if (request.method !== "POST") return json({}, 405)
  const telegram = pathname === "/v1/supporter/telegram"
  if (!telegram && pathname !== "/v1/supporter/pay") return json({}, 404)
  if (telegram) {
    const header = request.headers.get("X-Telegram-Bot-Api-Secret-Token") || ""
    if (!/^[A-Za-z0-9_-]+$/.test(header) || header.length !== env.TELEGRAM_WEBHOOK_SECRET.length ||
        !crypto.subtle.timingSafeEqual(encoder.encode(header), encoder.encode(env.TELEGRAM_WEBHOOK_SECRET))) return json({}, 403)
  }
  if (Number(request.headers.get("Content-Length") || Infinity) > (telegram ? 65536 : 512)) return json({}, 413)
  const body = await request.json().catch(() => null)
  if (telegram) {
    const m = body?.message, id = m?.from?.id
    if (m?.chat?.type !== "private" || !Number.isSafeInteger(id) || id <= 0 ||
        id !== m.chat.id || m.from.is_bot || typeof m.text !== "string") return json({})
    const command = m.text.trim().split(/[\s@]/)[0].toLowerCase()
    return accountRequest(env, String(id), "bot", {command, status:m.text === "/start status"})
  }
  const code = typeof body?.code === "string" ? body.code.trim() : ""
  const match = /^([1-9]\d{0,15})-([a-f0-9]{24})$/.exec(code)
  if (!match) return error("Вставьте код целиком из сообщения бота.")
  // Existing NortGram pages may still submit orders without a project.
  const project = body.project === undefined ? "nortgram" : body.project
  if ((project !== "nortgram" && project !== "skytok") || (project === "nortgram" && body.username !== undefined)) return error("Выберите проект.")
  const sky = project === "skytok"
  const amount = rubles(body.amount, project)
  if (!amount) return error("Укажите сумму от " + (sky ? 200 : 100) + " ₽ с точностью до копейки.")
  const username = sky ? tikTokName(body.username) : undefined
  if (sky && !username) return error("Введите имя пользователя TikTok, например @username.")
  if (sky && !skyTokEnabled(env)) return error("Выдача SkyTok пока не подключена. Платёж не создан.", 503)
  return accountRequest(env, match[1], "pay", {code, amount, project, username})
}

async function yookassa(env, order, create) {
  const headers = {Authorization:"Basic " + btoa(env.YOOKASSA_SHOP_ID + ":" + env.YOOKASSA_SECRET_KEY)}
  // This Worker's compatibility date rejects redirect:"error" before sending the request.
  // Stop at the first response and reject 3xx via response.ok, keeping credentials on this host.
  const options = {headers, redirect:"manual", signal:AbortSignal.timeout(8000)}
  if (create) {
    headers["Idempotence-Key"] = order.key
    headers["Content-Type"] = "application/json"
    options.method = "POST"
    options.body = JSON.stringify({
      amount:{value:order.amount, currency:"RUB"}, capture:true,
      confirmation:{type:"redirect", return_url:order.returnUrl},
      description:"Бейдж «Саппортер» " + (order.project === "skytok" ? "SkyTok" : "NortGram"),
      metadata:{nortgram_order:order.key, ...(order.project && {project:order.project})}
    })
  }
  const response = await fetch("https://api.yookassa.ru/v3/payments" + (create ? "" : "/" + encodeURIComponent(order.payment)), options)
  if (!response.ok) throw new Error("YooKassa HTTP " + response.status)
  const payment = await response.json()
  if (!payment.id || (!create && payment.id !== order.payment) || payment.metadata?.nortgram_order !== order.key ||
      (order.project && payment.metadata?.project !== order.project) ||
      payment.recipient?.account_id !== order.shop || payment.amount?.currency !== "RUB" ||
      payment.amount.value !== order.amount || rubles(order.amount, order.project) !== order.amount ||
      payment.test !== order.test || order.test !== (env.YOOKASSA_TEST === "true")) {
    throw new Error("Unexpected payment details")
  }
  return payment
}

// One object per Telegram ID. Serialize the entire operation, including network awaits,
// so concurrent status checks, payment retries and admin changes share one record.
export class SupporterAccount {
  constructor(ctx, env) {
    this.storage = ctx.storage
    this.env = env
    this.queue = Promise.resolve()
  }

  run(task) {
    const result = this.queue.then(task)
    this.queue = result.catch(() => {})
    return result
  }

  async badge(id) {
    return await this.storage.get("badge") ?? decode(await this.env.BADGES.get("badge:" + id))
  }

  async fetch(request) {
    const {id, data} = await request.json()
    const path = new URL(request.url).pathname
    return this.run(async () => {
      if (path === "/admin") return json(await saveBadge(this.env, id, await this.badge(id), data, this.storage))
      if (path === "/bot") return this.bot(id, data)
      if (path === "/pay") {
        try { return await this.pay(id, data) }
        catch { return error("Не удалось открыть ЮKassa. Повторите попытку с тем же кодом и суммой.", 502) }
      }
      return json({}, 404)
    })
  }

  async bot(id, {command, status}) {
    const send = (text, keyboard) => json({method:"sendMessage", chat_id:id, text, parse_mode:"HTML", reply_markup:keyboard})
    if (command === "/support" || command === "/paysupport") {
      return send("По вопросам бейджа напишите разработчику NortGram @s3cretikov. Укажите ваш ID " + id + " и время платежа. Не отправляйте коды или данные карты.")
    }
    if (command === "/status" || status) {
      try { await this.check(false) }
      catch {
        if ((await this.storage.get("order"))?.state === "granting") return send(granting)
        return send("Пока не удалось проверить платёж. Повторю автоматически.")
      }
    }
    const nortActive = visible(await this.badge(id)).grants.supporter === 0
    const order = await this.storage.get("order")
    if (command === "/status" || status) {
      if (order?.state === "granted" && order.project === "skytok") return send(skyGranted(order.target.name))
      if (order?.state === "pending") return send(waiting)
      if (order?.state === "test") return send("Тестовый платёж прошёл. В тестовом режиме бейдж не выдаётся.")
      if (order?.state === "review") return send("Платёж требует ручной проверки. Связаться с разработчиком — /paysupport.")
      if (order?.state === "canceled") return send("ЮKassa отменила платёж. Для нового кода отправьте /start.")
      if (nortActive) return send(active)
      return send("Бессрочного бейджа «Саппортер» пока нет. Получить код привязки — /start.")
    }
    if (!["/start","/code"].includes(command)) return send("/start — получить код привязки NortGram\n/status — проверить бейдж")
    let link = await this.storage.get("link")
    if (!link || link.expires <= Date.now() + minute) {
      link = {code:id + "-" + crypto.randomUUID().replaceAll("-","").slice(0,24), expires:Date.now() + 15 * minute}
      await this.storage.put("link", link)
    }
    const minutes = Math.ceil((link.expires - Date.now()) / minute)
    if (order?.state === "granting") return send(granting)
    const openSky = order?.state === "pending" ? order.project === "skytok" : nortActive
    const project = openSky ? "?project=skytok" : ""
    const siteKeyboard = {inline_keyboard:[[{text:"Открыть сайт", url:siteURL + project + "#code=" + link.code}]]}
    const intro = nortActive ? active + "\n\n" : skyTokEnabled(this.env) ? "NortGram от 100 ₽ · SkyTok от 200 ₽\n\n" : ""
    return send(intro + "Нажмите «Открыть сайт». Код для вашего Telegram ID " + id + " подставится автоматически.\n\nЕсли поле пустое, вставьте код вручную\n<code>" + link.code +
      "</code>\n\nСсылка и код действуют ещё " + minutes + " мин. Никому их не пересылайте.\n\n/status — проверить бейдж." +
      (order?.state === "pending" ? "\nУ вас уже есть платёж на " + order.amount + " ₽. " + waiting : ""), siteKeyboard)
  }

  async pay(id, {code, amount, project, username}) {
    const link = await this.storage.get("link")
    if (!link || link.code !== code || link.expires <= Date.now()) return error("Код неверный или устарел. Получите новый в боте.", 403)
    if (project === "nortgram" && visible(await this.badge(id)).grants.supporter === 0) return error("У вас уже есть бессрочный бейдж.", 409)
    let order = await this.storage.get("order")
    if (order?.state === "granting") return error(granting, 409)
    if (order?.state === "pending" || (order?.state === "creating" && Date.now() - order.created < 15 * minute)) {
      if (order.amount !== amount || (order.project ?? "nortgram") !== project || order.target?.name !== username) {
        const recipient = order.target ? "SkyTok для @" + order.target.name : "NortGram"
        return error("Уже есть платёж " + recipient + " на " + order.amount + " ₽. Проверьте его через /status в боте.", 409)
      }
      if (order.state === "pending") return json({url:order.url})
    } else {
      let target
      if (project === "skytok") {
        try {
          const result = await prepareSkyTok(this.env, username)
          if (result.error === "already_granted") return error("У @" + username + " уже есть бейдж «Саппортер» в SkyTok.", 422)
          if (!result.target) return error("Аккаунт TikTok не найден. Проверьте ник.", 422)
          target = result.target
        }
        catch { return error("Не удалось проверить профиль в SkyTok. Платёж не создан.", 503) }
      }
      order = {id, key:crypto.randomUUID(), created:Date.now(), amount, project, target, state:"creating",
        shop:this.env.YOOKASSA_SHOP_ID, test:this.env.YOOKASSA_TEST === "true",
        returnUrl:"https://t.me/" + this.env.TELEGRAM_BOT_NAME + "?start=status"}
      await this.storage.put("order", order)
    }
    const payment = await yookassa(this.env, order, true)
    const url = new URL(payment.confirmation?.confirmation_url)
    if (payment.status !== "pending" || url.protocol !== "https:" || !/(^|\.)(yoomoney|yookassa)\.ru$/.test(url.hostname)) throw new Error("Invalid redirect")
    // Arm before returning the URL. No open browser or incoming payment webhook is required.
    await this.storage.setAlarm(Date.now() + 15_000)
    await this.storage.put("order", {...order, state:"pending", payment:payment.id, url:url.href})
    return json({url:url.href})
  }

  async check(notify = true) {
    const order = await this.storage.get("order")
    if (!["pending","granting"].includes(order?.state)) return
    const payment = await yookassa(this.env, order, false)
    if (payment.status === "canceled") {
      order.state = "canceled"
    } else if (payment.status === "succeeded" && payment.paid === true && (!payment.refunded_amount ||
               (payment.refunded_amount.currency === "RUB" && payment.refunded_amount.value === "0.00"))) {
      if (!order.test && order.project === "skytok") {
        if (order.state !== "granting") {
          order.state = "granting"
          delete order.url
          await this.storage.put("order", order)
        }
        await grantSkyTok(this.env, order.target)
      } else if (!order.test) {
        const previous = await this.badge(order.id)
        if (visible(previous).grants.supporter !== 0) {
          await saveBadge(this.env, order.id, previous, {role:"supporter", operation:"add", until:0}, this.storage)
        }
      }
      order.state = order.test ? "test" : "granted"
    } else if (payment.status === "succeeded") {
      order.state = "review"
    } else return
    delete order.url
    const notice = notify ? {id:order.id, state:order.state, skyName:order.target?.name, attempts:0} : null
    await this.storage.put({order, link:null, notice})
  }

  alarm() {
    return this.run(async () => {
      // Keep a retry scheduled even if the shop, Telegram or KV is temporarily down.
      await this.storage.setAlarm(Date.now() + 5 * minute)
      await this.check()
      const order = await this.storage.get("order")
      if (order?.state === "pending") {
        const age = Date.now() - order.created
        const delay = age < 5 * minute ? 15_000 : age < 60 * minute ? minute : 15 * minute
        await this.storage.setAlarm(Date.now() + delay)
        return
      }
      const notice = await this.storage.get("notice")
      if (notice && notice.attempts < 6) {
        await this.storage.put("notice", {...notice, attempts:notice.attempts + 1})
        const text = {
          granted:notice.skyName ? skyGranted(notice.skyName) : "Спасибо за поддержку NortGram!\n\n" + active,
          test:"Тестовый платёж прошёл. Бейдж не выдавался.",
          canceled:"ЮKassa отменила платёж. Получить новый код — /start.",
          review:"Платёж требует ручной проверки. Обратитесь в поддержку NortGram."
        }[notice.state]
        const response = await fetch("https://api.telegram.org/bot" + this.env.TELEGRAM_BOT_TOKEN + "/sendMessage", {
          method:"POST", redirect:"manual", signal:AbortSignal.timeout(8000), headers:{"Content-Type":"application/json"},
          body:JSON.stringify({chat_id:notice.id, text})
        })
        if (response.status !== 403 && (!response.ok || !(await response.json()).ok)) throw new Error("Telegram delivery failed")
      }
      await this.storage.delete("notice")
      await this.storage.deleteAlarm()
    })
  }
}
