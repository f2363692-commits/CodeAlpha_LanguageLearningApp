import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:linguaflow/database/database_helper.dart';
import 'package:linguaflow/features/learning/domain/models.dart';
import 'package:linguaflow/features/learning/presentation/flashcards_screen.dart';
import 'package:linguaflow/features/learning/presentation/lingua_providers.dart';
import 'package:linguaflow/screens/word_detail_screen.dart';
import 'package:linguaflow/services/tts_service.dart';

/// Dedicated Oxford 3000 / 5000 study screen grouped by CEFR level (A1..C1 + Top 3000).
class OxfordScreen extends ConsumerStatefulWidget {
  const OxfordScreen({super.key, this.dbHelper});

  final DatabaseHelper? dbHelper;

  @override
  ConsumerState<OxfordScreen> createState() => _OxfordScreenState();
}

class _OxfordScreenState extends ConsumerState<OxfordScreen> {
  static const List<String> _levels = [
    'A1',
    'A2',
    'B1',
    'B2',
    'C1',
    'Top 3000',
  ];

  final TextEditingController _searchCtrl = TextEditingController();
  final TtsService _tts = TtsService();

  DatabaseHelper? _db;
  Map<String, ({int total, int learned})> _stats = const {};
  List<EntrySummary> _entries = const [];
  String _selectedLevel = ''; // '' means all Oxford (A1..C1)
  bool _onlyUnlearned = false;
  bool _onlyFavorites = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final db = widget.dbHelper ?? await DatabaseHelper.openAssetDatabase();
    if (!mounted) return;
    _db = db;
    _refresh();
  }

  void _refresh() {
    final db = _db;
    if (db == null) return;
    setState(() {
      _loading = false;
      _stats = db.getOxfordStats();
      _entries = db.getOxfordEntries(
        cefrLevel: _selectedLevel.isEmpty ? null : _selectedLevel,
        query: _searchCtrl.text,
        onlyUnlearned: _onlyUnlearned,
        onlyFavorites: _onlyFavorites,
        limit: 200,
      );
    });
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

  void _startFlashcards(bool isAr) {
    if (_entries.isEmpty) return;
    final sample = _entries.take(30).map((e) {
      return VocabCard(
        id: 'ox_${e.id}',
        language: TargetLanguage.english,
        category: LessonCategory.vocabulary,
        term: e.headword,
        translationAr: e.arabicSummary,
        pronunciation: e.ipaUs.isNotEmpty ? e.ipaUs : e.ipaUk,
        example: '',
        mastered: e.isLearned,
      );
    }).toList();

    final label = _selectedLevel.isEmpty
        ? 'Oxford 3000/5000'
        : 'Oxford $_selectedLevel';
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FlashcardsScreen(
          title: isAr ? 'بطاقات $label' : '$label Flashcards',
          cards: sample,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _tts.stop();
    if (widget.dbHelper == null) {
      _db?.close();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isAr = ref.watch(uiArabicProvider);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    var oxTotal = 0;
    var oxLearned = 0;
    for (final lv in const ['A1', 'A2', 'B1', 'B2', 'C1']) {
      final st = _stats[lv];
      if (st != null) {
        oxTotal += st.total;
        oxLearned += st.learned;
      }
    }
    final activeTotal = _selectedLevel.isEmpty
        ? oxTotal
        : (_stats[_selectedLevel]?.total ?? 0);
    final activeLearned = _selectedLevel.isEmpty
        ? oxLearned
        : (_stats[_selectedLevel]?.learned ?? 0);
    final progress = activeTotal == 0 ? 0.0 : activeLearned / activeTotal;

    return Directionality(
      textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            isAr ? 'مفردات Oxford 3000 / 5000' : 'Oxford 3000 / 5000',
          ),
        ),
        body: SafeArea(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : Column(
                  children: [
                    // Progress hero card
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFF181715), Color(0xFF3A2820)],
                            begin: AlignmentDirectional.topStart,
                            end: AlignmentDirectional.bottomEnd,
                          ),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: const Color(0xFF4A352B)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    _selectedLevel.isEmpty
                                        ? (isAr
                                              ? 'Oxford 3000 / 5000'
                                              : 'Oxford 3000 / 5000')
                                        : (isAr
                                              ? 'المستوى $_selectedLevel'
                                              : 'Level $_selectedLevel'),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 18,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                ),
                                Text(
                                  '$activeLearned / $activeTotal',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 14,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(999),
                              child: LinearProgressIndicator(
                                value: progress,
                                minHeight: 8,
                                backgroundColor: Colors.white24,
                                valueColor: const AlwaysStoppedAnimation<Color>(
                                  Color(0xFF5DB8A6),
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    isAr
                                        ? 'مرتّبة حسب الأكثر شيوعاً في الإنجليزية'
                                        : 'Sorted by real-world frequency',
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                                FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: Colors.white,
                                    foregroundColor: const Color(0xFF0F172A),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 8,
                                    ),
                                  ),
                                  onPressed: _entries.isEmpty
                                      ? null
                                      : () => _startFlashcards(isAr),
                                  icon: const Icon(
                                    Icons.style_rounded,
                                    size: 18,
                                  ),
                                  label: Text(
                                    isAr ? 'تدريب البطاقات' : 'Flashcards',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Level selector chips
                    SizedBox(
                      height: 44,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        children: [
                          Padding(
                            padding: const EdgeInsetsDirectional.only(end: 6),
                            child: ChoiceChip(
                              selected: _selectedLevel.isEmpty,
                              label: Text(
                                isAr ? 'الكل ($oxTotal)' : 'All ($oxTotal)',
                              ),
                              onSelected: (_) {
                                _selectedLevel = '';
                                _refresh();
                              },
                            ),
                          ),
                          ..._levels.map((lv) {
                            final cnt = _stats[lv]?.total ?? 0;
                            final sel = _selectedLevel == lv;
                            return Padding(
                              padding: const EdgeInsetsDirectional.only(end: 6),
                              child: ChoiceChip(
                                selected: sel,
                                selectedColor: _cefrColor(
                                  lv,
                                ).withValues(alpha: 0.22),
                                label: Text(
                                  '$lv ($cnt)',
                                  style: TextStyle(
                                    fontWeight: sel
                                        ? FontWeight.w800
                                        : FontWeight.w600,
                                    color: sel ? _cefrColor(lv) : null,
                                  ),
                                ),
                                onSelected: (_) {
                                  _selectedLevel = lv;
                                  _refresh();
                                },
                              ),
                            );
                          }),
                        ],
                      ),
                    ),

                    // Search + filter bar
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                      child: Column(
                        children: [
                          TextField(
                            controller: _searchCtrl,
                            onChanged: (_) => _refresh(),
                            decoration: InputDecoration(
                              prefixIcon: const Icon(Icons.search_rounded),
                              hintText: isAr
                                  ? 'ابحث داخل مفردات Oxford...'
                                  : 'Search Oxford vocabulary...',
                              isDense: true,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            children: [
                              FilterChip(
                                selected: _onlyUnlearned,
                                label: Text(
                                  isAr ? 'غير متعلمة فقط' : 'Unlearned only',
                                  style: const TextStyle(fontSize: 12),
                                ),
                                onSelected: (v) {
                                  _onlyUnlearned = v;
                                  _refresh();
                                },
                              ),
                              const SizedBox(width: 8),
                              FilterChip(
                                selected: _onlyFavorites,
                                label: Text(
                                  isAr ? 'المفضلة' : 'Favorites',
                                  style: const TextStyle(fontSize: 12),
                                ),
                                onSelected: (v) {
                                  _onlyFavorites = v;
                                  _refresh();
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    // Words list
                    Expanded(
                      child: _entries.isEmpty
                          ? Center(
                              child: Text(
                                isAr
                                    ? 'لا توجد كلمات مطابقة للفلتر الحالي.'
                                    : 'No matching words.',
                              ),
                            )
                          : ListView.builder(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                              itemCount: _entries.length,
                              itemBuilder: (ctx, i) {
                                final e = _entries[i];
                                final c = _cefrColor(e.cefrLevel);
                                return Card(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(16),
                                    onTap: _db == null
                                        ? null
                                        : () async {
                                            await Navigator.push(
                                              context,
                                              MaterialPageRoute<void>(
                                                builder: (_) =>
                                                    WordDetailScreen(
                                                      db: _db!,
                                                      entryId: e.id,
                                                    ),
                                              ),
                                            );
                                            if (mounted) _refresh();
                                          },
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 12,
                                      ),
                                      child: Row(
                                        children: [
                                          IconButton(
                                            visualDensity:
                                                VisualDensity.compact,
                                            onPressed: () => _tts.speak(
                                              e.headword,
                                              languageCode: 'en',
                                              accent: 'us',
                                            ),
                                            icon: Icon(
                                              Icons.volume_up_rounded,
                                              color: cs.primary,
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Row(
                                                  children: [
                                                    Flexible(
                                                      child: Hero(
                                                        tag:
                                                            'word_headword_${e.id}',
                                                        child: Material(
                                                          type: MaterialType
                                                              .transparency,
                                                          child: Directionality(
                                                            textDirection:
                                                                TextDirection
                                                                    .ltr,
                                                            child: Text(
                                                              e.headword,
                                                              style: theme
                                                                  .textTheme
                                                                  .titleMedium
                                                                  ?.copyWith(
                                                                    fontWeight:
                                                                        FontWeight
                                                                            .w900,
                                                                  ),
                                                            ),
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                    const SizedBox(width: 6),
                                                    Container(
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 7,
                                                            vertical: 1.5,
                                                          ),
                                                      decoration: BoxDecoration(
                                                        color: c.withValues(
                                                          alpha: 0.15,
                                                        ),
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              999,
                                                            ),
                                                      ),
                                                      child: Text(
                                                        e.cefrLevel,
                                                        style: TextStyle(
                                                          fontSize: 10.5,
                                                          fontWeight:
                                                              FontWeight.w800,
                                                          color: c,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  e.arabicSummary,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: theme
                                                      .textTheme
                                                      .bodyMedium
                                                      ?.copyWith(
                                                        color: const Color(
                                                          0xFF2A9D8F,
                                                        ),
                                                        fontWeight:
                                                            FontWeight.w700,
                                                      ),
                                                ),
                                                if (e.ipaUs.isNotEmpty)
                                                  Directionality(
                                                    textDirection:
                                                        TextDirection.ltr,
                                                    child: Text(
                                                      '${e.ipaUs}  ·  #${e.frequencyRank}',
                                                      style: TextStyle(
                                                        fontSize: 11.5,
                                                        color:
                                                            cs.onSurfaceVariant,
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: isAr
                                                ? 'تم تعلمها'
                                                : 'Mark learned',
                                            onPressed: () {
                                              _db?.setLearned(
                                                e.id,
                                                !e.isLearned,
                                              );
                                              _refresh();
                                            },
                                            icon: Icon(
                                              e.isLearned
                                                  ? Icons.check_circle_rounded
                                                  : Icons
                                                        .check_circle_outline_rounded,
                                              color: e.isLearned
                                                  ? const Color(0xFF10B981)
                                                  : cs.outline,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
