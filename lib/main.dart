import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'db.dart';
import 'ia/fila.dart';
import 'screens/obras.dart';
import 'sync/sincronia.dart';
import 'tema.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Db.i.abrir();
  runApp(const InspecaoApp());
  Sincronia.i.iniciar();
  FilaIA.i.iniciar();
}

class InspecaoApp extends StatelessWidget {
  const InspecaoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Inspeção IA',
      debugShowCheckedModeBanner: false,
      locale: const Locale('pt', 'BR'),
      supportedLocales: const [Locale('pt', 'BR')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: temaApp(Brightness.light),
      darkTheme: temaApp(Brightness.dark),
      home: const ObrasScreen(),
    );
  }
}
