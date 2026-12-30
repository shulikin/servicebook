#!/usr/bin/env bash
# На ноутбуке, в папке servicebook: выводит секрет FIREBASE_OPTIONS для GitHub (одна длинная строка).
cd "$(dirname "$0")"
base64 -w0 lib/firebase_options.dart; echo
