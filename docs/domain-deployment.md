# Публичный HTTPS-адрес учебного стенда

21.12.2026 проверено управление DNS aimedfarm.ru в SpaceWeb. По согласованию для защиты выбран временный HTTPS-адрес, обслуживающий приложение на ноутбуке. DNS aimedfarm.ru сохранён. Локальный Caddy и внешний TLS-туннель описаны в [инструкции стенда](defense-local.md). Запуск: Start-Defense-Local.cmd, затем Start-PublicDemo.cmd. Текущий адрес в output/defense-local/public-url.txt.

## Постоянный домен для Windows-стенда с Docker

1. Запустить `Start-Local.cmd` и проверить доступность сайта и кабинета на localhost:8080.
2. В Cloudflare подключить домен, сохранив существующие DNS-записи, включая почтовые. Подтвердить предложенную делегацию в панели регистратора.
3. Создать публичный Cloudflare Tunnel и маршрут для домена к `http://127.0.0.1:8766`. Настроить HTTPS на публичном адресе.
4. Поместить официальный `cloudflared.exe` в `output/local/tools/`. Сохранить полученный токен туннеля в приватный файл `output/local/cloudflare-token.txt` и имя домена в `output/local/public-hostname.txt`.
5. Запустить `Start-LocalPublic.cmd`. Команда поднимает локальный HTTPS-шлюз и туннель, затем проверяет API на публичном адресе.

MySQL, Grafana и Prometheus доступны только локально. `Stop-Local.cmd` останавливает туннель и контейнеры с сохранением томов. Файлы в output исключены из Git.
