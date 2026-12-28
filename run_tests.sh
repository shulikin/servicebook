#!/usr/bin/env bash
# Проверка ServiceBook: анализ кода и все тесты. Итог — в test_report.txt (его можно прислать целиком).
cd "$(dirname "$0")"
{
  echo "=== ServiceBook: проверка $(date '+%d.%m.%Y %H:%M') ==="
  echo
  echo "=== 1. flutter analyze (ошибки в коде) ==="
  flutter analyze --no-fatal-infos --no-fatal-warnings
  echo
  echo "=== 2. flutter test (тесты) ==="
  flutter test --reporter expanded
} 2>&1 | tee test_report.txt
echo
echo "Отчёт сохранён: $(pwd)/test_report.txt"
