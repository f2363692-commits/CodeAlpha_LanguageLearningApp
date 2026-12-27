import 'dart:math' as math;

/// Anki-style 4-button review ratings for the SM-2 spaced repetition engine.
enum ReviewRating {
  again(quality: 1, labelAr: 'نسيتها', labelEn: 'Again'),
  hard(quality: 3, labelAr: 'صعبة', labelEn: 'Hard'),
  good(quality: 4, labelAr: 'جيدة', labelEn: 'Good'),
  easy(quality: 5, labelAr: 'سهلة', labelEn: 'Easy');

  const ReviewRating({
    required this.quality,
    required this.labelAr,
    required this.labelEn,
  });

  final int quality;
  final String labelAr;
  final String labelEn;
}

/// Result produced by [Sm2Scheduler.schedule].
class Sm2Result {
  const Sm2Result({
    required this.repetitions,
    required this.easeFactor,
    required this.intervalDays,
    required this.nextReviewAtMs,
    required this.lastReviewedAtMs,
    required this.requeueInSession,
  });

  final int repetitions;
  final double easeFactor;
  final int intervalDays;
  final int nextReviewAtMs;
  final int lastReviewedAtMs;
  final bool requeueInSession;
}

/// Pure Dart SM-2 Spaced Repetition scheduler.
class Sm2Scheduler {
  const Sm2Scheduler._();

  static const double minEaseFactor = 1.3;
  static const int _msPerDay = 86400000;

  static Sm2Result schedule({
    required int repetitions,
    required double easeFactor,
    required int intervalDays,
    required ReviewRating rating,
    int? nowMs,
  }) {
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final ef = math.max(minEaseFactor, easeFactor);

    switch (rating) {
      case ReviewRating.again:
        return Sm2Result(
          repetitions: 0,
          easeFactor: math.max(minEaseFactor, _round2(ef - 0.20)),
          intervalDays: 1,
          nextReviewAtMs: now,
          lastReviewedAtMs: now,
          requeueInSession: true,
        );

      case ReviewRating.hard:
        final nextInterval = repetitions == 0
            ? 1
            : math.max(1, (intervalDays * 1.2).round());
        return Sm2Result(
          repetitions: math.max(1, repetitions),
          easeFactor: math.max(minEaseFactor, _round2(ef - 0.15)),
          intervalDays: nextInterval,
          nextReviewAtMs: now + nextInterval * _msPerDay,
          lastReviewedAtMs: now,
          requeueInSession: false,
        );

      case ReviewRating.good:
        final nextReps = repetitions + 1;
        final nextInterval = switch (nextReps) {
          1 => 1,
          2 => 6,
          _ => math.max(1, (intervalDays * ef).round()),
        };
        return Sm2Result(
          repetitions: nextReps,
          easeFactor: _round2(ef),
          intervalDays: nextInterval,
          nextReviewAtMs: now + nextInterval * _msPerDay,
          lastReviewedAtMs: now,
          requeueInSession: false,
        );

      case ReviewRating.easy:
        final nextReps = repetitions + 1;
        final nextInterval = nextReps == 1
            ? 4
            : math.max(intervalDays + 1, (intervalDays * ef * 1.3).round());
        return Sm2Result(
          repetitions: nextReps,
          easeFactor: _round2(ef + 0.15),
          intervalDays: nextInterval,
          nextReviewAtMs: now + nextInterval * _msPerDay,
          lastReviewedAtMs: now,
          requeueInSession: false,
        );
    }
  }

  /// Returns localized Arabic interval preview labels for each rating button.
  static Map<ReviewRating, String> previewIntervals({
    required int repetitions,
    required double easeFactor,
    required int intervalDays,
    bool isArabic = true,
  }) {
    final out = <ReviewRating, String>{};
    for (final rating in ReviewRating.values) {
      final res = schedule(
        repetitions: repetitions,
        easeFactor: easeFactor,
        intervalDays: intervalDays,
        rating: rating,
      );
      if (res.requeueInSession) {
        out[rating] = isArabic ? 'خلال الجلسة' : 'This session';
      } else {
        out[rating] = formatInterval(res.intervalDays, isArabic: isArabic);
      }
    }
    return out;
  }

  static String formatInterval(int days, {bool isArabic = true}) {
    if (!isArabic) {
      if (days <= 1) return '1 day';
      if (days < 14) return '$days days';
      if (days < 60) return '${(days / 7).round()} wks';
      return '${(days / 30).round()} mos';
    }
    if (days <= 1) return 'غداً';
    if (days == 2) return 'يومان';
    if (days <= 10) return '$days أيام';
    if (days < 28) {
      final weeks = (days / 7).round();
      if (weeks <= 1) return 'أسبوع';
      if (weeks == 2) return 'أسبوعان';
      return '$weeks أسابيع';
    }
    final months = (days / 30).round();
    if (months <= 1) return 'شهر';
    if (months == 2) return 'شهران';
    if (months <= 10) return '$months أشهر';
    return '$months شهراً';
  }

  static double _round2(double v) => (v * 100).roundToDouble() / 100.0;
}
