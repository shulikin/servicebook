#!/usr/bin/env bash
# Чистая установка: Android-часть, разрешения, пакеты, иконка, подключение Firebase.
# Запускать один раз из папки servicebook:  bash setup.sh
set -e
cd "$(dirname "$0")"

# Java: если её нет в системе, берём из Android Studio (snap)
if ! command -v java >/dev/null 2>&1 && [ -d /snap/android-studio/current/jbr ]; then
  flutter config --jdk-dir=/snap/android-studio/current/jbr
fi

flutter create --org ge.shulikin --project-name servicebook --platforms android,web .
rm -f test/widget_test.dart

python3 - <<'PY'
import re
p = 'android/app/src/main/AndroidManifest.xml'
s = open(p, encoding='utf-8').read()
perms = [
    'android.permission.INTERNET',
    'android.permission.CAMERA',
    'android.permission.RECORD_AUDIO',
    'android.permission.ACCESS_FINE_LOCATION',
    'android.permission.ACCESS_COARSE_LOCATION',
]
add = ''.join(f'    <uses-permission android:name="{x}"/>\n' for x in perms if x not in s)
if add:
    s = s.replace('<application', add + '    <application', 1)
intents = '''        <intent>
            <action android:name="android.speech.RecognitionService"/>
        </intent>
        <intent>
            <action android:name="android.intent.action.VIEW"/>
            <data android:scheme="https"/>
        </intent>
        <intent>
            <action android:name="android.intent.action.DIAL"/>
            <data android:scheme="tel"/>
        </intent>
'''
if 'android.speech.RecognitionService' not in s:
    if '<queries>' in s:
        s = s.replace('<queries>', '<queries>\n' + intents, 1)
    else:
        s = s.replace('</manifest>', '    <queries>\n' + intents + '    </queries>\n</manifest>', 1)
s = re.sub(r'android:label="[^"]*"', 'android:label="ServiceBook"', s, count=1)
open(p, 'w', encoding='utf-8').write(s)
print('AndroidManifest.xml обновлён')
PY

# Firebase требует minSdk не ниже 23
python3 - <<'PY'
import os, re
for p in ['android/app/build.gradle.kts', 'android/app/build.gradle']:
    if os.path.exists(p):
        s = open(p, encoding='utf-8').read()
        s2 = re.sub(r'minSdk(Version)?\s*=?\s*flutter\.minSdkVersion', 'minSdk = 24', s)
        if s2 != s:
            open(p, 'w', encoding='utf-8').write(s2)
            print(p, ': minSdk = 24')
PY

flutter pub get
dart run flutter_launcher_icons

# Firebase: подключаем проект servicebook-912cc (база та же, что у прошлых версий)
export PATH="$PATH:$HOME/.pub-cache/bin"
if ! command -v flutterfire >/dev/null 2>&1; then
  dart pub global activate flutterfire_cli
fi
flutterfire configure --project=servicebook-912cc --platforms=android,web \
  --android-package-name=ge.shulikin.servicebook --yes || true

echo
if [ -f lib/firebase_options.dart ]; then
  echo "Готово. Телефон:  flutter run"
  echo "        ПК (бухгалтерия):  bash run_pc.sh"
  echo "        правила доступа по ролям (по желанию):  bash deploy_rules.sh"
else
  echo "Firebase не подключился. Проверьте вход:  firebase login"
  echo "и повторите:  flutterfire configure --project=servicebook-912cc --platforms=android,web"
fi
