import {skyTokEnabled} from "./skytok.mjs"

const escapeText = text => text.replaceAll("&", "&amp;").replaceAll("<", "&lt;").replaceAll(">", "&gt;")

// Keep public seller details out of the checkout HTML, client scripts and repository.
export function supporterTerms(request, env) {
  const headers = {
    "Content-Type":"text/html; charset=utf-8",
    "Cache-Control":"no-store", "Referrer-Policy":"no-referrer",
    "X-Robots-Tag":"noindex, nofollow, noarchive, nosnippet",
    "X-Content-Type-Options":"nosniff"
  }
  if (!["GET","HEAD"].includes(request.method)) {
    return new Response(null, {status:405, headers:{...headers, Allow:"GET, HEAD"}})
  }
  const name = env.SUPPORTER_SELLER_NAME?.trim()
  const inn = env.SUPPORTER_SELLER_INN?.trim()
  const email = env.SUPPORTER_SELLER_EMAIL?.trim()
  if (!name || !/^\d{12}$/.test(inn || "") || !/^[a-z0-9._+-]+@[a-z0-9.-]+\.[a-z]{2,}$/i.test(email || "")) {
    return new Response("Реквизиты временно недоступны.", {status:503, headers})
  }
  const nonce = crypto.randomUUID()
  headers["Content-Security-Policy"] = `default-src 'none'; style-src 'nonce-${nonce}'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'`
  if (request.method === "HEAD") return new Response(null, {headers})
  const sky = skyTokEnabled(env)
  const html = `<!doctype html>
<html lang="ru"><head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex, nofollow, noarchive, nosnippet">
<title>Условия и реквизиты · Саппортер</title>
<meta name="description" content="Публичная оферта на выдачу бейджа «Саппортер», порядок получения, возвраты и контакты исполнителя.">
<style nonce="${nonce}">
*{box-sizing:border-box}
body{margin:0;background:#f2f5f9;color:#142336;font:16px/1.58 system-ui,sans-serif}
main{width:min(100%,720px);margin:32px auto;padding:32px 48px 42px;background:#fff;border-radius:26px;box-shadow:0 12px 50px #1934560d}
nav{display:flex;align-items:center;justify-content:space-between;gap:12px;margin-bottom:20px;font-size:15px}
nav a{display:inline-flex;align-items:center;min-height:44px}
a{color:#0068b4;text-underline-offset:3px;overflow-wrap:anywhere}
a:hover{color:#005390;text-decoration-thickness:2px}
:focus-visible{outline:3px solid #087bd3;outline-offset:3px}
h1,h2{line-height:1.2;letter-spacing:-.025em}
h1{font-size:clamp(28px,5vw,36px);margin:0 0 8px}
h2{font-size:21px;margin:28px 0 10px}
p{margin:10px 0}
p,dd{overflow-wrap:anywhere}
.sub,dt{color:#516277}
.sub{margin:0 0 20px;font-size:15px}
section{margin-top:30px;border-top:1px solid #dfe6ee;scroll-margin-top:24px}
dl{display:grid;grid-template-columns:max-content 1fr;gap:8px 26px;margin:18px 0 0}
dd{margin:0;min-width:0}
@media(max-width:720px){body{background:white}main{margin:0 auto;border-radius:0;padding:16px 22px 36px;box-shadow:none}}
@media(max-width:520px){dl{grid-template-columns:1fr;gap:0}dt{font-size:14px}dd+dt{margin-top:12px}nav{font-size:14px}}
@media print{body,main{background:white;margin:0;padding:0;box-shadow:none}nav{display:none}section{break-inside:avoid}}
</style></head>
<body><main>
<nav aria-label="Навигация"><a href="/supporter">← К выбору бейджа</a><a href="#details">Реквизиты</a></nav>
<h1>Условия и реквизиты</h1>
<p class="sub">Публичная оферта на выдачу бейджа «Саппортер»</p>
<p>Исполнитель, указанный в разделе «Реквизиты», предлагает добавить цифровой бейдж в профиль выбранного аккаунта. Оплачивая заказ, вы принимаете условия этой оферты.</p>
<h2>Стоимость</h2>
<p><strong>NortGram — от 100 ₽.</strong> Бессрочный бейдж появится в профиле аккаунта Telegram, с которого вы получили код привязки. Бейдж виден в клиенте NortGram с поддержкой этой функции.</p>
<p><strong>SkyTok — от 200 ₽.</strong> ${sky ? "Бейдж получит аккаунт TikTok, который вы укажете при заказе. Перед оплатой проверьте ник получателя." : "Выдача пока недоступна. Заказы на этот бейдж не принимаются."}</p>
<p>Вы сами выбираете итоговую сумму от указанного минимума. Она видна на кнопке оплаты. Один платёж даёт один бейдж в выбранном проекте. Сумма сверх минимума не меняет свойства бейджа. Подписки и автоматических списаний нет.</p>
<h2>Как получить бейдж</h2>
<p>Откройте сайт по кнопке из Telegram-бота. Проверьте получателя, выберите сумму и подтвердите разовый платёж на странице ЮKassa.</p>
<p>После подтверждения оплаты сервер автоматически назначит бейдж, а бот сообщит результат. Для проверки отправьте боту команду <strong>/status</strong>. В NortGram включите «Бейджи NortGram» в разделе «Поддержка» и через несколько минут заново откройте профиль.</p>
<h2>Если возникла проблема</h2>
<p>Если деньги списались, а бейдж не появился, не платите повторно. Напишите на <a href="#details">почту исполнителя</a>. Укажите проект, дату, сумму и номер платежа из чека, если он есть. Не отправляйте код привязки и данные карты.</p>
<h2>Отказ и возврат</h2>
<p>Чтобы отказаться от услуги или запросить возврат, отправьте заявление на <a href="#details">почту исполнителя</a>. При отказе от услуги учитываются фактические расходы исполнителя на выполнение заказа в случаях, предусмотренных законом. Если вы оплатили заказ дважды или услугу невозможно оказать, сообщите об этом для проверки и возврата соответствующей суммы.</p>
<p>Возврат проводится через ЮKassa на средство, с которого вы оплатили заказ. Эти условия сохраняют ваши права по законодательству РФ.</p>
<section id="details" aria-labelledby="seller">
<h2 id="seller">Реквизиты и контакты</h2>
<dl><dt>Исполнитель</dt><dd>${escapeText(name)}</dd>
<dt>Статус</dt><dd>Самозанятый</dd>
<dt>ИНН</dt><dd>${inn}</dd>
<dt>Электронная почта</dt><dd><a href="mailto:${email}">${email}</a></dd></dl>
</section>
</main></body></html>`
  return new Response(html, {headers})
}
