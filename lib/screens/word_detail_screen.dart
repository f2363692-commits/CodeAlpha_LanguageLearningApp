import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:linguaflow/database/database_helper.dart';
import 'package:linguaflow/features/learning/domain/models.dart';
import 'package:linguaflow/features/learning/presentation/lingua_providers.dart';
import 'package:linguaflow/services/tts_service.dart';

/// Longman + DictBox style relational word detail screen.
/// Features separate US/UK IPA pronunciation + 0.5x slow toggle, CEFR & frequency badges,
/// senses, clickable synonyms/antonyms, Tap-to-Lookup on English words,
/// and direct "Add to Flashcards" action.
class WordDetailScreen extends ConsumerStatefulWidget {
  const WordDetailScreen({
    super.key,
    required this.db,
    required this.entryId,
    this.matchedForm,
  });

  final DatabaseHelper db;
  final int entryId;
  final String? matchedForm;

  @override
  ConsumerState<WordDetailScreen> createState() => _WordDetailScreenState();
}

class _WordDetailScreenState extends ConsumerState<WordDetailScreen> {
  final TtsService _tts = TtsService();
  EntryDetail? _detail;
  bool _slowMode = false;
  bool _addedToCards = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final detail = widget.db.getEntryDetail(widget.entryId);
    final inDeck = detail == null
        ? false
        : ref
              .read(linguaDatabaseProvider)
              .isWordInReviewDeck(
                detail.summary.languageCode,
                detail.summary.headword,
              );
    setState(() {
      _detail = detail;
      _addedToCards = inDeck;
    });
  }

  @override
  void dispose() {
    _tts.stop();
    super.dispose();
  }

  Color _cefrColor(String cefr) {
    return switch (cefr) {
      'A1' => const Color(0xFF2A9D8F),
      'A2' => const Color(0xFF3D8C6F),
      'B1' => const Color(0xFF4A6FA5),
      'B2' => const Color(0xFF6B5B95),
      'C1' => const Color(0xFF9C516A),
      'Top 3000' => const Color(0xFFD99026),
      _ => const Color(0xFF6C6A64),
    };
  }

  void _openWordByQuery(String word) {
    final clean = word.replaceAll(RegExp(r"[^a-zA-Z'-]"), '').trim();
    if (clean.isEmpty) return;
    final hits = widget.db.searchSmart(clean, languageCode: 'en', limit: 3);
    if (hits.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('لا توجد نتيجة محلية للكلمة: $clean')),
      );
      return;
    }
    final top = hits.first;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final cs = theme.colorScheme;
        return Directionality(
          textDirection: TextDirection.rtl,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Directionality(
                        textDirection: TextDirection.ltr,
                        child: Text(
                          top.headword,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => _tts.speak(
                        top.headword,
                        languageCode: top.languageCode,
                        accent: 'us',
                        slow: _slowMode,
                      ),
                      icon: Icon(Icons.volume_up_rounded, color: cs.primary),
                    ),
                  ],
                ),
                if (top.ipaUs.isNotEmpty)
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(
                      top.ipaUs,
                      style: TextStyle(color: cs.primary, fontSize: 13),
                    ),
                  ),
                const SizedBox(height: 8),
                Text(
                  top.arabicSummary,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF10B981),
                  ),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => WordDetailScreen(
                            db: widget.db,
                            entryId: top.id,
                            matchedForm: top.matchedForm,
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: const Text('فتح التفاصيل الكاملة'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Renders English text with DictBox-style Tap-to-Lookup on individual words.
  Widget _buildTappableEnglishText(String text, TextStyle? baseStyle) {
    final tokens = text.split(' ');
    final spans = <InlineSpan>[];
    for (var i = 0; i < tokens.length; i++) {
      final token = tokens[i];
      spans.add(
        TextSpan(
          text: i < tokens.length - 1 ? '$token ' : token,
          style: baseStyle,
          recognizer: TapGestureRecognizer()
            ..onTap = () => _openWordByQuery(token),
        ),
      );
    }
    return Directionality(
      textDirection: TextDirection.ltr,
      child: RichText(text: TextSpan(children: spans)),
    );
  }

  void _addToFlashcards(EntryDetail detail) {
    final s = detail.summary;
    final linguaDb = ref.read(linguaDatabaseProvider);
    final bestEx = detail.examples.isNotEmpty ? detail.examples.first : null;
    final pron = s.ipaUs.isNotEmpty ? s.ipaUs : s.ipaUk;
    final added = linguaDb.upsertCardFromDictionary(
      languageCode: s.languageCode,
      headword: s.headword,
      translationAr: s.arabicSummary,
      ipa: pron,
      example: bestEx?.sentence ?? '',
      exampleTranslation: bestEx?.translation ?? '',
      category: LessonCategory.vocabulary,
    );
    ref.read(dataRevisionProvider.notifier).state++;
    setState(() => _addedToCards = true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          added
              ? 'تمت إضافة «${s.headword}» إلى جدول المراجعة ✓'
              : 'الكلمة «${s.headword}» موجودة مسبقاً في جدول المراجعة ✓',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isAr = ref.watch(uiArabicProvider);
    final detail = _detail;
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    if (detail == null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: Text(isAr ? 'لم يتم العثور على الكلمة.' : 'Entry not found.'),
        ),
      );
    }

    final s = detail.summary;
    final cefrColor = _cefrColor(s.cefrLevel);

    return Directionality(
      textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(
          title: Text(isAr ? 'تفاصيل الكلمة' : 'Word Details'),
          actions: [
            IconButton(
              tooltip: isAr ? 'المفضلة' : 'Favorite',
              onPressed: () {
                widget.db.toggleFavorite(s.id, !s.isFavorite);
                _load();
              },
              icon: Icon(
                s.isFavorite ? Icons.star_rounded : Icons.star_outline_rounded,
                color: s.isFavorite ? const Color(0xFFF59E0B) : null,
              ),
            ),
            IconButton(
              tooltip: isAr ? 'تم تعلمها' : 'Mark learned',
              onPressed: () {
                widget.db.setLearned(s.id, !s.isLearned);
                _load();
              },
              icon: Icon(
                s.isLearned
                    ? Icons.check_circle_rounded
                    : Icons.check_circle_outline_rounded,
                color: s.isLearned ? const Color(0xFF10B981) : null,
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 96),
            children: [
              // Matched inflection banner
              if (widget.matchedForm != null &&
                  widget.matchedForm!.toLowerCase() !=
                      s.headword.toLowerCase()) ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  margin: const EdgeInsets.only(bottom: 10),
                  decoration: BoxDecoration(
                    color: cs.secondaryContainer.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        size: 18,
                        color: cs.secondary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          isAr
                              ? '«${widget.matchedForm}» تصريف من الكلمة الأساسية: ${s.headword}'
                              : '"${widget.matchedForm}" is a form of: ${s.headword}',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // Header Card (Longman style)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (s.cefrLevel.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: cefrColor.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(999),
                                border: Border.all(
                                  color: cefrColor.withValues(alpha: 0.5),
                                ),
                              ),
                              child: Text(
                                s.cefrLevel,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: cefrColor,
                                ),
                              ),
                            ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: s.partOfSpeech == 'phrasal verb'
                                  ? const Color(
                                      0xFF7C3AED,
                                    ).withValues(alpha: 0.16)
                                  : cs.primaryContainer,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              s.partOfSpeech == 'phrasal verb'
                                  ? 'Phrasal Verb'
                                  : '${s.languageCode.toUpperCase()} · ${s.partOfSpeech}',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: s.partOfSpeech == 'phrasal verb'
                                    ? const Color(0xFF7C3AED)
                                    : null,
                              ),
                            ),
                          ),
                          if (s.frequencyRank < 999999)
                            Text(
                              isAr
                                  ? 'الترتيب #${s.frequencyRank}'
                                  : 'Rank #${s.frequencyRank}',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: cs.onSurfaceVariant,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Hero(
                        tag: 'word_headword_${s.id}',
                        child: Material(
                          type: MaterialType.transparency,
                          child: Directionality(
                            textDirection: TextDirection.ltr,
                            child: Text(
                              s.headword,
                              style: theme.textTheme.headlineMedium?.copyWith(
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      // US / UK Pronunciation chips + 0.5x slow toggle
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          ActionChip(
                            avatar: const Icon(
                              Icons.volume_up_rounded,
                              size: 17,
                            ),
                            label: Directionality(
                              textDirection: TextDirection.ltr,
                              child: Text(
                                s.ipaUs.isNotEmpty
                                    ? 'US  ${s.ipaUs}'
                                    : (s.languageCode == 'es' ? 'ES' : 'US'),
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            onPressed: () => _tts.speak(
                              s.headword,
                              languageCode: s.languageCode,
                              accent: 'us',
                              slow: _slowMode,
                            ),
                          ),
                          if (s.languageCode == 'en')
                            ActionChip(
                              avatar: const Icon(
                                Icons.volume_up_outlined,
                                size: 17,
                              ),
                              label: Directionality(
                                textDirection: TextDirection.ltr,
                                child: Text(
                                  s.ipaUk.isNotEmpty ? 'UK  ${s.ipaUk}' : 'UK',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              onPressed: () => _tts.speak(
                                s.headword,
                                languageCode: s.languageCode,
                                accent: 'uk',
                                slow: _slowMode,
                              ),
                            ),
                          FilterChip(
                            selected: _slowMode,
                            label: const Text(
                              '0.5x',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            onSelected: (v) => setState(() => _slowMode = v),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Main Arabic Translation Card
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isAr ? 'الترجمة الأساسية' : 'Arabic Meaning',
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: cs.onSurfaceVariant,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        s.arabicSummary,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: const Color(0xFF2A9D8F),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Word Forms strip
              if (detail.wordForms.isNotEmpty) ...[
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isAr ? 'تصريفات الكلمة' : 'Word Forms',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: cs.onSurfaceVariant,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Directionality(
                          textDirection: TextDirection.ltr,
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: detail.wordForms
                                .map(
                                  (f) => Chip(
                                    label: Text(
                                      f,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ),
                                )
                                .toList(growable: false),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],

              // Related Phrasal Verbs section (e.g. give -> give up, give in, ...)
              if (detail.phrasalVerbs.isNotEmpty) ...[
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.call_split_rounded,
                              size: 17,
                              color: Color(0xFF7C3AED),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              isAr
                                  ? 'أفعال مركّبة مرتبطة (Phrasal Verbs)'
                                  : 'Related Phrasal Verbs',
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: const Color(0xFF7C3AED),
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Directionality(
                          textDirection: TextDirection.ltr,
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: detail.phrasalVerbs
                                .map(
                                  (pv) => ActionChip(
                                    label: Text(
                                      pv.headword,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                    onPressed: () {
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute<void>(
                                          builder: (_) => WordDetailScreen(
                                            db: widget.db,
                                            entryId: pv.id,
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                )
                                .toList(growable: false),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],

              // Detailed Senses (with DictBox Tap-to-Lookup)
              if (detail.senses.isNotEmpty) ...[
                const SizedBox(height: 14),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    isAr
                        ? 'المعاني والتعريفات (اضغط على أي كلمة إنجليزية للترجمة)'
                        : 'Senses & Definitions (Tap any word)',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                ...detail.senses.asMap().entries.map((kv) {
                  final idx = kv.key + 1;
                  final sense = kv.value;
                  return Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              CircleAvatar(
                                radius: 11,
                                backgroundColor: cs.primaryContainer,
                                child: Text(
                                  '$idx',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: cs.primary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (sense.source == 'simple_wikt' ||
                                        sense.source == 'oewn_2026') ...[
                                      Container(
                                        margin: const EdgeInsets.only(
                                          bottom: 4,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 1.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: sense.source == 'simple_wikt'
                                              ? const Color(
                                                  0xFF0EA5E9,
                                                ).withValues(alpha: 0.14)
                                              : const Color(
                                                  0xFF6366F1,
                                                ).withValues(alpha: 0.14),
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
                                        ),
                                        child: Text(
                                          sense.source == 'simple_wikt'
                                              ? 'Simple'
                                              : 'WordNet',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w800,
                                            color: sense.source == 'simple_wikt'
                                                ? const Color(0xFF0284C7)
                                                : const Color(0xFF4F46E5),
                                          ),
                                        ),
                                      ),
                                    ],
                                    if (sense.arTranslation.isNotEmpty)
                                      Text(
                                        sense.arTranslation,
                                        style: theme.textTheme.bodyLarge
                                            ?.copyWith(
                                              fontWeight: FontWeight.w800,
                                            ),
                                      ),
                                    if (sense.enDefinition.isNotEmpty) ...[
                                      const SizedBox(height: 4),
                                      _buildTappableEnglishText(
                                        sense.enDefinition,
                                        theme.textTheme.bodyMedium?.copyWith(
                                          color: cs.onSurfaceVariant,
                                          height: 1.4,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if (sense.synonyms.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  isAr ? 'مرادفات:' : 'Syn:',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF10B981),
                                  ),
                                ),
                                ...sense.synonyms.map(
                                  (syn) => ActionChip(
                                    label: Text(
                                      syn,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                    onPressed: () => _openWordByQuery(syn),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          if (sense.antonyms.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  isAr ? 'أضداد:' : 'Ant:',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFFEF4444),
                                  ),
                                ),
                                ...sense.antonyms.map(
                                  (ant) => ActionChip(
                                    label: Text(
                                      ant,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                    onPressed: () => _openWordByQuery(ant),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                }),
              ],

              // Contextual Examples
              if (detail.examples.isNotEmpty) ...[
                const SizedBox(height: 14),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    isAr ? 'أمثلة في السياق' : 'Contextual Examples',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                ...detail.examples.map(
                  (ex) => Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _buildTappableEnglishText(
                                  ex.sentence,
                                  theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    height: 1.45,
                                  ),
                                ),
                                if (ex.translation.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    ex.translation,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: cs.onSurfaceVariant,
                                      height: 1.4,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => _tts.speak(
                              ex.sentence,
                              languageCode: s.languageCode,
                              accent: 'us',
                              slow: _slowMode,
                            ),
                            icon: Icon(
                              Icons.volume_up_rounded,
                              color: cs.primary,
                              size: 20,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: FilledButton.icon(
              onPressed: _addedToCards ? null : () => _addToFlashcards(detail),
              icon: Icon(
                _addedToCards ? Icons.check_rounded : Icons.style_rounded,
              ),
              label: Text(
                _addedToCards
                    ? (isAr ? 'في جدول المراجعة ✓' : 'In Review Deck ✓')
                    : (isAr ? 'أضف لبطاقات المراجعة' : 'Add to Review Deck'),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
