#!/usr/bin/env bash
# Выложить веб-версию на https://servicebook.shulikin.com прямо с ноутбука (без GitHub).
# Запуск из папки servicebook:  bash deploy_server.sh
set -e
cd "$(dirname "$0")"
HOST=${SB_HOST:-aleksey@93.188.187.42}   # свой сервер:  SB_HOST=user@host bash deploy_server.sh
echo "== Сборка веб-версии"
flutter build web -t lib/main_pc.dart --release
echo "== Копирование на сервер"
rsync -az --delete --info=progress2 build/web/ "$HOST:/var/www/servicebook/"
echo "Готово: https://servicebook.shulikin.com  (в браузере Ctrl+Shift+R)"
