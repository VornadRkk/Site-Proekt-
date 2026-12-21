# Локальная демонстрация Date and Time на Windows

## Запуск

На компьютере Романа стенд проверен 20.12.2026. Сайт http://127.0.0.1:8080/account, Grafana http://127.0.0.1:33000/d/dateandtime, Prometheus http://127.0.0.1:9090. Все слушатели привязаны к loopback. `Start-Defense-Local.cmd` запускает уже подготовленные компоненты, `Stop-Defense-Local.cmd` останавливает их и сохраняет данные. Запускать второй экземпляр не требуется.

На другом Windows ПК можно воспользоваться `Start-Local.cmd` с Docker Desktop. Для запуска без Docker требуется Node.js 24, .NET 8 SDK/runtime, MySQL 8.4.13 (ZIP), exporter 0.16.0, Prometheus и Grafana. Подготовить `output/defense-local/packages/mysql-8.4.13.1-winx64` и `output/defense-local/packages/mysqld_exporter-0.16.0.windows-amd64`. Для Prometheus/Grafana задать `DATEANDTIME_PROMETHEUS` (путь к exe) и `DATEANDTIME_GRAFANA_HOME` (каталог Grafana), либо разместить их в `packages/prometheus-3.11.3.windows-amd64` и `packages/grafana`. Для .NET задать `DATEANDTIME_DOTNET` или разместить SDK в `output/defense-local/dotnet`. Выполнить `npm ci`, `npm run build`, `dotnet build DateAndTime.sln -c Release` (командой используемого SDK), затем запустить cmd-файл. На чистом ПК создаётся новая учебная БД. Для переноса существующих данных используйте копию БД и соответствующий приватный файл учётных данных.

## Роли

Все входят через личный кабинет. Пароли на данном ПК находятся в `output/defense-local/credentials.json`, поля `client`, `manager`, `admin`, `grafana`. Логины: `client@dateandtime.local`, `manager@dateandtime.local`, `demo-admin@dateandtime.local`; Grafana — `admin`. На новом стенде генерируются новые пароли. JSON содержит также системные секреты; файл не предназначен для публикации.

Клиент видит свои заявки. Менеджер видит все заявки и редактирует статус. Администратор также управляет услугами и портфолио, может удалять обращения. Доступ проверяет API. Старый /admin перенаправляет на /account.

## Сохранение и возврат

В `output/defense-backup` находится архив исходной версии (605b619), предыдущая версия отчёта, SQL-дамп учебной базы и результаты мониторинга. Дамп содержит только учебные данные, включая хеши паролей. Для восстановления импортировать дамп в отдельную пустую MySQL с теми же учётными данными приложения; перед заменой рабочего набора сохранить его копию. Скопируйте также приватные credentials.json и каталоги данных после корректной остановки. Исходный код можно восстановить из архива в отдельный каталог. Каталог output исключён из Git.

## Проверка мониторинга

PowerShell из корня проекта:

```powershell
$demo = Get-Content -Raw -Encoding UTF8 output/defense-local/credentials.json | ConvertFrom-Json
$env:GRAFANA_PASSWORD = $demo.grafana
$env:GRAFANA_URL = 'http://127.0.0.1:33000'
$env:PROMETHEUS_URL = 'http://127.0.0.1:9090'
$env:MONITORING_API_URL = 'http://127.0.0.1:5080'
node scripts/verify-monitoring.mjs
Remove-Item Env:GRAFANA_PASSWORD
```

Проверяются health API, обе scrape-цели, источник Grafana и все восемь панелей. Отчёт сохраняется в test-results/monitoring.json.
