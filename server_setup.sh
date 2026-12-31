#!/usr/bin/env bash
# Один раз на сервере (ssh aleksey@93.188.187.42):  bash server_setup.sh
# Папка для веб-версии; Caddy отдаёт её на servicebook.shulikin.com с HTTPS.
set -e
DOMAIN=${SB_DOMAIN:-servicebook.shulikin.com}   # свой домен:  SB_DOMAIN=app.example.com bash server_setup.sh
DIR=/var/www/servicebook

echo "== Папка $DIR"
sudo mkdir -p "$DIR"
sudo chown "$USER:$USER" "$DIR"
[ -f "$DIR/index.html" ] || echo '<h1>ServiceBook: ждём первую сборку с GitHub</h1>' > "$DIR/index.html"

echo "== Caddy"
sudo cp /etc/caddy/Caddyfile "/etc/caddy/Caddyfile.bak.$(date +%F-%H%M)"
sudo tee /etc/caddy/Caddyfile >/dev/null <<CADDY
$DOMAIN {
    encode zstd gzip
    root * $DIR
    # Flutter — одна страница: любые адреса отдают index.html
    try_files {path} /index.html
    file_server
    # служебные файлы — без кэша, чтобы новая версия открывалась сразу
    @fresh path / /index.html /flutter_bootstrap.js /flutter_service_worker.js /version.json /manifest.json
    header @fresh Cache-Control "no-cache"
}
CADDY
sudo caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
sudo systemctl reload caddy

command -v rsync >/dev/null || sudo apt-get install -y rsync
echo
echo "Готово. Веб-версию выкладывать с компьютера:  bash deploy_server.sh   Проверка: https://$DOMAIN"
