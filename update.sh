#!/usr/bin/env bash
# Обновить проект из архива новой версии (папка та же, Git видит изменения):
#   bash update.sh ~/Загрузки/ServiceBook-0.21.zip
set -e
cd "$(dirname "$0")"
zip="$1"
[ -f "$zip" ] || { echo "Укажи архив:  bash update.sh путь/к/ServiceBook-X.YY.zip"; exit 1; }
tmp=$(mktemp -d)
unzip -q "$zip" -d "$tmp"
src=$(find "$tmp" -mindepth 1 -maxdepth 1 -type d | head -1)
[ -f "$src/pubspec.yaml" ] || { echo "В архиве нет проекта ServiceBook"; rm -rf "$tmp"; exit 1; }
rsync -a --delete \
  --exclude .git --exclude .gitignore.local \
  --exclude android --exclude ios --exclude web --exclude linux --exclude macos --exclude windows \
  --exclude build --exclude .dart_tool --exclude .idea --exclude .vscode --exclude .firebase \
  --exclude lib/firebase_options.dart --exclude test_report.txt --exclude rules_report.txt --exclude pubspec.lock \
  --exclude test_rules/node_modules \
  --exclude .flutter-plugins --exclude .flutter-plugins-dependencies \
  "$src"/ ./
rm -rf "$tmp"
ver=$(grep -m1 '^version:' pubspec.yaml | sed 's/version: *//; s/+.*//')
flutter pub get
if [ -d .git ]; then
  git add -A
  git commit -q -m "ServiceBook $ver" && echo "Фиксация: ServiceBook $ver" || echo "Изменений нет"
fi
echo
echo "Обновлено до $ver."
echo "Проверка:          bash run_tests.sh"
echo "Отправить на GitHub: git push   (или «Синхронизировать» в VS Code)"
