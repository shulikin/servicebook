// ServiceBook для ПК: бухгалтерия и сверка. Запуск:  flutter run -d chrome -t lib/main_pc.dart
import 'package:cloud_firestore/cloud_firestore.dart' as fs;
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'firebase_options.dart'; // создаётся командой: flutterfire configure
import 'help_text.dart';
import 'pc/pc_app.dart';
import 'settings.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('ru');
  await Settings.instance.load();
  helpBook = webHelp; // на ПК — инструкция по ролям
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  // на ПК всегда читаем свежие данные из облака, без локальной копии
  fs.FirebaseFirestore.instance.settings = const fs.Settings(persistenceEnabled: false);
  runApp(const PcApp());
}
