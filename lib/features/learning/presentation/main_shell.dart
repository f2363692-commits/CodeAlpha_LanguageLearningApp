import 'package:animations/animations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:linguaflow/features/learning/domain/models.dart';
import 'package:linguaflow/features/learning/presentation/flashcards_screen.dart';
import 'package:linguaflow/features/learning/presentation/lingua_providers.dart';
import 'package:linguaflow/features/learning/presentation/quiz_screen.dart';
import 'package:linguaflow/screens/dictionary_search_screen.dart';
import 'package:linguaflow/screens/oxford_screen.dart';

class MainShell extends ConsumerStatefulWidget {
  const MainShell({super.key});

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell> {
  int _tab = 0;
  bool _tabReverse = false;
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _showAddCardSheet(BuildContext context, bool isAr) async {
    final termCtrl = TextEditingController();
    final transCtrl = TextEditingController();
    final pronCtrl = TextEditingController();
    final exCtrl = TextEditingController();
    var selectedCat = LessonCategory.vocabulary;
    final lang = ref.read(targetLanguageProvider);

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              12,
              20,
              MediaQuery.viewInsetsOf(ctx).bottom + 20,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    isAr ? 'إضافة كلمة أو عبارة جديدة' : 'Add New Word/Phrase',
                    style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('add_word_term'),
                    controller: termCtrl,
                    decoration: InputDecoration(
                      labelText: isAr
                          ? 'الكلمة أو الجملة (${lang.label(isArabic: true)})'
                          : 'Word / Phrase',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    key: const Key('add_word_translation'),
                    controller: transCtrl,
                    decoration: InputDecoration(
                      labelText: isAr ? 'الترجمة بالعربية' : 'Translation',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: pronCtrl,
                    decoration: InputDecoration(
                      labelText: isAr
                          ? 'طريقة النطق (اختياري)'
                          : 'Pronunciation (optional)',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: exCtrl,
                    decoration: InputDecoration(
                      labelText: isAr
                          ? 'مثال في جملة (اختياري)'
                          : 'Example sentence (optional)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: LessonCategory.values.map((c) {
                      return ChoiceChip(
                        label: Text(c.title(isArabic: isAr)),
                        selected: selectedCat == c,
                        onSelected: (_) => setModalState(() => selectedCat = c),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    key: const Key('save_custom_word_btn'),
                    onPressed: () {
                      if (termCtrl.text.trim().isEmpty ||
                          transCtrl.text.trim().isEmpty) {
                        return;
                      }
                      Navigator.of(ctx).pop(true);
                    },
                    icon: const Icon(Icons.save_rounded),
                    label: Text(isAr ? 'حفظ البطاقة' : 'Save Card'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (saved == true) {
      ref
          .read(linguaDatabaseProvider)
          .addCustomCard(
            language: lang,
            category: selectedCat,
            term: termCtrl.text,
            translationAr: transCtrl.text,
            pronunciation: pronCtrl.text,
            example: exCtrl.text,
          );
      ref.read(dataRevisionProvider.notifier).state++;
    }
    termCtrl.dispose();
    transCtrl.dispose();
    pronCtrl.dispose();
    exCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isAr = ref.watch(uiArabicProvider);
    final lang = ref.watch(targetLanguageProvider);
    final cards = ref.watch(activeCardsProvider);
    final stats = ref.watch(learningStatsProvider);
    final history = ref.watch(quizHistoryProvider);
    ref.watch(dataRevisionProvider);
    final reviewStats = ref.read(linguaDatabaseProvider).getReviewStats();
    final themeMode = ref.watch(themeModeProvider);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Directionality(
      textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        floatingActionButton: _tab == 1
            ? FloatingActionButton.extended(
                key: const Key('fab_add_word'),
                onPressed: () => _showAddCardSheet(context, isAr),
                icon: const Icon(Icons.add_rounded),
                label: Text(isAr ? 'كلمة جديدة' : 'Add Word'),
              )
            : null,
        body: SafeArea(
          child: PageTransitionSwitcher(
            duration: const Duration(milliseconds: 300),
            reverse: _tabReverse,
            transitionBuilder: (child, primary, secondary) =>
                SharedAxisTransition(
                  animation: primary,
                  secondaryAnimation: secondary,
                  transitionType: SharedAxisTransitionType.horizontal,
                  fillColor: Colors.transparent,
                  child: child,
                ),
            child: KeyedSubtree(
              key: ValueKey<int>(_tab),
              child: IndexedStack(
                index: _tab,
                children: [
                  // TAB 0: HOME & DAILY LESSONS
                  ListView(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'LinguaFlow',
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    color: cs.primary,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  isAr
                                      ? 'تعلّم بذكاء كل يوم'
                                      : 'Learn Every Day',
                                  style: theme.textTheme.headlineSmall
                                      ?.copyWith(fontWeight: FontWeight.w900),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: isAr
                                ? 'تبديل اللغة'
                                : 'Switch UI Language',
                            onPressed: () async {
                              final next = !isAr;
                              ref.read(uiArabicProvider.notifier).state = next;
                              await ref
                                  .read(sharedPrefsProvider)
                                  .setBool('lingua.ui_ar', next);
                            },
                            icon: const Icon(Icons.translate_rounded),
                          ),
                          IconButton(
                            tooltip: isAr ? 'تبديل المظهر' : 'Theme',
                            onPressed: () async {
                              final next = themeMode == ThemeMode.dark
                                  ? ThemeMode.light
                                  : ThemeMode.dark;
                              ref.read(themeModeProvider.notifier).state = next;
                              await ref
                                  .read(sharedPrefsProvider)
                                  .setString('lingua.theme', next.name);
                            },
                            icon: Icon(
                              themeMode == ThemeMode.dark
                                  ? Icons.light_mode_rounded
                                  : Icons.dark_mode_rounded,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // SM-2 Daily Spaced Repetition Card
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(9),
                                    decoration: BoxDecoration(
                                      color: cs.primary.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Icon(
                                      Icons.psychology_rounded,
                                      color: cs.primary,
                                      size: 22,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          isAr
                                              ? 'المراجعة اليومية (SM-2)'
                                              : 'Daily Review (SM-2)',
                                          style: theme.textTheme.titleSmall
                                              ?.copyWith(
                                                fontWeight: FontWeight.w900,
                                              ),
                                        ),
                                        Text(
                                          isAr
                                              ? 'مستحقة الآن: ${reviewStats.dueCount} · قيد التعلّم: ${reviewStats.learningCount} · مُتقَنة: ${reviewStats.masteredCount}'
                                              : 'Due: ${reviewStats.dueCount} · Learning: ${reviewStats.learningCount} · Mastered: ${reviewStats.masteredCount}',
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(
                                                color: cs.onSurfaceVariant,
                                                fontWeight: FontWeight.w600,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              FilledButton.icon(
                                key: const Key('home_start_sm2_review_btn'),
                                onPressed: reviewStats.dueCount == 0
                                    ? null
                                    : () {
                                        final due = ref
                                            .read(linguaDatabaseProvider)
                                            .getDueCards(limit: 30);
                                        Navigator.of(context).push(
                                          MaterialPageRoute<void>(
                                            builder: (_) => FlashcardsScreen(
                                              title: isAr
                                                  ? 'المراجعة اليومية (SM-2)'
                                                  : 'Daily SM-2 Review',
                                              cards: due,
                                              sm2ReviewMode: true,
                                            ),
                                          ),
                                        );
                                      },
                                icon: const Icon(
                                  Icons.play_circle_rounded,
                                  size: 19,
                                ),
                                label: Text(
                                  reviewStats.dueCount == 0
                                      ? (isAr
                                            ? 'أنهيت مراجعات اليوم ✓'
                                            : 'All caught up ✓')
                                      : (isAr
                                            ? 'ابدأ المراجعة الآن (${reviewStats.dueCount})'
                                            : 'Start Review (${reviewStats.dueCount})'),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),

                      // Instant SQLite FTS5 Dictionary Search Shortcut (OpenContainer morph)
                      OpenContainer<void>(
                        transitionDuration: const Duration(milliseconds: 380),
                        transitionType: ContainerTransitionType.fadeThrough,
                        closedElevation: 0,
                        openElevation: 0,
                        closedColor: theme.cardTheme.color ?? cs.surface,
                        openColor: theme.scaffoldBackgroundColor,
                        middleColor: theme.scaffoldBackgroundColor,
                        closedShape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: BorderSide(color: cs.outlineVariant),
                        ),
                        openBuilder: (_, _) => const DictionarySearchScreen(),
                        closedBuilder: (_, openContainer) => ListTile(
                          key: const Key('home_open_fts_dictionary'),
                          leading: Icon(
                            Icons.search_rounded,
                            color: cs.primary,
                          ),
                          title: Text(
                            isAr
                                ? 'ابحث في القاموس الفوري (FTS5)'
                                : 'Search Instant Dictionary (FTS5)',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          trailing: const Icon(
                            Icons.cloud_download_outlined,
                            size: 19,
                          ),
                          onTap: openContainer,
                        ),
                      ),
                      const SizedBox(height: 8),

                      // Dedicated Oxford 3000 / 5000 Shortcut (OpenContainer morph)
                      OpenContainer<void>(
                        transitionDuration: const Duration(milliseconds: 380),
                        transitionType: ContainerTransitionType.fadeThrough,
                        closedElevation: 0,
                        openElevation: 0,
                        closedColor: theme.cardTheme.color ?? cs.surface,
                        openColor: theme.scaffoldBackgroundColor,
                        middleColor: theme.scaffoldBackgroundColor,
                        closedShape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: BorderSide(color: cs.outlineVariant),
                        ),
                        openBuilder: (_, _) => const OxfordScreen(),
                        closedBuilder: (_, openContainer) => ListTile(
                          key: const Key('home_open_oxford'),
                          leading: Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: const Color(
                                0xFF2A9D8F,
                              ).withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              Icons.school_rounded,
                              color: Color(0xFF2A9D8F),
                              size: 20,
                            ),
                          ),
                          title: Text(
                            isAr
                                ? 'مفردات Oxford 3000 / 5000'
                                : 'Oxford 3000 / 5000',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          subtitle: Text(
                            isAr
                                ? '4,914 كلمة مصنّفة حسب المستوى (A1–C1) مع تتبع التقدم'
                                : '4,914 words grouped by CEFR (A1–C1) with progress',
                            style: const TextStyle(fontSize: 12),
                          ),
                          trailing: const Icon(
                            Icons.arrow_forward_ios_rounded,
                            size: 15,
                          ),
                          onTap: openContainer,
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Target Language Picker
                      Wrap(
                        spacing: 8,
                        children: TargetLanguage.values.map((l) {
                          final sel = l == lang;
                          return ChoiceChip(
                            key: Key('lang_chip_${l.code}'),
                            selected: sel,
                            label: Text('${l.flag} ${l.label(isArabic: isAr)}'),
                            onSelected: (_) async {
                              ref.read(targetLanguageProvider.notifier).state =
                                  l;
                              await ref
                                  .read(sharedPrefsProvider)
                                  .setString('lingua.target_lang', l.code);
                            },
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 14),

                      // Daily Goal Hero Card (Claude + Notion warm obsidian/terracotta editorial)
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF181715), Color(0xFF3A2820)],
                            begin: AlignmentDirectional.topStart,
                            end: AlignmentDirectional.bottomEnd,
                          ),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: const Color(0xFF4A352B),
                            width: 1,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    isAr
                                        ? 'الدرس اليومي • ${lang.label(isArabic: true)}'
                                        : 'Daily Lesson • ${lang.nameEn}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 18,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.2),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    '🔥 ${stats.streakDays} · ${stats.totalXp} XP',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              isAr
                                  ? 'أتقنت ${stats.masteredCount} من ${stats.totalCards} بطاقة'
                                  : 'Mastered ${stats.masteredCount} of ${stats.totalCards} cards',
                              style: const TextStyle(color: Colors.white70),
                            ),
                            const SizedBox(height: 12),
                            FilledButton.icon(
                              key: const Key('start_daily_lesson_btn'),
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFFCC785C),
                                foregroundColor: Colors.white,
                              ),
                              onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => FlashcardsScreen(
                                    title: isAr
                                        ? 'الدرس اليومي (${lang.nameAr})'
                                        : 'Daily Lesson (${lang.nameEn})',
                                    cards: cards,
                                  ),
                                ),
                              ),
                              icon: const Icon(Icons.play_arrow_rounded),
                              label: Text(
                                isAr
                                    ? 'ابدأ البطاقات والنطق'
                                    : 'Start Flashcards',
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),

                      Text(
                        isAr ? 'التصنيفات التعليمية' : 'Categories',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 10),
                      GridView.count(
                        crossAxisCount: 2,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10,
                        childAspectRatio: 1.18,
                        children: LessonCategory.values.map((cat) {
                          final catCards = cards
                              .where((c) => c.category == cat)
                              .toList();
                          final mastered = catCards
                              .where((c) => c.mastered)
                              .length;
                          final pct = catCards.isEmpty
                              ? 0.0
                              : mastered / catCards.length;
                          return Card(
                            child: InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => FlashcardsScreen(
                                    title: cat.title(isArabic: isAr),
                                    cards: catCards,
                                  ),
                                ),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.all(8),
                                          decoration: BoxDecoration(
                                            color: cat.color.withValues(
                                              alpha: 0.14,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              11,
                                            ),
                                          ),
                                          child: Icon(
                                            cat.icon,
                                            color: cat.color,
                                            size: 21,
                                          ),
                                        ),
                                        const Spacer(),
                                        Icon(
                                          Icons.arrow_forward_ios_rounded,
                                          size: 13,
                                          color: cs.onSurfaceVariant.withValues(
                                            alpha: 0.6,
                                          ),
                                        ),
                                      ],
                                    ),
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          cat.title(isArabic: isAr),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: theme.textTheme.titleSmall
                                              ?.copyWith(
                                                fontWeight: FontWeight.w800,
                                              ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          isAr
                                              ? '${catCards.length} بطاقة · $mastered مُتقنة'
                                              : '${catCards.length} cards · $mastered done',
                                          style: theme.textTheme.labelSmall
                                              ?.copyWith(
                                                color: cs.onSurfaceVariant,
                                              ),
                                        ),
                                        const SizedBox(height: 7),
                                        ClipRRect(
                                          borderRadius: BorderRadius.circular(
                                            999,
                                          ),
                                          child: LinearProgressIndicator(
                                            value: pct,
                                            minHeight: 4.5,
                                            backgroundColor: cat.color
                                                .withValues(alpha: 0.14),
                                            valueColor:
                                                AlwaysStoppedAnimation<Color>(
                                                  cat.color,
                                                ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                  ),

                  // TAB 1: VOCABULARY LIST & CUSTOM CRUD
                  ListView(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 92),
                    children: [
                      Text(
                        isAr ? 'مكتبة الكلمات والعبارات' : 'Vocabulary Bank',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _searchCtrl,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search_rounded),
                          hintText: isAr
                              ? 'ابحث بالكلمة أو الترجمة...'
                              : 'Search words...',
                        ),
                      ),
                      const SizedBox(height: 12),
                      ...cards
                          .where((c) {
                            final q = _searchCtrl.text.trim().toLowerCase();
                            if (q.isEmpty) return true;
                            return c.term.toLowerCase().contains(q) ||
                                c.translationAr.toLowerCase().contains(q);
                          })
                          .map(
                            (c) => Card(
                              margin: const EdgeInsets.only(bottom: 8),
                              child: ListTile(
                                leading: IconButton(
                                  onPressed: () => ref
                                      .read(pronunciationProvider)
                                      .speak(c.term, c.language),
                                  icon: Icon(
                                    Icons.volume_up_rounded,
                                    color: cs.primary,
                                  ),
                                ),
                                title: Text(
                                  c.term,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                subtitle: Text(
                                  '${c.translationAr}${c.pronunciation.isNotEmpty ? " · /${c.pronunciation}/" : ""}',
                                ),
                                trailing: c.isCustom
                                    ? IconButton(
                                        icon: const Icon(
                                          Icons.delete_outline_rounded,
                                          color: Color(0xFFC64545),
                                        ),
                                        onPressed: () {
                                          ref
                                              .read(linguaDatabaseProvider)
                                              .deleteCustomCard(c.id);
                                          ref
                                              .read(
                                                dataRevisionProvider.notifier,
                                              )
                                              .state++;
                                        },
                                      )
                                    : Icon(
                                        c.mastered
                                            ? Icons.check_circle_rounded
                                            : Icons.circle_outlined,
                                        color: c.mastered
                                            ? const Color(0xFF2A9D8F)
                                            : cs.outline,
                                      ),
                              ),
                            ),
                          ),
                    ],
                  ),

                  // TAB 2: QUIZZES & PRACTICE
                  ListView(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
                    children: [
                      Text(
                        isAr ? 'الاختبارات والتمارين' : 'Practice Quizzes',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Card(
                        child: ListTile(
                          key: const Key('start_mixed_quiz_tile'),
                          leading: CircleAvatar(
                            backgroundColor: cs.primary.withValues(alpha: 0.14),
                            child: Icon(Icons.quiz_rounded, color: cs.primary),
                          ),
                          title: Text(
                            isAr
                                ? 'اختبار شامل (${lang.nameAr})'
                                : 'Full Quiz (${lang.nameEn})',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          subtitle: Text(
                            isAr
                                ? 'أسئلة اختيار من متعدد مع النطق الصوتي'
                                : 'Multiple-choice with audio pronunciation',
                          ),
                          trailing: const Icon(Icons.play_arrow_rounded),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => QuizScreen(
                                language: lang,
                                categoryId: 'all',
                                title: isAr ? 'اختبار شامل' : 'Full Quiz',
                                cards: cards,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Card(
                        child: ListTile(
                          key: const Key('start_smart_quiz_setup_tile'),
                          leading: CircleAvatar(
                            backgroundColor: const Color(
                              0xFF10B981,
                            ).withValues(alpha: 0.14),
                            child: const Icon(
                              Icons.headphones_rounded,
                              color: Color(0xFF2A9D8F),
                            ),
                          ),
                          title: Text(
                            isAr
                                ? 'الاختبار الذكي (استماع · فراغات · Oxford)'
                                : 'Smart Quiz (Listening · Cloze · Oxford)',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          subtitle: Text(
                            isAr
                                ? 'اختر المصدر ونوع الاختبار مع أمثلة Tatoeba'
                                : 'Choose source & mode with Tatoeba sentences',
                          ),
                          trailing: const Icon(Icons.tune_rounded),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => QuizScreen(
                                language: lang,
                                categoryId: 'smart',
                                title: isAr ? 'الاختبار الذكي' : 'Smart Quiz',
                                cards: cards,
                                showSetup: true,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        isAr ? 'سجل الاختبارات السابقة' : 'Recent Results',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (history.isEmpty)
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(20),
                            child: Text(
                              isAr
                                  ? 'لم تُجرِ أي اختبار بعد. ابدأ أول اختبار لك!'
                                  : 'No quizzes taken yet.',
                            ),
                          ),
                        )
                      else
                        ...history.map(
                          (h) => Card(
                            margin: const EdgeInsets.only(bottom: 8),
                            child: ListTile(
                              leading: const Icon(
                                Icons.emoji_events_rounded,
                                color: Color(0xFFD99026),
                              ),
                              title: Text('${h.score} / ${h.total}'),
                              subtitle: Text(
                                '${h.languageCode.toUpperCase()} · ${(h.accuracy * 100).round()}%',
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),

                  // TAB 3: PROGRESS
                  ListView(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
                    children: [
                      Text(
                        isAr ? 'تقدّم التعلّم' : 'Your Progress',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 14),
                      GridView.count(
                        crossAxisCount: 2,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        mainAxisSpacing: 10,
                        crossAxisSpacing: 10,
                        childAspectRatio: 1.45,
                        children: [
                          _StatCard(
                            icon: Icons.bolt_rounded,
                            color: const Color(0xFFD99026),
                            label: isAr ? 'نقاط XP' : 'Total XP',
                            value: '${stats.totalXp}',
                          ),
                          _StatCard(
                            icon: Icons.local_fire_department_rounded,
                            color: const Color(0xFFC64545),
                            label: isAr ? 'سلسلة الأيام' : 'Streak',
                            value: isAr
                                ? '${stats.streakDays} يوم'
                                : '${stats.streakDays} d',
                          ),
                          _StatCard(
                            icon: Icons.check_circle_rounded,
                            color: const Color(0xFF2A9D8F),
                            label: isAr ? 'البطاقات المتقنة' : 'Mastered',
                            value: '${stats.masteredCount}/${stats.totalCards}',
                          ),
                          _StatCard(
                            icon: Icons.quiz_rounded,
                            color: const Color(0xFF6B5B95),
                            label: isAr ? 'متوسط الدقة' : 'Avg Accuracy',
                            value: '${(stats.averageAccuracy * 100).round()}%',
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (i) {
            if (i == _tab) return;
            setState(() {
              _tabReverse = i < _tab;
              _tab = i;
            });
          },
          destinations: [
            NavigationDestination(
              icon: const Icon(Icons.home_outlined),
              selectedIcon: const Icon(Icons.home_rounded),
              label: isAr ? 'الرئيسية' : 'Home',
            ),
            NavigationDestination(
              icon: const Icon(Icons.menu_book_outlined),
              selectedIcon: const Icon(Icons.menu_book_rounded),
              label: isAr ? 'المفردات' : 'Words',
            ),
            NavigationDestination(
              icon: const Icon(Icons.quiz_outlined),
              selectedIcon: const Icon(Icons.quiz_rounded),
              label: isAr ? 'الاختبارات' : 'Quiz',
            ),
            NavigationDestination(
              icon: const Icon(Icons.bar_chart_outlined),
              selectedIcon: const Icon(Icons.bar_chart_rounded),
              label: isAr ? 'تقدمي' : 'Progress',
            ),
          ],
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final Color color;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Icon(icon, color: color, size: 24),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
                ),
                Text(label, style: Theme.of(context).textTheme.labelSmall),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
