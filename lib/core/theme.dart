import 'package:flutter/material.dart';

const ink = Color(0xff251c21);
const cream = Color(0xfff8f5f0);
const action = Color(0xffb74b36);
const sage = Color(0xff487961);
const muted = Color(0xff71645f);
const peach = Color(0xfff3dfd4);
const line = Color(0xffe6ded6);

ThemeData interviaTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: action,
    brightness: Brightness.light,
    primary: action,
    secondary: sage,
    surface: cream,
    onSurface: ink,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: cream,
    appBarTheme: const AppBarThemeData(
      backgroundColor: cream,
      foregroundColor: ink,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: line),
      ),
      contentPadding: const EdgeInsets.all(17),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    navigationBarTheme: const NavigationBarThemeData(
      backgroundColor: Colors.white,
      indicatorColor: peach,
      surfaceTintColor: Colors.transparent,
    ),
  );
}

class Brand extends StatelessWidget {
  final Color color;
  const Brand({super.key, this.color = ink});
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 39,
        height: 39,
        decoration: BoxDecoration(
          color: action,
          borderRadius: BorderRadius.circular(13),
        ),
        child: const Icon(Icons.auto_awesome, color: Colors.white, size: 22),
      ),
      const SizedBox(width: 10),
      Text(
        'intervia',
        style: TextStyle(
          color: color,
          fontSize: 28,
          fontWeight: FontWeight.w800,
          letterSpacing: -1.5,
        ),
      ),
    ],
  );
}

class Panel extends StatelessWidget {
  final Widget child;
  const Panel({super.key, required this.child});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: const Color(0xfffffdfa),
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: line),
    ),
    child: child,
  );
}

class ErrorPanel extends StatelessWidget {
  final String message;
  final VoidCallback retry;
  const ErrorPanel({super.key, required this.message, required this.retry});
  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.info_outline, color: action, size: 30),
        const SizedBox(height: 10),
        Text(message, textAlign: TextAlign.center),
        const SizedBox(height: 10),
        OutlinedButton(onPressed: retry, child: const Text('Réessayer')),
      ],
    ),
  );
}
