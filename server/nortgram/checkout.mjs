import {skyTokEnabled} from "./skytok.mjs"
export function checkout(env) {
  const nonce = crypto.randomUUID()
  const bot = env.TELEGRAM_BOT_NAME
  const presets = [100, 250, 500, 1000]
  const skyAvailable = skyTokEnabled(env)
  const html = `<!doctype html>
<html lang="ru"><head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Саппортер · NortGram и SkyTok</title>
<meta name="description" content="Бейдж «Саппортер» для NortGram от 100 ₽ и SkyTok от 200 ₽.">
<style nonce="${nonce}">
*{box-sizing:border-box}
body{margin:0;min-height:100svh;display:grid;place-items:center;background:#f2f5f9;color:#142336;font:16px/1.45 system-ui,sans-serif}
main{width:min(100%,510px);padding:36px 40px;margin:32px auto;background:white;border-radius:26px;box-shadow:0 12px 50px #1934560d}
[hidden]{display:none!important}
.projects{display:grid;grid-template-columns:1fr 1fr;gap:8px;margin:20px 0 0}
.projects button{display:grid;place-content:center;min-height:64px}
.projects span{font-size:14px;font-weight:450}
#target{margin-bottom:20px}
#recipient{overflow-wrap:anywhere;font-weight:600}
#pay:disabled{background:#516277;cursor:default}
header{display:flex;align-items:center;gap:14px}
svg{width:58px;flex:none}
b{font-size:15px;color:#516277}
h1{font-size:32px;line-height:1.15;letter-spacing:-.04em;margin:0}
p,small{color:#516277}
p{margin:18px 0 24px}
small{display:block;font-size:14px;margin-top:8px}
label,legend{font-size:15px;font-weight:650;padding:0}
fieldset{border:0;padding:0;margin:0 0 22px;min-width:0}
.choices{display:grid;grid-template-columns:repeat(4,1fr);gap:8px;margin:9px 0 12px}
button,input{font:inherit;border:1px solid #c9d4e0;background:white;min-height:48px;border-radius:12px;color:inherit;width:100%}
button{cursor:pointer;transition:background .15s,transform .15s;font-weight:600;padding:0 4px;white-space:nowrap}
button[aria-pressed=true]{color:#005ca9;background:#eaf5ff;border:2px solid #087bd3}
input{padding:10px 14px;margin-top:7px}
a{color:#0068b4;text-underline-offset:3px}
a:hover{text-decoration-thickness:2px}
#pay{background:#076cc5;color:white;border:0;margin-top:22px;min-height:54px;font-size:17px}
@media(hover:hover){button:hover{background:#eef4fa;transform:translateY(-1px)}#pay:hover{background:#075ca5}}
button:active{transform:scale(.98)}button:disabled{opacity:.65;cursor:wait}
:focus-visible{outline:3px solid #087bd3;outline-offset:3px}
#error,.test{color:#b0203a;font-size:15px;margin-top:12px}
#error:empty{margin:0}
footer{font-size:14px;color:#516277;text-align:center;margin-top:12px}
footer a{display:inline-flex;align-items:center;min-height:44px;color:inherit;text-decoration-color:#9aa8b7}
footer a:hover{color:#005ca9;text-decoration-color:currentColor}
@media(max-width:540px){body{background:white;display:block}main{margin:0 auto;padding:32px 20px;box-shadow:none}.choices{gap:5px}button{font-size:15px}}
@media(max-width:365px){.choices{grid-template-columns:1fr 1fr}h1{font-size:28px}}
@media(prefers-reduced-motion:reduce){button{transition:none;transform:none!important}}
</style></head>
<body><main>
<header>
<svg viewBox="0 0 64 64" aria-hidden="true">
<defs><linearGradient id="heart" x1="0.25" y1="0" x2="0.65" y2="1">
<stop stop-color="#FF8196"/><stop offset=".5" stop-color="#FF3E75"/><stop offset="1" stop-color="#D61A59"/></linearGradient></defs>
<path fill="url(#heart)" d="M32 58C27 55 3 39 3 22A16 16 0 0 1 32 12A16 16 0 0 1 61 22C61 39 37 55 32 58Z"/>
<path fill="#fff" d="M42 12Q43 22 53 23Q43 24 42 34Q41 24 31 23Q41 22 42 12Z"/>
<path fill="none" stroke="#FFBECC" stroke-width="4" stroke-linecap="round" d="M11 22Q12 14 19 14"/></svg>
<div><b id="brand">NortGram</b><h1>Саппортер</h1></div>
</header>
<div class="projects" role="group" aria-label="Выберите проект">
<button type="button" value="nortgram" aria-pressed="true">NortGram<span>от 100 ₽</span></button>
<button type="button" value="skytok" aria-pressed="false">SkyTok<span>от 200 ₽</span></button>
</div>
<p id="intro" aria-live="polite">После оплаты бот добавит бессрочный бейдж в ваш профиль NortGram.</p>
${env.YOOKASSA_TEST === "true" ? '<p class="test">Тестовый магазин. Бейдж не выдаётся.</p>' : ''}
<form method="post">
<div id="target" hidden>
<label for="username">Имя пользователя TikTok</label>
<input id="username" maxlength="25" placeholder="@username" autocomplete="off" autocapitalize="off" spellcheck="false" disabled>
<small>Проверьте ник перед оплатой. Бейдж получит указанный аккаунт TikTok.</small>
</div>
<fieldset><legend>Сумма поддержки</legend>
<div class="choices">${presets.map(n => `<button type="button" value="${n}" aria-pressed="${n === 100}">${n.toLocaleString("ru-RU")} ₽</button>`).join("")}</div>
<label for="amount">Своя сумма, ₽</label>
<input id="amount" inputmode="decimal" value="100" required maxlength="12" autocomplete="off">
</fieldset>
<label for="code">Код привязки Telegram</label>
<input id="code" required maxlength="41" placeholder="Вставьте код из бота" spellcheck="false" autocapitalize="off" autocomplete="off">
<small id="hint">Запустите <a href="https://t.me/${bot}?start=code" target="_blank" rel="noopener noreferrer">@${bot}</a> и нажмите «Открыть сайт» в боте. Код заполнится автоматически. Его также можно вставить вручную.</small>
<small id="recipient" aria-live="polite"></small>
<div role="alert" id="error"></div>
<button id="pay" type="submit">Оплатить 100 ₽</button>
<footer>Разовый платёж через ЮKassa<br><a href="/supporter/terms" target="_blank" rel="noopener noreferrer">Условия и реквизиты</a></footer>
</form>
</main><script nonce="${nonce}">
const form = document.querySelector("form")
const amount = document.getElementById("amount"), code = document.getElementById("code")
const pay = document.getElementById("pay"), error = document.getElementById("error")
const choices = document.querySelectorAll(".choices button")
const projects = document.querySelectorAll(".projects button")
const username = document.getElementById("username")
const available = ${skyAvailable}
let sky = false, busy = false
function selectProject(project) {
  if (busy) return
  const wasMinimum = amount.value === choices[0].value
  sky = project === "skytok"
  projects.forEach(b => b.setAttribute("aria-pressed", String(b.value === project)))
  document.getElementById("brand").textContent = sky ? "SkyTok" : "NortGram"
  document.getElementById("intro").textContent = sky ? "Бейдж «Саппортер» появится в SkyTok у выбранного пользователя TikTok." : "После оплаты бот добавит бессрочный бейдж в ваш профиль NortGram."
  document.getElementById("target").hidden = !sky
  username.disabled = !sky
  username.required = sky
  if (sky && !available) document.getElementById("intro").textContent = "Выдача бейджа SkyTok пока не подключена. Оплата временно недоступна."
  choices[0].value = sky ? "200" : "100"
  choices[0].textContent = choices[0].value + " ₽"
  if (wasMinimum || (sky && Number(amount.value.replace(",", ".")) < 200)) amount.value = choices[0].value
  update()
}
projects.forEach(b => b.onclick = () => selectProject(b.value))
const codePattern = /^([1-9]\\d{0,15})-[a-f0-9]{24}$/
function fillFromLink() {
  if (!location.hash.startsWith("#code=")) return
  const value = location.hash.slice(6)
  history.replaceState(null, "", location.pathname + location.search)
  code.value = codePattern.test(value) ? value : ""
  update()
}
function update() {
  error.textContent = ""
  const value = amount.value.trim().replace(",", ".")
  const minimum = sky ? 200 : 100
  const valid = Number(value) >= minimum && /^[1-9]\\d{2,8}(\\.\\d{1,2})?$/.test(value)
  amount.setCustomValidity(valid ? "" : "Введите сумму от " + minimum + " ₽ с точностью до копейки.")
  choices.forEach(b => b.setAttribute("aria-pressed", String(valid && Number(value) === Number(b.value))))
  const handle = username.value.trim().replace(/^@/,"").toLowerCase()
  const validName = /^[a-z0-9._]{2,24}$/.test(handle) && !handle.endsWith(".")
  username.setCustomValidity(!sky || validName ? "" : "Введите ник TikTok без ссылки, например @username.")
  pay.disabled = busy || (sky && !available)
  pay.textContent = sky && !available ? "SkyTok пока недоступен" : valid ? "Оплатить " + Number(value).toLocaleString("ru-RU") + " ₽" : "Перейти к оплате"
  const id = codePattern.exec(code.value.trim())
  document.getElementById("hint").style.display = id ? "none" : ""
  document.getElementById("recipient").textContent = sky ? (validName ? "Получатель в SkyTok — @" + handle : "") : id ? "Бейдж получит аккаунт с ID " + id[1] : ""
}
choices.forEach(b => b.onclick = () => { amount.value = b.value; update() })
form.oninput = update
selectProject(new URLSearchParams(location.search).get("project") === "skytok" ? "skytok" : "nortgram")
fillFromLink()
window.onhashchange = fillFromLink
function resetForm() {
  busy = false
  form.querySelectorAll("input, .choices button").forEach(field => field.disabled = false)
  username.disabled = !sky
  update()
}
window.onpageshow = resetForm
form.onsubmit = async event => {
  event.preventDefault()
  if (pay.disabled) return
  busy = true
  form.querySelectorAll("input, .choices button").forEach(field => field.disabled = true)
  pay.disabled = true
  pay.textContent = sky ? "Проверяем профиль TikTok…" : "Открываем ЮKassa…"
  try {
    const response = await fetch("/v1/supporter/pay", {
      method:"POST", headers:{"Content-Type":"application/json"},
      body:JSON.stringify({amount:amount.value.trim(),code:code.value.trim(),project:sky ? "skytok" : "nortgram",username:sky ? username.value.trim() : undefined})
    })
    const body = await response.json()
    if (response.ok && body.url) return location.assign(body.url)
    resetForm()
    error.textContent = body.error || "Проверьте сумму и код привязки."
  } catch {
    resetForm()
    error.textContent = "Не удалось связаться с сервером. Повторите попытку."
  }
}
</script></body></html>`
  return new Response(html, {headers:{
    "Content-Type":"text/html; charset=utf-8", "Cache-Control":"no-store", "Referrer-Policy":"no-referrer",
    "X-Content-Type-Options":"nosniff",
    "Content-Security-Policy":`default-src 'none'; script-src 'nonce-${nonce}'; style-src 'nonce-${nonce}'; connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'`
  }})
}
