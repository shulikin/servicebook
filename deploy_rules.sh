#!/usr/bin/env bash
# Загрузить правила доступа по ролям (firestore.rules) в Firebase.
# Владелец alex@shulikin.com имеет полный доступ всегда — запереть себя нельзя.
cd "$(dirname "$0")"
command -v firebase >/dev/null 2>&1 || { echo "Нужен Firebase CLI:  npm install -g firebase-tools  и  firebase login"; exit 1; }
firebase deploy --only firestore:rules --project servicebook-912cc
