import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:linguaflow/core/database/lingua_database.dart';
import 'package:linguaflow/database/database_helper.dart';
import 'package:linguaflow/features/learning/presentation/lingua_providers.dart';
import 'package:linguaflow/screens/word_detail_screen.dart';
import 'package:linguaflow/services/fallback_dictionary_api.dart';
import 'package:linguaflow/services/tts_service.dart';

/// Instant relational SQLite FTS5 Dictionary Search Screen (Longman + DictBox style)
/// with smart ranking, inflection lookup (`went -> go`), CEFR badges, and API fallback.
class DictionarySearchScreen extends ConsumerStatefulWidget {
  const DictionarySearchScreen({super.key, this.dbHelper});

  final DatabaseHelper? dbHelper;

  @override
  ConsumerState<DictionarySearchScreen> createState() =>
      _DictionarySearchScreenState();
}

class _DictionarySearchScreenState
    extends ConsumerState<DictionarySearchScreen> {
  final TextEditingController _ctrl = TextEditingController();
  final TtsService _tts = TtsService();
  final FallbackDictionaryApi _api = const FallbackDictionaryApi();

  DatabaseHelper? _db;
  List<EntrySummary> _results = const [];
  List<SearchHistoryItem> _history = const [];
  String _selectedCefr = '';
  int _totalCount = 93200;
  bool _loading = true;
  bool _searchingOnline = false;
  String? _statusMsg;

  static const List<String> _cefrLevels = [
    'A1',
    'A2',
    'B1',
    'B2',
    'C1',
    'Top 3000',
  ];

  @override
  void initState() {
    super.initState();
    _initDb();
  }

  Future<void> _initDb() async {
    final db = widget.dbHelper ?? await DatabaseHelper.openAssetDatabase();
    if (!mounted) return;
    final hist = ref.read(linguaDatabaseProvider).getSearchHistory();
    setState(() {
      _db = db;
      _totalCount = db.countEntries();
      _history = hist;
      _loading = false;
      // Like real dictionary apps (Longman / DictBox), start clean with no
      // dumped word list until the user types or selects a CEFR filter.
      _results = const [];
    });
  }

  void _reloadHistory() {
    setState(() {
      _history = ref.read(linguaDatabaseProvider).getSearchHistory();
    });
  }

  void _saveHistory(
    String query, {
    String languageCode = '',
    String headword = '',
  }) {
    final q = query.trim();
    if (q.isEmpty) return;
    ref
        .read(linguaDatabaseProvider)
        .addSearchHistory(q, languageCode: languageCode, headword: headword);
    _reloadHistory();
  }

  void _runSearch(String query) {
    final db = _db;
    if (db == null) return;
    final trimmed = query.trim();
    if (trimmed.isEmpty && _selectedCefr.isEmpty) {
      setState(() {
        _statusMsg = null;
        _results = const [];
      });
      return;
    }
    setState(() {
      _statusMsg = null;
      _results = db.searchSmart(
        trimmed,
        cefrFilter: _selectedCefr.isEmpty ? null : _selectedCefr,
      );
    });
  }

  Future<void> _lookupOnline() async {
    final q = _ctrl.text.trim();
    if (q.isEmpty || _db == null) return;
    setState(() {
      _searchingOnline = true;
      _statusMsg = null;
    });
    final found = await _api.lookupEnglish(q);
    if (!mounted) return;
    if (found != null) {
      _db!.insertEntry(
        languageCode: 'en',
        headword: found.term,
        ipaUs: found.phonetic,
        partOfSpeech: found.partOfSpeech,
        arabicSummary: found.definition,
        example: found.example,
      );
      setState(() {
        _searchingOnline = false;
        _totalCount = _db!.countEntries();
        _results = _db!.searchSmart(found.term);
        _statusMsg = 'تم جلب الكلمة من Free Dictionary API وحفظها محلياً ✓';
      });
    } else {
      setState(() {
        _searchingOnline = false;
        _statusMsg = 'لم يتم العثور على الكلمة عبر الإنترنت.';
      });
    }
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

  @override
  void dispose() {
    _ctrl.dispose();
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

    return Directionality(
      textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            isAr
                ? 'القاموس الذكي ($_totalCount كلمة)'
                : 'Smart Dictionary ($_totalCount entries)',
          ),
        ),
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('fts_search_field'),
                        controller: _ctrl,
                        autofocus: true,
                        onChanged: _runSearch,
                        onSubmitted: (v) {
                          _saveHistory(v);
                          _runSearch(v);
                        },
                        decoration: InputDecoration(
                          prefixIcon: const Icon(Icons.search_rounded),
                          suffixIcon: _ctrl.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    size: 18,
                                  ),
                                  onPressed: () {
                                    _ctrl.clear();
                                    _runSearch('');
                                  },
                                )
                              : null,
                          hintText: isAr
                              ? 'ابحث بالعربية أو الإنجليزية أو التصريفات (went)...'
                              : 'Search AR / EN / ES or inflections...',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonalIcon(
                      onPressed: _searchingOnline ? null : _lookupOnline,
                      icon: _searchingOnline
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.cloud_download_outlined, size: 18),
                      label: Text(isAr ? 'أونلاين' : 'API'),
                    ),
                  ],
                ),
              ),
              SizedBox(
                height: 40,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 6),
                      child: ChoiceChip(
                        visualDensity: VisualDensity.compact,
                        selected: _selectedCefr.isEmpty,
                        label: Text(isAr ? 'الكل' : 'All'),
                        onSelected: (_) {
                          _selectedCefr = '';
                          _runSearch(_ctrl.text);
                        },
                      ),
                    ),
                    ..._cefrLevels.map((lv) {
                      final sel = _selectedCefr == lv;
                      final c = _cefrColor(lv);
                      return Padding(
                        padding: const EdgeInsetsDirectional.only(end: 6),
                        child: ChoiceChip(
                          visualDensity: VisualDensity.compact,
                          selected: sel,
                          selectedColor: c.withValues(alpha: 0.2),
                          label: Text(
                            lv,
                            style: TextStyle(
                              fontWeight: sel
                                  ? FontWeight.w800
                                  : FontWeight.w600,
                              color: sel ? c : null,
                            ),
                          ),
                          onSelected: (_) {
                            _selectedCefr = sel ? '' : lv;
                            _runSearch(_ctrl.text);
                          },
                        ),
                      );
                    }),
                  ],
                ),
              ),
              if (_statusMsg != null)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 4,
                  ),
                  child: Text(
                    _statusMsg!,
                    style: TextStyle(
                      color: cs.primary,
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                    ),
                  ),
                ),
              if (_ctrl.text.trim().isEmpty && _history.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.history_rounded,
                            size: 17,
                            color: cs.onSurfaceVariant,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              isAr ? 'آخر عمليات البحث' : 'Recent Searches',
                              style: theme.textTheme.labelLarge?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: () {
                              ref
                                  .read(linguaDatabaseProvider)
                                  .clearSearchHistory();
                              _reloadHistory();
                            },
                            child: Text(
                              isAr ? 'مسح الكل' : 'Clear all',
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: _history
                            .map(
                              (item) => InputChip(
                                label: Text(
                                  item.query,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                onPressed: () {
                                  _ctrl.text = item.query;
                                  _ctrl.selection = TextSelection.fromPosition(
                                    TextPosition(offset: _ctrl.text.length),
                                  );
                                  _runSearch(item.query);
                                },
                                onDeleted: () {
                                  ref
                                      .read(linguaDatabaseProvider)
                                      .deleteSearchHistoryItem(item.id);
                                  _reloadHistory();
                                },
                              ),
                            )
                            .toList(growable: false),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _ctrl.text.trim().isEmpty && _selectedCefr.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 28),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.menu_book_rounded,
                                size: 42,
                                color: cs.primary.withValues(alpha: 0.72),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                isAr
                                    ? 'ابدأ الكتابة للبحث الفوري'
                                    : 'Start typing to look up a word',
                                textAlign: TextAlign.center,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                isAr
                                    ? 'يبحث في 93,500 كلمة، أفعال مركّبة، وتصريفات بدون إنترنت'
                                    : 'Instant offline lookup across 93,500 entries, phrasal verbs & inflections',
                                textAlign: TextAlign.center,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 14),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                alignment: WrapAlignment.center,
                                children:
                                    ['resilient', 'give up', 'written', 'كتاب']
                                        .map(
                                          (sample) => ActionChip(
                                            label: Text(sample),
                                            onPressed: () {
                                              _ctrl.text = sample;
                                              _ctrl.selection =
                                                  TextSelection.fromPosition(
                                                    TextPosition(
                                                      offset: _ctrl.text.length,
                                                    ),
                                                  );
                                              _runSearch(sample);
                                            },
                                          ),
                                        )
                                        .toList(growable: false),
                              ),
                            ],
                          ),
                        ),
                      )
                    : _results.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              isAr
                                  ? 'لا توجد نتائج محلية لهذه الكلمة.'
                                  : 'No local matches found.',
                            ),
                            const SizedBox(height: 10),
                            FilledButton.icon(
                              onPressed: _searchingOnline
                                  ? null
                                  : _lookupOnline,
                              icon: const Icon(Icons.cloud_download_outlined),
                              label: Text(
                                isAr
                                    ? 'البحث عبر Free Dictionary API'
                                    : 'Search Online API',
                              ),
                            ),
                          ],
                        ),
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                        itemCount: _results.length,
                        itemBuilder: (ctx, i) {
                          final e = _results[i];
                          final cefrColor = _cefrColor(e.cefrLevel);
                          final isInflection =
                              e.matchedForm != null &&
                              e.matchedForm!.toLowerCase() !=
                                  e.headword.toLowerCase();

                          return Card(
                            margin: const EdgeInsets.only(bottom: 10),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: _db == null
                                  ? null
                                  : () {
                                      _saveHistory(
                                        _ctrl.text.trim().isNotEmpty
                                            ? _ctrl.text.trim()
                                            : e.headword,
                                        languageCode: e.languageCode,
                                        headword: e.headword,
                                      );
                                      Navigator.push(
                                        context,
                                        MaterialPageRoute<void>(
                                          builder: (_) => WordDetailScreen(
                                            db: _db!,
                                            entryId: e.id,
                                            matchedForm: e.matchedForm,
                                          ),
                                        ),
                                      );
                                    },
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (isInflection)
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: 4,
                                        ),
                                        child: Text(
                                          isAr
                                              ? 'تصريف من: ${e.headword}'
                                              : 'Form of: ${e.headword}',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w800,
                                            color: cs.secondary,
                                          ),
                                        ),
                                      ),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Hero(
                                            tag: 'word_headword_${e.id}',
                                            child: Material(
                                              type: MaterialType.transparency,
                                              child: Directionality(
                                                textDirection:
                                                    TextDirection.ltr,
                                                child: Text(
                                                  e.headword,
                                                  style: theme
                                                      .textTheme
                                                      .titleMedium
                                                      ?.copyWith(
                                                        fontWeight:
                                                            FontWeight.w900,
                                                      ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: isAr
                                              ? 'نطق أمريكي'
                                              : 'US Audio',
                                          onPressed: () => _tts.speak(
                                            e.headword,
                                            languageCode: e.languageCode,
                                            accent: 'us',
                                            slow: false,
                                          ),
                                          icon: Icon(
                                            Icons.volume_up_rounded,
                                            color: cs.primary,
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: isAr
                                              ? 'نطق بطيء 0.5x'
                                              : 'Slow 0.5x',
                                          onPressed: () => _tts.speak(
                                            e.headword,
                                            languageCode: e.languageCode,
                                            accent: 'us',
                                            slow: true,
                                          ),
                                          icon: Icon(
                                            Icons.slow_motion_video_rounded,
                                            color: cs.secondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        if (e.ipaUs.isNotEmpty)
                                          Directionality(
                                            textDirection: TextDirection.ltr,
                                            child: Text(
                                              e.ipaUs,
                                              style: TextStyle(
                                                color: cs.primary,
                                                fontSize: 12.5,
                                              ),
                                            ),
                                          ),
                                        if (e.cefrLevel.isNotEmpty)
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: cefrColor.withValues(
                                                alpha: 0.15,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                            ),
                                            child: Text(
                                              e.cefrLevel,
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w800,
                                                color: cefrColor,
                                              ),
                                            ),
                                          ),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: cs.primaryContainer,
                                            borderRadius: BorderRadius.circular(
                                              999,
                                            ),
                                          ),
                                          child: Text(
                                            '${e.languageCode.toUpperCase()} · ${e.partOfSpeech}',
                                            style: const TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                        if (e.frequencyRank < 999999)
                                          Text(
                                            '#${e.frequencyRank}',
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              color: cs.onSurfaceVariant,
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      e.arabicSummary,
                                      style: theme.textTheme.bodyLarge
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                            color: const Color(0xFF2A9D8F),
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
