import 'package:animations/animations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:linguaflow/features/learning/domain/models.dart';
import 'package:linguaflow/features/learning/presentation/lingua_providers.dart';
import 'package:linguaflow/services/sm2_scheduler.dart';
import 'package:linguaflow/services/tts_service.dart';

/// Interactive Flashcards screen supporting both classic browse mode and
/// Anki-style SM-2 Spaced Repetition mode (`sm2ReviewMode: true`).
class FlashcardsScreen extends ConsumerStatefulWidget {
  const FlashcardsScreen({
    super.key,
    required this.title,
    required this.cards,
    this.sm2ReviewMode = false,
  });

  final String title;
  final List<VocabCard> cards;
  final bool sm2ReviewMode;

  @override
  ConsumerState<FlashcardsScreen> createState() => _FlashcardsScreenState();
}

class _FlashcardsScreenState extends ConsumerState<FlashcardsScreen> {
  final TtsService _tts = TtsService();
  int _index = 0;
  bool _navReverse = false;
  int _reviewedCount = 0;
  int _requeuedCount = 0;
  bool _showAnswer = false;
  bool _slowMode = false;
  bool _sessionComplete = false;
  late List<VocabCard> _localCards;

  @override
  void initState() {
    super.initState();
    _localCards = List<VocabCard>.from(widget.cards);
  }

  @override
  void dispose() {
    _tts.stop();
    super.dispose();
  }

  void _go(int delta) {
    final next = _index + delta;
    if (next < 0 || next >= _localCards.length) return;
    setState(() {
      _navReverse = delta < 0;
      _index = next;
      _showAnswer = false;
    });
  }

  void _rateSm2(ReviewRating rating) {
    final card = _localCards[_index];
    final result = Sm2Scheduler.schedule(
      repetitions: card.repetitions,
      easeFactor: card.easeFactor,
      intervalDays: card.intervalDays,
      rating: rating,
    );
    ref.read(linguaDatabaseProvider).updateCardReviewSchedule(card.id, result);
    ref.read(dataRevisionProvider.notifier).state++;

    setState(() {
      _reviewedCount++;
      final updated = VocabCard(
        id: card.id,
        language: card.language,
        category: card.category,
        term: card.term,
        translationAr: card.translationAr,
        pronunciation: card.pronunciation,
        example: card.example,
        exampleTranslation: card.exampleTranslation,
        mastered: result.repetitions >= 3 && result.intervalDays >= 21,
        isCustom: card.isCustom,
        repetitions: result.repetitions,
        easeFactor: result.easeFactor,
        intervalDays: result.intervalDays,
        nextReviewAtMs: result.nextReviewAtMs,
        lastReviewedAtMs: result.lastReviewedAtMs,
      );
      if (result.requeueInSession) {
        _requeuedCount++;
        _localCards.add(updated);
      } else {
        _localCards[_index] = updated;
      }

      if (_index + 1 < _localCards.length) {
        _navReverse = false;
        _index++;
        _showAnswer = false;
      } else {
        _sessionComplete = true;
      }
    });
  }

