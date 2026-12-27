import 'package:flutter/material.dart';

enum TargetLanguage {
  english(
    code: 'en',
    ttsLocale: 'en-US',
    nameAr: 'الإنجليزية',
    nameEn: 'English',
    flag: '🇬🇧',
  ),
  hindi(
    code: 'hi',
    ttsLocale: 'hi-IN',
    nameAr: 'الهندية',
    nameEn: 'Hindi',
    flag: '🇮🇳',
  ),
  spanish(
    code: 'es',
    ttsLocale: 'es-ES',
    nameAr: 'الإسبانية',
    nameEn: 'Spanish',
    flag: '🇪🇸',
  );

  const TargetLanguage({
    required this.code,
    required this.ttsLocale,
    required this.nameAr,
    required this.nameEn,
    required this.flag,
  });

  final String code;
  final String ttsLocale;
  final String nameAr;
  final String nameEn;
  final String flag;

  String label({required bool isArabic}) => isArabic ? nameAr : nameEn;

  static TargetLanguage fromCode(String code) {
    return TargetLanguage.values.firstWhere(
      (l) => l.code == code,
      orElse: () => TargetLanguage.english,
    );
  }
}

enum LessonCategory {
  vocabulary(
    id: 'vocabulary',
    titleAr: 'المفردات',
    titleEn: 'Vocabulary',
    icon: Icons.menu_book_rounded,
    colorValue: 0xFF4F46E5,
  ),
  phrases(
    id: 'phrases',
    titleAr: 'العبارات اليومية',
    titleEn: 'Daily Phrases',
    icon: Icons.chat_bubble_outline_rounded,
    colorValue: 0xFF0EA5E9,
  ),
  grammar(
    id: 'grammar',
    titleAr: 'القواعد',
    titleEn: 'Grammar',
    icon: Icons.rule_rounded,
    colorValue: 0xFF10B981,
  ),
  travel(
    id: 'travel',
    titleAr: 'السفر والمواصلات',
    titleEn: 'Travel',
    icon: Icons.flight_takeoff_rounded,
    colorValue: 0xFFF59E0B,
  ),
  workTech(
    id: 'work_tech',
    titleAr: 'العمل والتقنية',
    titleEn: 'Work & Tech',
    icon: Icons.laptop_mac_rounded,
    colorValue: 0xFF8B5CF6,
  ),
  numbers(
    id: 'numbers',
    titleAr: 'الأرقام والوقت',
    titleEn: 'Numbers & Time',
    icon: Icons.schedule_rounded,
    colorValue: 0xFFEC4899,
  );

  const LessonCategory({
    required this.id,
    required this.titleAr,
    required this.titleEn,
    required this.icon,
    required this.colorValue,
  });

  final String id;
  final String titleAr;
  final String titleEn;
  final IconData icon;
  final int colorValue;

  Color get color => Color(colorValue);
  String title({required bool isArabic}) => isArabic ? titleAr : titleEn;

  static LessonCategory fromId(String id) {
    return LessonCategory.values.firstWhere(
      (c) => c.id == id,
      orElse: () => LessonCategory.vocabulary,
    );
  }
}

@immutable
class VocabCard {
  const VocabCard({
    required this.id,
    required this.language,
    required this.category,
    required this.term,
    required this.translationAr,
    required this.pronunciation,
    required this.example,
    this.exampleTranslation = '',
    this.mastered = false,
    this.isCustom = false,
    this.repetitions = 0,
    this.easeFactor = 2.5,
    this.intervalDays = 0,
    this.nextReviewAtMs = 0,
    this.lastReviewedAtMs,
  });

  final String id;
  final TargetLanguage language;
  final LessonCategory category;
  final String term;
  final String translationAr;
  final String pronunciation;
  final String example;
  final String exampleTranslation;
  final bool mastered;
  final bool isCustom;
  final int repetitions;
  final double easeFactor;
  final int intervalDays;
  final int nextReviewAtMs;
  final int? lastReviewedAtMs;
}

@immutable
class QuizQuestion {
  const QuizQuestion({
    required this.card,
    required this.options,
    required this.correctIndex,
  });

  final VocabCard card;
  final List<String> options;
  final int correctIndex;
}

@immutable
class QuizRecord {
  const QuizRecord({
    required this.id,
    required this.languageCode,
    required this.categoryId,
    required this.score,
    required this.total,
    required this.createdAtMs,
  });

  final int id;
  final String languageCode;
  final String categoryId;
  final int score;
  final int total;
  final int createdAtMs;

  double get accuracy => total <= 0 ? 0.0 : score / total;
}

@immutable
class LearningStats {
  const LearningStats({
    required this.totalXp,
    required this.masteredCount,
    required this.totalCards,
    required this.quizCount,
    required this.averageAccuracy,
    required this.streakDays,
    required this.todayReviewed,
  });

  final int totalXp;
  final int masteredCount;
  final int totalCards;
  final int quizCount;
  final double averageAccuracy;
  final int streakDays;
  final int todayReviewed;
}

String todayDateKey([DateTime? date]) {
  final d = date ?? DateTime.now();
  return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}
