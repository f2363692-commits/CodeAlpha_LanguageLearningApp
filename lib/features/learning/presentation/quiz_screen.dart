import 'dart:math';

import 'package:animations/animations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:linguaflow/database/database_helper.dart';
import 'package:linguaflow/features/learning/domain/models.dart';
import 'package:linguaflow/features/learning/presentation/lingua_providers.dart';
import 'package:linguaflow/services/tts_service.dart';

/// Quiz question modes supported by [QuizScreen].
enum QuizMode { mcq, listening, cloze }

/// Source pool selector for smart quiz setup.
enum QuizSource { savedCards, oxfordA1, oxfordA2, oxfordB1, oxfordB2, current }

/// Extended question supporting MCQ, Listening, and Cloze (Tatoeba fill-in-the-blank).
class SmartQuizQuestion {
  const SmartQuizQuestion({
    required this.mode,
    required this.promptTitle,
    required this.term,
    required this.pronunciation,
    required this.languageCode,
    required this.options,
    required this.correctIndex,
    this.sentenceHint = '',
    this.fullSentence = '',
  });

  final QuizMode mode;
  final String promptTitle;
  final String term;
  final String pronunciation;
  final String languageCode;
  final List<String> options;
  final int correctIndex;
  final String sentenceHint;
  final String fullSentence;
}

/// Generates shuffled multiple-choice questions from a pool of [VocabCard]s.
List<QuizQuestion> generateQuizQuestions(
  List<VocabCard> pool, {
  int maxQuestions = 6,
  int seed = 42,
}) {
  if (pool.isEmpty) return const [];
  final rng = Random(seed);
  final shuffled = List<VocabCard>.from(pool)..shuffle(rng);
  final selected = shuffled.take(maxQuestions).toList();

  return selected.map((card) {
    final distractors =
        pool
            .where(
              (c) => c.id != card.id && c.translationAr != card.translationAr,
            )
            .map((c) => c.translationAr)
            .toSet()
            .toList()
          ..shuffle(rng);
    final options = <String>[card.translationAr, ...distractors.take(3)]
      ..shuffle(rng);
    return QuizQuestion(
      card: card,
      options: options,
      correctIndex: options.indexOf(card.translationAr),
    );
  }).toList();
}

/// Interactive Practice Quiz Screen with setup sheet, MCQ, Listening Quiz,
/// and Cloze (fill-in-the-blank) powered by Tatoeba examples in `linguaflow_dict.db`.
class QuizScreen extends ConsumerStatefulWidget {
  const QuizScreen({
    super.key,
    required this.language,
    required this.categoryId,
    required this.title,
    required this.cards,
    this.showSetup = false,
  });

  final TargetLanguage language;
  final String categoryId;
  final String title;
  final List<VocabCard> cards;
  final bool showSetup;

  @override
  ConsumerState<QuizScreen> createState() => _QuizScreenState();
}

class _QuizScreenState extends ConsumerState<QuizScreen> {
  final TtsService _tts = TtsService();

  bool _inSetup = false;
  bool _buildingQuiz = false;
  QuizSource _source = QuizSource.current;
  QuizMode _mode = QuizMode.mcq;
  bool _showHint = false;
  String? _setupNotice;

