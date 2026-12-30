#!/usr/bin/env bash
# ServiceBook для ПК (бухгалтерия) — в браузере. База та же, что в телефоне.
#   bash run_pc.sh         — открыть в Chrome
#   bash run_pc.sh build   — собрать готовую папку build/web и запустить её на http://localhost:8001
cd "$(dirname "$0")"
if [ "$1" = "build" ]; then
  flutter build web -t lib/main_pc.dart --release
  echo "Открой в браузере:  http://localhost:8001   (остановить — Ctrl+C)"
  cd build/web && python3 -m http.server 8001
elif flutter devices 2>/dev/null | grep -qi chrome; then
  flutter run -d chrome -t lib/main_pc.dart
else
  echo "Chrome не найден — открой в любом браузере адрес, который появится ниже (http://localhost:8080)"
  flutter run -d web-server --web-port 8080 -t lib/main_pc.dart
fi
