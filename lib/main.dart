import 'package:flutter/material.dart';
import 'home.dart';
import 'session.dart';

void main() {
  launchToken = Uri.base.fragment;
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const RelayApp());
}

class RelayApp extends StatelessWidget {
  final bool offline;
  const RelayApp({super.key, this.offline = false});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Relay',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: green,
        primary: green,
        surface: Colors.white,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        enabledBorder: OutlineInputBorder(
          borderSide: const BorderSide(color: line),
          borderRadius: BorderRadius.circular(14),
        ),
      ),
    ),
    home: Home(offline: offline),
  );
}
