import 'package:flutter/material.dart';

import 'store.dart';
import 'ui/home_screen.dart';
import 'ui/palette.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Store.init();
  runApp(const CoilApp());
}

class CoilApp extends StatelessWidget {
  const CoilApp({super.key});

  @override
  Widget build(BuildContext context) {
    final buttonText = WidgetStatePropertyAll(const TextStyle(fontWeight: FontWeight.w800, letterSpacing: 1.2));
    return MaterialApp(
      title: 'Coil',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: Palette.night,
        colorScheme: const ColorScheme.dark(
          primary: Palette.saffron,
          onPrimary: Palette.night,
          secondary: Palette.mint,
          surface: Palette.board,
          onSurface: Palette.cream,
          secondaryContainer: Palette.cream,
          onSecondaryContainer: Palette.night,
          outline: Palette.edge,
        ),
        inputDecorationTheme: const InputDecorationTheme(
          filled: true,
          fillColor: Palette.night,
          labelStyle: TextStyle(color: Palette.dim),
          enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: Palette.edge, width: 2), borderRadius: BorderRadius.all(Radius.circular(12))),
          focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: Palette.mint, width: 2), borderRadius: BorderRadius.all(Radius.circular(12))),
          errorBorder: OutlineInputBorder(borderSide: BorderSide(color: Palette.rasp, width: 2), borderRadius: BorderRadius.all(Radius.circular(12))),
          focusedErrorBorder: OutlineInputBorder(borderSide: BorderSide(color: Palette.rasp, width: 2), borderRadius: BorderRadius.all(Radius.circular(12))),
        ),
        filledButtonTheme: FilledButtonThemeData(style: ButtonStyle(textStyle: buttonText)),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: ButtonStyle(
            textStyle: buttonText,
            foregroundColor: const WidgetStatePropertyAll(Palette.cream),
            side: const WidgetStatePropertyAll(BorderSide(color: Palette.edge, width: 2)),
          ),
        ),
      ),
      home: const HomeScreen(),
    );
  }
}