  late List<SmartQuizQuestion> _questions;
  int _qIndex = 0;
  int _score = 0;
  int? _pickedIndex;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _inSetup = widget.showSetup;
    _questions = _buildFromCards(widget.cards, QuizMode.mcq);
  }

  @override
  void dispose() {
    _tts.stop();
    super.dispose();
  }

  List<SmartQuizQuestion> _buildFromCards(List<VocabCard> pool, QuizMode mode) {
    final base = generateQuizQuestions(
      pool,
      maxQuestions: 6,
      seed: DateTime.now().millisecondsSinceEpoch,
    );
    return base
        .map(
          (q) => SmartQuizQuestion(
            mode: mode == QuizMode.listening
                ? QuizMode.listening
                : QuizMode.mcq,
            promptTitle: q.card.term,
            term: q.card.term,
            pronunciation: q.card.pronunciation,
            languageCode: q.card.language.code,
            options: q.options,
            correctIndex: q.correctIndex,
            sentenceHint: q.card.exampleTranslation,
            fullSentence: q.card.example,
          ),
        )
        .toList();
  }

  Future<void> _startConfiguredQuiz() async {
    setState(() {
      _buildingQuiz = true;
      _setupNotice = null;
    });

    final isAr = ref.read(uiArabicProvider);
    final rng = Random(DateTime.now().millisecondsSinceEpoch);
    final linguaDb = ref.read(linguaDatabaseProvider);

    DatabaseHelper? dictDb;
    try {
      dictDb = await DatabaseHelper.openAssetDatabase();
    } catch (_) {}

    try {
      if (_mode == QuizMode.cloze && dictDb != null) {
        final cefr = switch (_source) {
          QuizSource.oxfordA1 => 'A1',
          QuizSource.oxfordA2 => 'A2',
          QuizSource.oxfordB1 => 'B1',
          QuizSource.oxfordB2 => 'B2',
          _ => null,
        };
        final candidates = dictDb.getClozeCandidates(
          cefrLevel: cefr,
          limit: 60,
        );
        final built = <SmartQuizQuestion>[];
        for (final c in candidates) {
          if (built.length >= 6) break;
          final masked = DatabaseHelper.maskWordInSentence(
            c.example.sentence,
            c.entry.headword,
            forms: c.forms,
          );
          if (masked == null) continue;
          final distractors = dictDb.getRandomDistractorHeadwords(
            exclude: masked.matchedForm,
            languageCode: 'en',
            count: 3,
          );
          if (distractors.length < 3) continue;
          final opts = <String>[masked.matchedForm, ...distractors]
            ..shuffle(rng);
          built.add(
            SmartQuizQuestion(
              mode: QuizMode.cloze,
              promptTitle: masked.masked,
              term: masked.matchedForm,
              pronunciation: c.entry.ipaUs,
              languageCode: 'en',
              options: opts,
              correctIndex: opts.indexOf(masked.matchedForm),
              sentenceHint: c.example.translation,
              fullSentence: c.example.sentence,
            ),
          );
        }
        if (built.isNotEmpty) {
          _questions = built;
        } else {
          _questions = _buildFromCards(widget.cards, QuizMode.mcq);
          _setupNotice = isAr
              ? 'تعذر بناء أسئلة الفراغ حالياً، تم التبديل للاختيار من متعدد.'
              : 'Fell back to MCQ.';
        }
      } else {
        List<VocabCard> pool;
        switch (_source) {
          case QuizSource.savedCards:
            pool = linguaDb.getCards().where((c) => c.isCustom).toList();
            if (pool.length < 4 && dictDb != null) {
              _setupNotice = isAr
                  ? 'عدد كلماتك المحفوظة أقل من 4؛ تم إكمال الأسئلة من Oxford A1.'
                  : 'Topped up from Oxford A1.';
              final ox = dictDb.getOxfordEntries(cefrLevel: 'A1', limit: 12);
              for (final e in ox) {
                if (pool.length >= 8) break;
                pool.add(
                  VocabCard(
                    id: 'ox_${e.id}',
                    language: TargetLanguage.english,
                    category: LessonCategory.vocabulary,
                    term: e.headword,
                    translationAr: e.arabicSummary,
                    pronunciation: e.ipaUs,
                    example: '',
                  ),
                );
              }
            }
          case QuizSource.oxfordA1:
          case QuizSource.oxfordA2:
          case QuizSource.oxfordB1:
          case QuizSource.oxfordB2:
            final lv = switch (_source) {
              QuizSource.oxfordA1 => 'A1',
              QuizSource.oxfordA2 => 'A2',
              QuizSource.oxfordB1 => 'B1',
              _ => 'B2',
            };
            pool = dictDb == null
                ? widget.cards
                : (dictDb.getOxfordEntries(cefrLevel: lv, limit: 80)
                        ..shuffle(rng))
                      .take(16)
                      .map(
                        (e) => VocabCard(
                          id: 'ox_${e.id}',
                          language: TargetLanguage.english,
                          category: LessonCategory.vocabulary,
                          term: e.headword,
                          translationAr: e.arabicSummary,
                          pronunciation: e.ipaUs,
                          example: '',
                        ),
                      )
                      .toList();
          case QuizSource.current:
            pool = widget.cards;
        }
        _questions = _buildFromCards(pool, _mode);
      }
    } finally {
      dictDb?.close();
    }

    if (!mounted) return;
    setState(() {
      _buildingQuiz = false;
      _inSetup = false;
      _qIndex = 0;
      _score = 0;
      _pickedIndex = null;
      _showHint = false;
      _finished = false;
    });

    if (_questions.isNotEmpty && _questions.first.mode == QuizMode.listening) {
      _tts.speak(
        _questions.first.term,
        languageCode: _questions.first.languageCode,
        accent: 'us',
      );
    }
  }

  void _pick(int idx) {
    if (_pickedIndex != null) return;
    final correct = idx == _questions[_qIndex].correctIndex;
    setState(() {
      _pickedIndex = idx;
      if (correct) _score++;
    });
  }

  void _next() {
    if (_qIndex + 1 < _questions.length) {
      final nextIdx = _qIndex + 1;
      setState(() {
        _qIndex = nextIdx;
        _pickedIndex = null;
        _showHint = false;
      });
      final nextQ = _questions[nextIdx];
      if (nextQ.mode == QuizMode.listening) {
        _tts.speak(nextQ.term, languageCode: nextQ.languageCode, accent: 'us');
      }
    } else {
      final modeLabel = switch (_mode) {
        QuizMode.listening => 'listening',
        QuizMode.cloze => 'cloze',
        QuizMode.mcq => widget.categoryId,
      };
      ref
          .read(linguaDatabaseProvider)
          .saveQuizResult(
            language: widget.language,
            categoryId: modeLabel,
            score: _score,
            total: _questions.length,
          );
      ref.read(dataRevisionProvider.notifier).state++;
      setState(() => _finished = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAr = ref.watch(uiArabicProvider);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    if (_inSetup) {
      return Directionality(
        textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
        child: Scaffold(
          appBar: AppBar(title: Text(widget.title)),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text(
                  isAr ? 'مصدر الكلمات' : 'Question Source',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      selected: _source == QuizSource.current,
                      label: Text(isAr ? 'الدرس الحالي' : 'Current Lesson'),
                      onSelected: (_) =>
                          setState(() => _source = QuizSource.current),
                    ),
                    ChoiceChip(
                      selected: _source == QuizSource.savedCards,
                      label: Text(isAr ? 'كلماتي المحفوظة' : 'Saved Words'),
                      onSelected: (_) =>
                          setState(() => _source = QuizSource.savedCards),
                    ),
                    ChoiceChip(
                      selected: _source == QuizSource.oxfordA1,
                      label: const Text('Oxford A1'),
                      onSelected: (_) =>
                          setState(() => _source = QuizSource.oxfordA1),
                    ),
                    ChoiceChip(
                      selected: _source == QuizSource.oxfordA2,
                      label: const Text('Oxford A2'),
                      onSelected: (_) =>
                          setState(() => _source = QuizSource.oxfordA2),
                    ),
                    ChoiceChip(
                      selected: _source == QuizSource.oxfordB1,
                      label: const Text('Oxford B1'),
                      onSelected: (_) =>
                          setState(() => _source = QuizSource.oxfordB1),
                    ),
                    ChoiceChip(
                      selected: _source == QuizSource.oxfordB2,
                      label: const Text('Oxford B2'),
                      onSelected: (_) =>
                          setState(() => _source = QuizSource.oxfordB2),
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                Text(
                  isAr ? 'نوع الاختبار' : 'Quiz Mode',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      avatar: const Icon(Icons.quiz_rounded, size: 18),
                      selected: _mode == QuizMode.mcq,
                      label: Text(isAr ? 'اختيار من متعدد' : 'MCQ'),
                      onSelected: (_) => setState(() => _mode = QuizMode.mcq),
                    ),
                    ChoiceChip(
                      avatar: const Icon(Icons.headphones_rounded, size: 18),
                      selected: _mode == QuizMode.listening,
                      label: Text(isAr ? 'اختبار الاستماع' : 'Listening'),
                      onSelected: (_) =>
                          setState(() => _mode = QuizMode.listening),
                    ),
                    ChoiceChip(
                      avatar: const Icon(Icons.short_text_rounded, size: 18),
                      selected: _mode == QuizMode.cloze,
                      label: Text(
                        isAr ? 'أكمل الفراغ (Tatoeba)' : 'Cloze (Tatoeba)',
                      ),
                      onSelected: (_) => setState(() => _mode = QuizMode.cloze),
                    ),
                  ],
                ),
                const SizedBox(height: 28),
                FilledButton.icon(
                  key: const Key('quiz_start_configured_btn'),
                  onPressed: _buildingQuiz ? null : _startConfiguredQuiz,
                  icon: _buildingQuiz
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.play_arrow_rounded),
                  label: Text(
                    isAr ? 'ابدأ الاختبار' : 'Start Quiz',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (_questions.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: Center(
          child: Text(isAr ? 'لا توجد أسئلة كافية بعد.' : 'Not enough cards.'),
        ),
      );
    }

    if (_finished) {
      final pct = ((_score / _questions.length) * 100).round();
      final xpEarned = _score * 10 + 20;
      return Scaffold(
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
                    Icon(
                      pct >= 70
                          ? Icons.emoji_events_rounded
                          : Icons.school_rounded,
                      size: 58,
                      color: const Color(0xFFD99026),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      isAr ? 'انتهى الاختبار!' : 'Quiz Complete!',
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '$_score / ${_questions.length} ($pct%)',
                      key: const Key('quiz_final_score'),
                      style: theme.textTheme.displaySmall?.copyWith(
                        color: cs.primary,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '+$xpEarned XP',
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: const Color(0xFF2A9D8F),
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.check_rounded),
                      label: Text(isAr ? 'العودة' : 'Done'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    final q = _questions[_qIndex];
    final answered = _pickedIndex != null;
    return Directionality(
      textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.title),
          actions: [
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text('${_qIndex + 1} / ${_questions.length}'),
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
                if (_setupNotice != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      _setupNotice!,
                      style: TextStyle(
                        color: cs.secondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: (_qIndex + 1) / _questions.length,
                    minHeight: 7,
                  ),
                ),
                const SizedBox(height: 18),
                Expanded(
                  child: PageTransitionSwitcher(
                    duration: const Duration(milliseconds: 300),
                    transitionBuilder: (child, primary, secondary) =>
                        SharedAxisTransition(
                          animation: primary,
                          secondaryAnimation: secondary,
                          transitionType: SharedAxisTransitionType.horizontal,
                          fillColor: Colors.transparent,
                          child: child,
                        ),
                    child: SingleChildScrollView(
                      key: ValueKey<int>(_qIndex),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(20),
                              child: Column(
                                children: [
                                  Text(
                                    switch (q.mode) {
                                      QuizMode.listening =>
                                        isAr
                                            ? 'استمع واختر المعنى الصحيح'
                                            : 'Listen and choose the meaning',
                                      QuizMode.cloze =>
                                        isAr
                                            ? 'أكمل الفراغ بالكلمة المناسبة'
                                            : 'Fill in the blank',
                                      QuizMode.mcq =>
                                        isAr
                                            ? 'ما معنى هذه العبارة؟'
                                            : 'What does this mean?',
                                    },
                                    style: theme.textTheme.labelLarge?.copyWith(
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  if (q.mode == QuizMode.listening && !answered)
                                    Icon(
                                      Icons.headphones_rounded,
                                      size: 48,
                                      color: cs.primary,
                                    )
                                  else
                                    Directionality(
                                      textDirection: TextDirection.ltr,
                                      child: Text(
                                        q.mode == QuizMode.listening
                                            ? q.term
                                            : q.promptTitle,
                                        textAlign: TextAlign.center,
                                        style:
                                            (q.mode == QuizMode.cloze
                                                    ? theme.textTheme.titleLarge
                                                    : theme
                                                          .textTheme
                                                          .headlineSmall)
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w900,
                                                ),
                                      ),
                                    ),
                                  if (q.mode == QuizMode.listening &&
                                      answered &&
                                      q.pronunciation.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 4),
                                      child: Directionality(
                                        textDirection: TextDirection.ltr,
                                        child: Text(
                                          q.pronunciation,
                                          style: TextStyle(color: cs.primary),
                                        ),
                                      ),
                                    ),
                                  const SizedBox(height: 12),
                                  Wrap(
                                    spacing: 8,
                                    alignment: WrapAlignment.center,
                                    children: [
                                      TextButton.icon(
                                        onPressed: () => _tts.speak(
                                          q.mode == QuizMode.cloze && answered
                                              ? q.fullSentence
                                              : q.term,
                                          languageCode: q.languageCode,
                                          accent: 'us',
                                          slow: false,
                                        ),
                                        icon: const Icon(
                                          Icons.volume_up_rounded,
                                        ),
                                        label: Text(
                                          q.mode == QuizMode.cloze && answered
                                              ? (isAr
                                                    ? 'استمع للجملة'
                                                    : 'Play sentence')
                                              : (isAr
                                                    ? 'استمع للنطق'
                                                    : 'Listen'),
                                        ),
                                      ),
                                      if (q.mode == QuizMode.listening)
                                        TextButton.icon(
                                          onPressed: () => _tts.speak(
                                            q.term,
                                            languageCode: q.languageCode,
                                            accent: 'us',
                                            slow: true,
                                          ),
                                          icon: const Icon(
                                            Icons.slow_motion_video_rounded,
                                          ),
                                          label: const Text('0.5x'),
                                        ),
                                    ],
                                  ),
                                  if (q.mode == QuizMode.cloze &&
                                      q.sentenceHint.isNotEmpty) ...[
                                    if (_showHint || answered)
                                      Padding(
                                        padding: const EdgeInsets.only(top: 8),
                                        child: Text(
                                          q.sentenceHint,
                                          textAlign: TextAlign.center,
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                                color: cs.onSurfaceVariant,
                                              ),
                                        ),
                                      )
                                    else
                                      TextButton(
                                        onPressed: () =>
                                            setState(() => _showHint = true),
                                        child: Text(
                                          isAr
                                              ? 'إظهار ترجمة الجملة كتلميح'
                                              : 'Show translation hint',
                                        ),
                                      ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          ...List.generate(q.options.length, (i) {
                            final picked = _pickedIndex != null;
                            final isCorrect = i == q.correctIndex;
                            final isSelected = i == _pickedIndex;
                            Color? bg;
                            if (picked && isCorrect) {
                              bg = const Color(
                                0xFF2A9D8F,
                              ).withValues(alpha: 0.18);
                            } else if (picked && isSelected && !isCorrect) {
                              bg = const Color(
                                0xFFC64545,
                              ).withValues(alpha: 0.18);
                            }
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: Material(
                                color: bg ?? theme.cardTheme.color,
                                borderRadius: BorderRadius.circular(14),
                                child: InkWell(
                                  key: Key('quiz_option_$i'),
                                  borderRadius: BorderRadius.circular(14),
                                  onTap: () => _pick(i),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 14,
                                    ),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: picked && isCorrect
                                            ? const Color(0xFF2A9D8F)
                                            : (picked && isSelected
                                                  ? const Color(0xFFC64545)
                                                  : cs.outlineVariant),
                                      ),
                                    ),
                                    child: Text(
                                      q.options[i],
                                      style: theme.textTheme.titleMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }),
                          const SizedBox(height: 8),
                        ],
                      ),
                    ),
                  ),
                ),
                FilledButton(
                  key: const Key('quiz_next_btn'),
                  onPressed: _pickedIndex == null ? null : _next,
                  child: Text(
                    _qIndex + 1 < _questions.length
                        ? (isAr ? 'السؤال التالي' : 'Next Question')
                        : (isAr ? 'عرض النتيجة' : 'See Result'),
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
