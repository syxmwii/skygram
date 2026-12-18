# MultiTool DeepSeek для NortGram

Это локальный OpenAI-совместимый upstream для серверного `nortgram-ai`. Telegram-бот и отдельный клиентский экран не используются.

## Что перенесено

Исходная реализация находится в `server.js`, `gwclient.js` и `token.js`. Внутренние адреса шлюза, DPoP-регистрация, failover и повторные запросы сохранены. Прокси слушает только `127.0.0.1:8787`, поэтому наружу он не публикуется.

- `GET /healthz`
- `GET /v1/models`
- `POST /v1/chat/completions`
- `POST /v1/responses`
- `POST /v1/files`

Список моделей и параметры клиента лежат в `providers/multitool.json`.

## Подключение к NortGram AI

В `/etc/nortgram-ai.env` задайте внутренний upstream:

```env
NORTGRAM_AI_ENDPOINT=http://127.0.0.1:8787/v1/chat/completions
NORTGRAM_AI_MODEL=deepseek-v4.1-flash
NORTGRAM_AI_KEY=multitool
```

`nortgram-ai` принимает HTTP только для loopback-адресов. Удалённые HTTP endpoints отклоняются. После установки обоих юнитов перезапустите сервисы:

```bash
systemctl daemon-reload
systemctl enable --now multitool-openai-proxy nortgram-ai
systemctl restart nortgram-ai
```

Проверка без вывода ключей:

```bash
curl -fsS http://127.0.0.1:8787/healthz
curl -fsS https://vmusic.space:8443/health
```

Для `nortgram-ai` серверная квота и ограничения сохраняются. Модель получает только запросы, которые прошли через NortGram API.

## Токены

Не добавляйте токены в репозиторий. Прокси использует штатный `token.js` и переменные окружения, если они заданы. Файл кеша токена должен иметь права `0600`. Автоматический сброс идентичности выключен в systemd-юните (`MTAPI_AUTO_RESET=0`), чтобы переподключение не создавало новые устройства без явного решения администратора.
