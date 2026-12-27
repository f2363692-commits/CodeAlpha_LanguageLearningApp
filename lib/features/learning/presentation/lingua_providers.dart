import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:linguaflow/core/database/lingua_database.dart';
import 'package:linguaflow/core/tts/pronunciation_service.dart';
import 'package:linguaflow/features/learning/domain/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

final linguaDatabaseProvider = Provider<LinguaDatabase>((ref) {
  throw UnimplementedError('Override linguaDatabaseProvider in main()');
});

final sharedPrefsProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError('Override sharedPrefsProvider in main()');
});

final pronunciationProvider = Provider<PronunciationService>((ref) {
  final svc = PronunciationService();
  ref.onDispose(svc.stop);
  return svc;
});

final uiArabicProvider = StateProvider<bool>((ref) {
  final prefs = ref.read(sharedPrefsProvider);
  return prefs.getBool('lingua.ui_ar') ?? true;
});

final themeModeProvider = StateProvider<ThemeMode>((ref) {
  final prefs = ref.read(sharedPrefsProvider);
  final raw = prefs.getString('lingua.theme') ?? 'system';
  return switch (raw) {
    'dark' => ThemeMode.dark,
    'light' => ThemeMode.light,
    _ => ThemeMode.system,
  };
});

final targetLanguageProvider = StateProvider<TargetLanguage>((ref) {
  final prefs = ref.read(sharedPrefsProvider);
  return TargetLanguage.fromCode(prefs.getString('lingua.target_lang') ?? 'en');
});

final dataRevisionProvider = StateProvider<int>((ref) => 0);

final activeCardsProvider = Provider<List<VocabCard>>((ref) {
  ref.watch(dataRevisionProvider);
  final lang = ref.watch(targetLanguageProvider);
  return ref.read(linguaDatabaseProvider).getCards(language: lang);
});

final learningStatsProvider = Provider<LearningStats>((ref) {
  ref.watch(dataRevisionProvider);
  final lang = ref.watch(targetLanguageProvider);
  return ref.read(linguaDatabaseProvider).computeStats(lang);
});

final quizHistoryProvider = Provider<List<QuizRecord>>((ref) {
  ref.watch(dataRevisionProvider);
  return ref.read(linguaDatabaseProvider).getQuizHistory();
});
