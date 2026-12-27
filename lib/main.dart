import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:linguaflow/core/database/lingua_database.dart';
import 'package:linguaflow/core/theme/lingua_theme.dart';
import 'package:linguaflow/features/learning/presentation/lingua_providers.dart';
import 'package:linguaflow/features/learning/presentation/main_shell.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final db = await LinguaDatabase.openDefault();
  runApp(
    ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        linguaDatabaseProvider.overrideWithValue(db),
      ],
      child: const LinguaFlowApp(),
    ),
  );
}

class LinguaFlowApp extends ConsumerWidget {
  const LinguaFlowApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    return MaterialApp(
      title: 'LinguaFlow',
      debugShowCheckedModeBanner: false,
      themeMode: mode,
      theme: LinguaTheme.light(),
      darkTheme: LinguaTheme.dark(),
      home: const MainShell(),
    );
  }
}
