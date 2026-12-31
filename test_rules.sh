#!/usr/bin/env bash
# Проверка правил доступа (firestore.rules) на эмуляторе Firebase — настоящая база не трогается.
# Нужны: Java (sudo apt install default-jre), Node.js, Firebase CLI (npm install -g firebase-tools).
# Отчёт — в rules_report.txt.
cd "$(dirname "$0")"
command -v java >/dev/null || { echo "Нужна Java:  sudo apt install default-jre"; exit 1; }
command -v node >/dev/null || { echo "Нужен Node.js:  sudo apt install nodejs npm"; exit 1; }
command -v firebase >/dev/null || { echo "Нужен Firebase CLI:  npm install -g firebase-tools"; exit 1; }
[ -d test_rules/node_modules ] || (cd test_rules && npm install --silent --no-audit --no-fund)
firebase emulators:exec --only firestore --project demo-servicebook "node test_rules/rules.test.mjs"
