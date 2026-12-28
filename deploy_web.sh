#!/usr/bin/env bash
# Выложить версию для ПК на Firebase Hosting — откроется по ссылке с любого компьютера:
#   https://servicebook-912cc.web.app
cd "$(dirname "$0")"
command -v firebase >/dev/null 2>&1 || { echo "Нужен Firebase CLI:  npm install -g firebase-tools  и  firebase login"; exit 1; }
flutter build web -t lib/main_pc.dart --release && firebase deploy --only hosting --project servicebook-912cc