  void _toggleMastered() {
    final card = _localCards[_index];
    final next = !card.mastered;
    ref.read(linguaDatabaseProvider).toggleMastered(card.id, next);
    ref.read(dataRevisionProvider.notifier).state++;
    setState(() {
      _localCards[_index] = VocabCard(
        id: card.id,
        language: card.language,
        category: card.category,
        term: card.term,
        translationAr: card.translationAr,
        pronunciation: card.pronunciation,
        example: card.example,
        exampleTranslation: card.exampleTranslation,
        mastered: next,
        isCustom: card.isCustom,
        repetitions: card.repetitions,
        easeFactor: card.easeFactor,
        intervalDays: card.intervalDays,
        nextReviewAtMs: card.nextReviewAtMs,
        lastReviewedAtMs: card.lastReviewedAtMs,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final isAr = ref.watch(uiArabicProvider);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    if (_localCards.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: Center(
          child: Text(
            isAr ? 'لا توجد بطاقات في هذا القسم حالياً.' : 'No cards yet.',
          ),
        ),
      );
    }

    if (_sessionComplete) {
      return Directionality(
        textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
        child: Scaffold(
          appBar: AppBar(title: Text(widget.title)),
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.verified_rounded,
                        size: 62,
                        color: Color(0xFF2A9D8F),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        isAr
                            ? 'أحسنت! اكتملت جلسة المراجعة'
                            : 'Review Session Complete!',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        isAr
                            ? 'تمت مراجعة $_reviewedCount بطاقة'
                            : 'Reviewed $_reviewedCount cards',
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: cs.primary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (_requeuedCount > 0) ...[
                        const SizedBox(height: 4),
                        Text(
                          isAr
                              ? 'أُعيدت $_requeuedCount بطاقات للتقوية خلال الجلسة'
                              : '$_requeuedCount cards repeated for reinforcement',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                      FilledButton.icon(
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.check_rounded),
                        label: Text(isAr ? 'العودة للرئيسية' : 'Back Home'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final card = _localCards[_index];
    final progress = (_index + 1) / _localCards.length;
    final previews = widget.sm2ReviewMode
        ? Sm2Scheduler.previewIntervals(
            repetitions: card.repetitions,
            easeFactor: card.easeFactor,
            intervalDays: card.intervalDays,
            isArabic: isAr,
          )
        : const <ReviewRating, String>{};

    return Directionality(
      textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.title),
          actions: [
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  '${_index + 1} / ${_localCards.length}',
                  style: theme.textTheme.labelLarge,
                ),
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(value: progress, minHeight: 7),
                ),
                const SizedBox(height: 18),

                // Main Flip Card (SharedAxisTransition horizontal between cards)
                Expanded(
                  child: PageTransitionSwitcher(
                    duration: const Duration(milliseconds: 320),
                    reverse: _navReverse,
                    transitionBuilder: (child, primary, secondary) =>
                        SharedAxisTransition(
                          animation: primary,
                          secondaryAnimation: secondary,
                          transitionType: SharedAxisTransitionType.horizontal,
                          fillColor: Colors.transparent,
                          child: child,
                        ),
                    child: GestureDetector(
                      key: ValueKey<String>('${card.id}_$_index'),
                      onTap: () => setState(() => _showAnswer = !_showAnswer),
                      child: Card(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: card.category.color.withValues(
                                    alpha: 0.14,
                                  ),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '${card.language.flag} ${card.category.title(isArabic: isAr)}',
                                  style: TextStyle(
                                    color: card.category.color,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 22),
                              Directionality(
                                textDirection: TextDirection.ltr,
                                child: Text(
                                  card.term,
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.headlineMedium
                                      ?.copyWith(fontWeight: FontWeight.w900),
                                ),
                              ),
                              const SizedBox(height: 10),
                              if (card.pronunciation.isNotEmpty)
                                Directionality(
                                  textDirection: TextDirection.ltr,
                                  child: Text(
                                    card.pronunciation,
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(
                                          color: cs.primary,
                                          fontWeight: FontWeight.w600,
                                        ),
                                  ),
                                ),
                              const SizedBox(height: 14),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                alignment: WrapAlignment.center,
                                children: [
                                  FilledButton.tonalIcon(
                                    key: const Key('flashcard_speak_btn'),
                                    onPressed: () => _tts.speak(
                                      card.term,
                                      languageCode: card.language.code,
                                      accent: 'us',
                                      slow: _slowMode,
                                    ),
                                    icon: const Icon(Icons.volume_up_rounded),
                                    label: Text(
                                      card.language == TargetLanguage.english
                                          ? 'US'
                                          : (isAr ? 'استمع' : 'Listen'),
                                    ),
                                  ),
                                  if (card.language == TargetLanguage.english)
                                    OutlinedButton.icon(
                                      onPressed: () => _tts.speak(
                                        card.term,
                                        languageCode: 'en',
                                        accent: 'uk',
                                        slow: _slowMode,
                                      ),
                                      icon: const Icon(
                                        Icons.volume_up_outlined,
                                        size: 18,
                                      ),
                                      label: const Text('UK'),
                                    ),
                                  FilterChip(
                                    selected: _slowMode,
                                    label: const Text(
                                      '0.5x',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12,
                                      ),
                                    ),
                                    onSelected: (v) =>
                                        setState(() => _slowMode = v),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 22),
                              if (_showAnswer) ...[
                                Divider(color: cs.outlineVariant),
                                const SizedBox(height: 14),
                                Text(
                                  card.translationAr,
                                  key: const Key('flashcard_translation_text'),
                                  textAlign: TextAlign.center,
                                  style: theme.textTheme.headlineSmall
                                      ?.copyWith(
                                        color: const Color(0xFF2A9D8F),
                                        fontWeight: FontWeight.w800,
                                      ),
                                ),
                                if (card.example.isNotEmpty) ...[
                                  const SizedBox(height: 14),
                                  Directionality(
                                    textDirection: TextDirection.ltr,
                                    child: Text(
                                      card.example,
                                      textAlign: TextAlign.center,
                                      style: theme.textTheme.bodyLarge,
                                    ),
                                  ),
                                  if (card.exampleTranslation.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 6),
                                      child: Text(
                                        card.exampleTranslation,
                                        textAlign: TextAlign.center,
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(
                                              color: cs.onSurfaceVariant,
                                            ),
                                      ),
                                    ),
                                ],
                              ] else
                                Text(
                                  isAr
                                      ? 'اضغط على «إظهار الترجمة» أو المس البطاقة'
                                      : 'Tap "Show Answer" to reveal translation',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),

                if (widget.sm2ReviewMode && _showAnswer) ...[
                  Row(
                    children: [
                      _Sm2Button(
                        rating: ReviewRating.again,
                        label: isAr ? 'نسيتها' : 'Again',
                        sublabel: previews[ReviewRating.again] ?? '',
                        color: const Color(0xFFC64545),
                        onTap: () => _rateSm2(ReviewRating.again),
                      ),
                      const SizedBox(width: 6),
                      _Sm2Button(
                        rating: ReviewRating.hard,
                        label: isAr ? 'صعبة' : 'Hard',
                        sublabel: previews[ReviewRating.hard] ?? '',
                        color: const Color(0xFFD99026),
                        onTap: () => _rateSm2(ReviewRating.hard),
                      ),
                      const SizedBox(width: 6),
                      _Sm2Button(
                        rating: ReviewRating.good,
                        label: isAr ? 'جيدة' : 'Good',
                        sublabel: previews[ReviewRating.good] ?? '',
                        color: const Color(0xFF2A9D8F),
                        onTap: () => _rateSm2(ReviewRating.good),
                      ),
                      const SizedBox(width: 6),
                      _Sm2Button(
                        rating: ReviewRating.easy,
                        label: isAr ? 'سهلة' : 'Easy',
                        sublabel: previews[ReviewRating.easy] ?? '',
                        color: const Color(0xFF3B82F6),
                        onTap: () => _rateSm2(ReviewRating.easy),
                      ),
                    ],
                  ),
                ] else ...[
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          key: const Key('flashcard_show_answer_btn'),
                          onPressed: () =>
                              setState(() => _showAnswer = !_showAnswer),
                          icon: Icon(
                            _showAnswer
                                ? Icons.visibility_off_rounded
                                : Icons.visibility_rounded,
                          ),
                          label: Text(
                            _showAnswer
                                ? (isAr ? 'إخفاء الترجمة' : 'Hide Answer')
                                : (isAr ? 'إظهار الترجمة' : 'Show Answer'),
                          ),
                        ),
                      ),
                      if (!widget.sm2ReviewMode) ...[
                        const SizedBox(width: 10),
                        FilledButton.tonalIcon(
                          key: const Key('flashcard_mastered_btn'),
                          onPressed: _toggleMastered,
                          icon: Icon(
                            card.mastered
                                ? Icons.check_circle_rounded
                                : Icons.check_circle_outline_rounded,
                            color: card.mastered
                                ? const Color(0xFF2A9D8F)
                                : null,
                          ),
                          label: Text(
                            card.mastered
                                ? (isAr ? 'مُتقنة' : 'Mastered')
                                : (isAr ? 'أعرفها' : 'Know it'),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (!widget.sm2ReviewMode) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            key: const Key('flashcard_prev_btn'),
                            onPressed: _index > 0 ? () => _go(-1) : null,
                            icon: const Icon(Icons.chevron_left_rounded),
                            label: Text(isAr ? 'السابق' : 'Previous'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            key: const Key('flashcard_next_btn'),
                            onPressed: _index < _localCards.length - 1
                                ? () => _go(1)
                                : null,
                            icon: const Icon(Icons.chevron_right_rounded),
                            label: Text(isAr ? 'التالي' : 'Next'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Sm2Button extends StatelessWidget {
  const _Sm2Button({
    required this.rating,
    required this.label,
    required this.sublabel,
    required this.color,
    required this.onTap,
  });

  final ReviewRating rating;
  final String label;
  final String sublabel;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Material(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          key: Key('sm2_rate_${rating.name}'),
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: color.withValues(alpha: 0.45)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.w900,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  sublabel,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color.withValues(alpha: 0.9),
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
