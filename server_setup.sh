#!/usr/bin/env bash
# Один раз на сервере (ssh aleksey@93.188.187.42):  bash server_setup.sh
# Папка для веб-версии, Caddy отдаёт её на servicebook.shulikin.com, ключ для GitHub.
set -e
DOMAIN=servicebook.shulikin.com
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

echo "== Ключ для GitHub"
mkdir -p ~/.ssh && chmod 700 ~/.ssh
[ -f ~/.ssh/github_deploy ] || ssh-keygen -q -t ed25519 -N '' -C github-deploy -f ~/.ssh/github_deploy
grep -q "$(cut -d' ' -f2 ~/.ssh/github_deploy.pub)" ~/.ssh/authorized_keys 2>/dev/null ||
  echo "restrict $(cat ~/.ssh/github_deploy.pub)" >> ~/.ssh/authorized_keys
chmod 600 ~/.ssh/authorized_keys
command -v rsync >/dev/null || sudo apt-get install -y rsync

IP=$(curl -s -4 ifconfig.me || hostname -I | cut -d' ' -f1)
echo
echo "================ В GitHub → Settings → Secrets and variables → Actions ================"
echo
echo "DEPLOY_HOST:"
echo "$IP"
echo
echo "DEPLOY_KNOWN_HOSTS:"
echo "$IP $(cut -d' ' -f1,2 /etc/ssh/ssh_host_ed25519_key.pub)"
echo
echo "DEPLOY_KEY (всё вместе с строками BEGIN и END):"
cat ~/.ssh/github_deploy
echo
echo "Готово. Проверка: https://$DOMAIN"
