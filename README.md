# Date and Time

Сайт организации праздников: React + TypeScript, ASP.NET Core 8, EF Core и MySQL. Каталог услуг, портфолио, заявки, личный кабинет Client и административный интерфейс Admin.

## Запуск на компьютере

Установите Docker Desktop с Linux containers и дважды щёлкните **Start-Local.cmd**. Первый запуск скачивает и собирает образы; Node.js, .NET SDK, MySQL и удалённый сервер отдельно не нужны. Запуск создаёт независимую локальную БД, применяет миграции и seed.

| Сервис | Адрес |
|---|---|
| Сайт | http://localhost:8080 |
| Кабинет | http://localhost:8080/account |
| Администратор | http://localhost:8080/admin |
| API / Swagger | http://localhost:5080/swagger |
| Health-check с проверкой БД | http://localhost:5080/health |
| Prometheus | http://localhost:9090 |
| Grafana | http://localhost:33000 |

Уникальные пароли создаются автоматически в output/local/.env, исключённом из Git и Docker build context. Не показывайте файл преподавателю. ADMIN_EMAIL и ADMIN_PASSWORD — первый администратор; Grafana: логин admin, пароль GRAFANA_PASSWORD. Смена значения в env не сбрасывает пароль существующей учётной записи.

**Stop-Local.cmd** останавливает стенд и сохраняет данные. После первой успешной сборки **Start-Local-Offline.cmd** запускает имеющиеся образы без скачивания и сборки. Все сервисы опубликованы только на loopback. Подробности и диагностика: [локальный запуск](docs/local-run.md).

## Безопасность и демонстрация

- [Сверка с требованиями спринта 2 и кратким планом](docs/security-review.md).
- [Готовый сценарий показа преподавателю](docs/security-demo.md).
- [Публикация aimedfarm.ru и проверка HTTPS](docs/domain-deployment.md).

Регистрация всегда создаёт Client. Административные API требуют Admin JWT. Свои заявки фильтруются по UserId проверенной сессии. Пароли хэшируются PBKDF2 с солью; вход и регистрация ограничены по IP. Production API требует HTTPS; локальная разработка использует HTTP на loopback. Разрешение публичного HTTP-входа из прежней конфигурации удалено.

Для демонстрации выполните из корня проекта в PowerShell:

~~~powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/Verify-Security.ps1
~~~

Перед запуском выдержите минуту без входов и регистрации. Скрипт создаёт тестовые аккаунты/заявку и проверяет заголовки, 401/403/429, запрет повышения роли, уникальность email, поддельный JWT и изоляцию заявок. Отчёт без секретов: output/security/local-verification.json.

## Проверки и разработка

Вне Docker нужны Node.js 22.12+ или 24, .NET 8 SDK и локальный MySQL. npm run dev по умолчанию использует демонстрационные услуги; это не полный стенд с БД. Для настоящего API задайте VITE_USE_MOCKS=false и VITE_API_URL=http://localhost:5080. Параметры backend передавайте через ConnectionStrings__MySql, Jwt__Key (минимум 32 UTF-8 байта), Admin__Password (12–128 символов) и ASPNETCORE_ENVIRONMENT=Development. Встроенных JWT-ключа и пароля Admin больше нет.

~~~sh
npm ci
npm run lint
npm run build
dotnet test DateAndTime.sln -c Release
npx playwright install chromium
npm run test:e2e -- --workers=1
~~~

E2E требует работающего стенда. Для monitoring verifier через Start-Local задайте MONITORING_ENV_FILE=output/local/.env и GRAFANA_URL=http://localhost:33000; затем npm run test:monitoring. В стандартном CI Compose используются .env и порт 3000.

Нагрузочный сценарий: tests/load/public-api.js; k6 использует BASE_URL для API. Пороги: p95 < 1000 мс, ошибки < 1%. Сценарий создаёт заявки и предназначен для отдельной тестовой базы.

## CI/CD

Quality workflow включает xUnit, Playwright, k6, метрики, CodeQL, npm/NuGet audit, Gitleaks, Trivy и OWASP ZAP baseline. Deployment вызывает quality и ожидает успешного завершения всех его заданий. Отчёты сохраняются в GitHub Actions. Предупреждения ZAP и findings CodeQL оцениваются отдельно; успешный запуск инструмента не доказывает отсутствия уязвимостей.

VPS: [deploy/README.md](deploy/README.md). Публичная доступность домена требует DNS и действующего сертификата. Локальный запуск не означает, что домен уже опубликован.

По явному исключению спринта 2 база остаётся MySQL; применяются MySQL exporter и роли Client/Admin. Отдельная роль Manager и управление пользователями из общего плана не входят в реализованный объём. Словарь данных: [data-dictionary.md](docs/data-dictionary.md), API: [api-contracts.md](docs/api-contracts.md), критерии: [requirements-and-acceptance.md](docs/requirements-and-acceptance.md).
