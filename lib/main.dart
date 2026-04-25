import 'package:flutter/material.dart';

import 'src/pool_game_screen.dart';

void main() {
  runApp(const EightBallApp());
}

class EightBallApp extends StatelessWidget {
  const EightBallApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: '8 Ball Pool',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1B8F6B),
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: const Color(0xFFF3EFE7),
        cardColor: const Color(0xFFFFFFFF),
        useMaterial3: true,
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFFF7F3EC),
          foregroundColor: Color(0xFF143B2D),
          elevation: 0,
        ),
      ),
      home: const PoolGameScreen(),
    );
  }
}
