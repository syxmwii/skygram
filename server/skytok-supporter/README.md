# Подключение SkyTok Supporter

Инструкция для владельца SkyTok. Устанавливайте сервис, только если готовы разрешить оператору NortGram выдавать `supporter` любому указанному TikTok UID. Эта роль может открывать доступ к бета-версиям. Проверка платежа ЮKassa от 200 ₽ выполняется на стороне NortGram. Сам сервис доверяет отдельному ключу и не получает сведения о платеже. Обладатель этого ключа сможет выдавать Supporter и без оплаты. Храните его как секрет.

Основной [сервер SkyTok](https://git.skytok.site/skytok/SkyTok/src/branch/main/server/badges-worker/worker.js) сохраняет проверку прав владельца. Сервис работает на том же сервере и обращается к `http://127.0.0.1:8787/badges.json`. Ключи владельца и администраторов остаются там. Боту доступна только проверка профиля и добавление роли `supporter`. Сервис сохраняет другие роли, принимает строковый UID, повторно читает реестр при конфликте версий и пропускает повторное назначение.

## Установка на сервере SkyTok

Нужны Node.js 22 или новее в `/usr/bin/node`, systemd и доступ к публичным профилям TikTok. Внешних npm-зависимостей нет. Проверьте код, локальный адрес реестра и формат файла `/etc/skytok/env`. В примере значения расположены в отдельных строках вида `ИМЯ=значение` без префикса export. Выполните из распакованного каталога с правами root.

```sh
set -eu
umask 077
install -d -m 0755 /opt/skytok-supporter
install -m 0644 server.mjs check.mjs /opt/skytok-supporter/
install -m 0644 skytok-supporter.service /etc/systemd/system/
grep -q '^OWNER_WRITE_TOKEN=.' /etc/skytok/env
grep -E '^(OWNER_WRITE_TOKEN|WRITE_TOKENS)=' /etc/skytok/env > /etc/skytok-supporter-owner.env
chmod 0600 /etc/skytok-supporter-owner.env
if [ ! -e /etc/skytok-supporter.env ]; then
  key=$(openssl rand -hex 32)
  printf 'SKYTOK_SUPPORTER_KEY=%s\n' "$key" > /etc/skytok-supporter.env
  unset key
fi
chmod 0600 /etc/skytok-supporter.env
systemctl daemon-reload
systemctl enable --now skytok-supporter.service
systemctl restart skytok-supporter.service
systemctl is-active skytok-supporter.service
```

При смене штатных ключей обновите локальный файл `/etc/skytok-supporter-owner.env` той же командой grep и перезапустите сервис. Не отправляйте этот файл оператору NortGram. Только отдельное значение `SKYTOK_SUPPORTER_KEY` из `/etc/skytok-supporter.env` потребуется в Cloudflare. Оно должно отличаться от всех ключей SkyTok.

## Проверка и HTTPS

Проверьте поиск по публичному нику без выдачи. Вместо tiktok можно указать другой существующий ник.

```sh
node --env-file=/etc/skytok-supporter.env /opt/skytok-supporter/check.mjs tiktok
```

В существующий HTTPS-блок `skytok.site` добавьте фрагмент из `Caddyfile.example` перед общим прокси. Сохраните путь и заголовок Authorization. При наличии общих правил handle или route расположите эти два маршрута до обработки остальных запросов. Не включайте запись заголовков авторизации и тела в журналы. Порт 8791 остаётся доступным только на localhost. Проверьте конфигурацию перед перезагрузкой.

```sh
caddy validate --config /etc/caddy/Caddyfile
systemctl reload caddy
node --env-file=/etc/skytok-supporter.env /opt/skytok-supporter/check.mjs tiktok --public
```

Обе команды проверки обращаются только к `POST /nortgram-supporter/resolve`. Успех подтверждает доступ к профилю и чтение реестра. Право записи проверяйте на отдельном тестовом реестре до включения платежей. HTTP 403 указывает на неверный ключ интеграции, 422 на неизвестный ник или уже выданный бейдж, 503 на ошибку настройки ключей, 502 на сбой при обращении к TikTok или реестру.

## Включение и отзыв доступа

После проверок передайте оператору NortGram только отдельный ключ интеграции через защищённое хранилище секретов либо внесите его в секрет Worker `nortgram-badges` самостоятельно, если у вас есть доступ. Не отправляйте ключи в чат. Только после этого Worker сможет создавать заказы SkyTok. Введите ник без @ в поле `name` при прямом вызове API. Браузер принимает оба варианта.

При плановом отключении сначала остановите новые заказы и проверьте незавершённые платежи с оператором NortGram. Для немедленного отзыва доступа выполните `systemctl disable --now skytok-supporter.service` и удалите маршруты из Caddy. При компрометации замените ключ интеграции. Сверьте оплаченные заказы с выданными ролями. Уже назначенные роли сохраняются.
