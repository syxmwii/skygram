# Skygram

Skygram — форк [AyuGram-iOS](https://github.com/mapix3/AyuGram-iOS). В этой версии изменены название приложения и основная иконка; исходные лицензии и авторство сохранены.

## Сборка

В разделе **Actions → Skygram iOS → Run workflow** выберите конфигурацию устройства. Успешная сборка сохраняет неподписанный `Skygram-standard-unsigned.ipa` в артефактах Actions. Перед установкой IPA необходимо подписать собственным сертификатом и provisioning profile с подходящими правами для приложения и расширений.

Перед запуском добавьте в **Settings → Secrets and variables → Actions → Secrets**:

- `TELEGRAM_API_ID` и `TELEGRAM_API_HASH` — данные вашего Telegram API-приложения;
- `APPLE_TEAM_ID` — идентификатор команды Apple (10 символов);
- `APP_BUNDLE_ID` — уникальный bundle identifier приложения.

Проект закреплён на версиях Xcode и Bazel из `versions.json`. Унаследованный workflow по умолчанию использует метку runner `xcode-27`; если она недоступна, задайте переменную репозитория `AYUGRAM_RUNNER` с меткой macOS runner, на котором установлена нужная версия Xcode. Для сборки требуется много свободного дискового пространства. Workflow устанавливает Metal toolchain при необходимости.

Сборка выполняется вручную из выбранной ветки. Остальные workflows исходного проекта удалены из форка: они предназначены для инфраструктуры и публикаций AyuGram.
