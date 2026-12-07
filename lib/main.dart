import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'db.dart';
import 'screens/obras.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Db.i.abrir();
  runApp(const InspecaoApp());
}

class InspecaoApp extends StatelessWidget {
  const InspecaoApp({super.key});

  @override
  Widget build(BuildContext context) {
    const semente = Color(0xFF1F4E79);
    return MaterialApp(
      title: 'Inspeção Predial',
      debugShowCheckedModeBanner: false,
      locale: const Locale('pt', 'BR'),
      supportedLocales: const [Locale('pt', 'BR')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: semente),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: semente, brightness: Brightness.dark),
        useMaterial3: true,
      ),
      home: const ObrasScreen(),
    );
  }
}
