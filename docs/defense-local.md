# Локальная демонстрация Date and Time на Windows

## Запуск

На компьютере Романа стенд проверен 21.12.2026. Сайт https://localhost:8443/account, Grafana http://127.0.0.1:33000/d/dateandtime, Prometheus http://127.0.0.1:9090. Все слушатели привязаны к loopback. Caddy обслуживает HTTPS с локальным сертификатом и перенаправляет HTTP на HTTPS; API запускается в Production. Для доверия к сертификату на новом ПК импортируйте только созданный корневой сертификат проекта в хранилище текущего пользователя. `Start-Defense-Local.cmd` запускает уже подготовленные компоненты, `Stop-Defense-Local.cmd` останавливает их и сохраняет данные. Повторный Start обнаруживает уже работающий стенд. Stop проверяет завершение процессов и освобождение всех восьми портов; при ошибке сохраняет записи процессов для диагностики. При одновременном запуске команд действует общая блокировка.

На другом Windows ПК можно воспользоваться `Start-Local.cmd` с Docker Desktop. Для запуска без Docker требуется Node.js 24, .NET 8 SDK/runtime, MySQL 8.4.13 (ZIP), exporter 0.16.0, Prometheus, Grafana и Caddy (packages/caddy/caddy.exe). Подготовить `output/defense-local/packages/mysql-8.4.13.1-winx64` и `output/defense-local/packages/mysqld_exporter-0.16.0.windows-amd64`. Для Prometheus/Grafana задать `DATEANDTIME_PROMETHEUS` (путь к exe) и `DATEANDTIME_GRAFANA_HOME` (каталог Grafana), либо разместить их в `packages/prometheus-3.11.3.windows-amd64` и `packages/grafana`. Для .NET задать `DATEANDTIME_DOTNET` или разместить SDK в `output/defense-local/dotnet`. Выполнить `npm ci`, `npm run build`, `dotnet build DateAndTime.sln -c Release` (командой используемого SDK), затем запустить cmd-файл. На чистом ПК создаётся новая учебная БД. Для переноса существующих данных используйте копию БД и соответствующий приватный файл учётных данных.

## Роли

Все входят через личный кабинет. Пароли на данном ПК находятся в `output/defense-local/credentials.json`, поля `client`, `manager`, `admin`, `grafana`. Логины: `client@dateandtime.local`, `manager@dateandtime.local`, `demo-admin@dateandtime.local`; Grafana — `admin`. На новом стенде генерируются новые пароли. JSON содержит также системные секреты; файл не предназначен для публикации.

Клиент видит свои заявки. Менеджер видит все заявки и редактирует статус. Администратор также управляет услугами и портфолио, может удалять обращения. Доступ проверяет API. Старый /admin перенаправляет на /account.

## Сохранение и возврат

В соседнем каталоге Date-and-Time-archive-2026-12-21/output/defense-backup находится архив исходной версии (605b619), предыдущая версия отчёта, SQL-дамп учебной базы и результаты мониторинга. Дамп содержит только учебные данные, включая хеши паролей. Для восстановления импортировать дамп в отдельную пустую MySQL с теми же учётными данными приложения; перед заменой рабочего набора сохранить его копию. Скопируйте также приватные credentials.json и каталоги данных после корректной остановки. Исходный код можно восстановить из архива в отдельный каталог. Каталог output исключён из Git.

## Проверка мониторинга

PowerShell из корня проекта:

```powershell
$demo = Get-Content -Raw -Encoding UTF8 output/defense-local/credentials.json | ConvertFrom-Json
$env:GRAFANA_PASSWORD = $demo.grafana
$env:GRAFANA_URL = 'http://127.0.0.1:33000'
$env:PROMETHEUS_URL = 'http://127.0.0.1:9090'
$env:NODE_EXTRA_CA_CERTS = (Resolve-Path 'output/defense-local/caddy-data/pki/authorities/local/root.crt').Path
$env:MONITORING_API_URL = 'https://localhost:8443'
node scripts/verify-monitoring.mjs
Remove-Item Env:GRAFANA_PASSWORD
```

Проверяются health API, обе scrape-цели, источник Grafana и все восемь панелей. Отчёт сохраняется в test-results/monitoring.json.

## Временный публичный адрес

После запуска стенда выполните Start-PublicDemo.cmd. Клиент Tunnelmole устанавливает защищённое WebSocket-соединение с публичным узлом, который завершает HTTPS и направляет запросы на закрытый loopback-порт 8766. Caddy проверяет X-Forwarded-Proto и передаёт API только HTTPS-запросы. Служебные порты остаются локальными. Ссылка сохраняется в output/defense-local/public-url.txt и может измениться при перезапуске туннеля. Для временного доступа используется только учебная база.

При первом запуске Start-PublicDemo.cmd автоматически устанавливает клиент Tunnelmole 2.4.4 с исправленной зависимостью TOML 5.0.1 в локальную папку стенда. Публичный доступ требует работающего интернета. Stop-Defense-Local.cmd завершает и туннель. При использовании временного адреса запросы могут иметь общий IP-ключ лимитирования на стороне API; выдерживайте минуту между интенсивными сценариями.
