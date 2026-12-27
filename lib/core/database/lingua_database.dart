import 'dart:io';

import 'package:linguaflow/features/learning/data/curriculum_seed.dart';
import 'package:linguaflow/features/learning/domain/models.dart';
import 'package:linguaflow/services/sm2_scheduler.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

/// Statistics for the SM-2 review deck.
class ReviewStats {
  const ReviewStats({
    required this.dueCount,
    required this.learningCount,
    required this.masteredCount,
    required this.totalCount,
  });

  final int dueCount;
  final int learningCount;
  final int masteredCount;
  final int totalCount;
}

/// A saved dictionary search query in `search_history`.
class SearchHistoryItem {
  const SearchHistoryItem({
    required this.id,
    required this.query,
    required this.languageCode,
    required this.headword,
    required this.searchedAtMs,
  });

  final int id;
  final String query;
  final String languageCode;
  final String headword;
  final int searchedAtMs;
}

/// Offline-first SQLite database for LinguaFlow user data (cards, SM-2 schedule,
/// quiz history, daily streak, and dictionary search history).
///
/// Kept completely separate from `linguaflow_dict.db` so dictionary asset
/// upgrades never lose user review schedules or search history.
class LinguaDatabase {
  LinguaDatabase._(this._db) {
    _initAndMigrateSchema();
    _seedIfNeeded();
  }

  final Database _db;

  static const int schemaVersion = 2;

  factory LinguaDatabase.inMemory() => LinguaDatabase._(sqlite3.openInMemory());

  static Future<LinguaDatabase> openDefault() async {
    final dir = await getApplicationDocumentsDirectory();
    final path = p.join(dir.path, 'linguaflow.db');
    await Directory(dir.path).create(recursive: true);
    return LinguaDatabase._(sqlite3.open(path));
  }

  void _initAndMigrateSchema() {
    _db.execute('''
      CREATE TABLE IF NOT EXISTS vocab_cards (
        id TEXT PRIMARY KEY,
        language_code TEXT NOT NULL,
        category_id TEXT NOT NULL,
        term TEXT NOT NULL,
        translation_ar TEXT NOT NULL,
        pronunciation TEXT NOT NULL,
        example TEXT NOT NULL,
        example_translation TEXT NOT NULL DEFAULT '',
        mastered INTEGER NOT NULL DEFAULT 0,
        is_custom INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL
      );
    ''');

    // Safe column-checked SM-2 migration without wiping existing user cards.
    final cols = _db
        .select('PRAGMA table_info(vocab_cards);')
        .map((r) => r['name'] as String)
        .toSet();
    final now = DateTime.now().millisecondsSinceEpoch;
    void addColIfMissing(String name, String definition) {
      if (!cols.contains(name)) {
        _db.execute('ALTER TABLE vocab_cards ADD COLUMN $name $definition;');
      }
    }

    addColIfMissing('headword', "TEXT NOT NULL DEFAULT ''");
    addColIfMissing('ipa', "TEXT NOT NULL DEFAULT ''");
    addColIfMissing('repetitions', 'INTEGER NOT NULL DEFAULT 0');
    addColIfMissing('ease_factor', 'REAL NOT NULL DEFAULT 2.5');
    addColIfMissing('interval_days', 'INTEGER NOT NULL DEFAULT 0');
    addColIfMissing('next_review_at', 'INTEGER NOT NULL DEFAULT $now');
    addColIfMissing('last_reviewed_at', 'INTEGER');

    _db.execute('''
      UPDATE vocab_cards
      SET headword = term
      WHERE headword = '';
    ''');
    _db.execute('''
      UPDATE vocab_cards
      SET ipa = pronunciation
      WHERE ipa = '' AND pronunciation != '';
    ''');
    _db.execute('''
      CREATE INDEX IF NOT EXISTS idx_vocab_lang_hw
      ON vocab_cards(language_code, headword COLLATE NOCASE);
    ''');
    _db.execute('''
      CREATE INDEX IF NOT EXISTS idx_vocab_next_review
      ON vocab_cards(next_review_at ASC);
    ''');

    _db.execute('''
      CREATE TABLE IF NOT EXISTS quiz_history (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        language_code TEXT NOT NULL,
        category_id TEXT NOT NULL,
        score INTEGER NOT NULL,
        total INTEGER NOT NULL,
        created_at INTEGER NOT NULL
      );
    ''');
    _db.execute('''
      CREATE TABLE IF NOT EXISTS daily_activity (
        date_key TEXT PRIMARY KEY,
        reviewed_count INTEGER NOT NULL DEFAULT 0,
        xp INTEGER NOT NULL DEFAULT 0
      );
    ''');
    _db.execute('''
      CREATE TABLE IF NOT EXISTS search_history (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        query TEXT NOT NULL,
        language_code TEXT NOT NULL DEFAULT '',
        headword TEXT NOT NULL DEFAULT '',
        searched_at INTEGER NOT NULL
      );
    ''');
    _db.execute('PRAGMA user_version = $schemaVersion;');
  }

  void _seedIfNeeded() {
    // Always run idempotent INSERT OR IGNORE so existing installs receive newly
    // added curriculum cards without overwriting any user review progress.
    final now = DateTime.now().millisecondsSinceEpoch;
    final stmt = _db.prepare('''
      INSERT OR IGNORE INTO vocab_cards
        (id, language_code, category_id, term, headword, translation_ar, pronunciation, ipa, example, example_translation, mastered, is_custom, created_at, repetitions, ease_factor, interval_days, next_review_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, 0, ?, 0, 2.5, 0, ?);
    ''');
    for (final c in CurriculumSeed.all) {
      stmt.execute([
        c.id,
        c.language.code,
        c.category.id,
        c.term,
        c.term,
        c.translationAr,
        c.pronunciation,
        c.pronunciation,
        c.example,
        c.exampleTranslation,
        now,
        now,
      ]);
    }
    stmt.close();
  }

  List<VocabCard> getCards({
    TargetLanguage? language,
    LessonCategory? category,
    String query = '',
  }) {
    final where = <String>[];
    final args = <Object?>[];
    if (language != null) {
      where.add('language_code = ?');
      args.add(language.code);
    }
    if (category != null) {
      where.add('category_id = ?');
      args.add(category.id);
    }
    final q = query.trim();
    if (q.isNotEmpty) {
      where.add(
        '(term LIKE ? OR translation_ar LIKE ? OR pronunciation LIKE ?)',
      );
      args.addAll(['%$q%', '%$q%', '%$q%']);
    }
    final sql = where.isEmpty
        ? 'SELECT * FROM vocab_cards ORDER BY is_custom DESC, created_at ASC;'
        : 'SELECT * FROM vocab_cards WHERE ${where.join(' AND ')} ORDER BY is_custom DESC, created_at ASC;';
    return _db.select(sql, args).map(_rowToCard).toList(growable: false);
  }

  VocabCard _rowToCard(Row r) => VocabCard(
    id: r['id'] as String,
    language: TargetLanguage.fromCode(r['language_code'] as String),
    category: LessonCategory.fromId(r['category_id'] as String),
    term: r['term'] as String,
    translationAr: r['translation_ar'] as String,
    pronunciation: (r['ipa'] as String?)?.isNotEmpty == true
        ? r['ipa'] as String
        : (r['pronunciation'] as String),
    example: r['example'] as String,
    exampleTranslation: (r['example_translation'] as String?) ?? '',
    mastered: (r['mastered'] as int) == 1,
    isCustom: (r['is_custom'] as int) == 1,
    repetitions: (r['repetitions'] as int?) ?? 0,
    easeFactor: ((r['ease_factor'] as num?) ?? 2.5).toDouble(),
    intervalDays: (r['interval_days'] as int?) ?? 0,
    nextReviewAtMs: (r['next_review_at'] as int?) ?? 0,
    lastReviewedAtMs: r['last_reviewed_at'] as int?,
  );

  bool isWordInReviewDeck(String languageCode, String headword) {
    final rows = _db.select(
      '''
      SELECT 1 FROM vocab_cards
      WHERE language_code = ? AND lower(headword) = ?
      LIMIT 1;
      ''',
      [languageCode, headword.trim().toLowerCase()],
    );
    return rows.isNotEmpty;
  }

  /// Inserts a dictionary word into the SM-2 review deck without duplicates.
  /// Returns `true` if newly added, `false` if it already existed.
  bool upsertCardFromDictionary({
    required String languageCode,
    required String headword,
    required String translationAr,
    String ipa = '',
    String example = '',
    String exampleTranslation = '',
    LessonCategory category = LessonCategory.vocabulary,
  }) {
    final hw = headword.trim();
    if (hw.isEmpty) return false;
    if (isWordInReviewDeck(languageCode, hw)) return false;

    final now = DateTime.now().millisecondsSinceEpoch;
    final id =
        'dict_${languageCode}_${hw.toLowerCase().replaceAll(' ', '_')}_$now';
    _db.execute(
      '''
      INSERT INTO vocab_cards
        (id, language_code, category_id, term, headword, translation_ar, pronunciation, ipa, example, example_translation, mastered, is_custom, created_at, repetitions, ease_factor, interval_days, next_review_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 0, 1, ?, 0, 2.5, 0, ?);
      ''',
      [
        id,
        languageCode,
        category.id,
        hw,
        hw,
        translationAr.trim(),
        ipa.trim(),
        ipa.trim(),
        example.trim(),
        exampleTranslation.trim(),
        now,
        now,
      ],
    );
    _bumpDailyActivity(reviewed: 1, xp: 10);
    return true;
  }

  /// Returns cards due for review right now (`next_review_at <= now`), oldest first.
  List<VocabCard> getDueCards({
    String? languageCode,
    int limit = 30,
    int? nowMs,
  }) {
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final where = <String>['next_review_at <= ?'];
    final args = <Object?>[now];
    if (languageCode != null && languageCode.isNotEmpty) {
      where.add('language_code = ?');
      args.add(languageCode);
    }
    args.add(limit);
    final rows = _db.select('''
      SELECT * FROM vocab_cards
      WHERE ${where.join(' AND ')}
      ORDER BY next_review_at ASC, created_at ASC
      LIMIT ?;
      ''', args);
    return rows.map(_rowToCard).toList(growable: false);
  }

  ReviewStats getReviewStats({int? nowMs}) {
    final now = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final row = _db
        .select(
          '''
      SELECT
        COUNT(*) AS total,
        SUM(CASE WHEN next_review_at <= ? THEN 1 ELSE 0 END) AS due_c,
        SUM(CASE WHEN repetitions < 3 THEN 1 ELSE 0 END) AS learning_c,
        SUM(CASE WHEN repetitions >= 3 AND interval_days >= 21 THEN 1 ELSE 0 END) AS mastered_c
      FROM vocab_cards;
      ''',
          [now],
        )
        .first;
    return ReviewStats(
      dueCount: (row['due_c'] as int?) ?? 0,
      learningCount: (row['learning_c'] as int?) ?? 0,
      masteredCount: (row['mastered_c'] as int?) ?? 0,
      totalCount: (row['total'] as int?) ?? 0,
    );
  }

  void updateCardReviewSchedule(String cardId, Sm2Result result) {
    final isMastered = result.repetitions >= 3 && result.intervalDays >= 21;
    _db.execute(
      '''
      UPDATE vocab_cards
      SET repetitions = ?,
          ease_factor = ?,
          interval_days = ?,
          next_review_at = ?,
          last_reviewed_at = ?,
          mastered = ?
      WHERE id = ?;
      ''',
      [
        result.repetitions,
        result.easeFactor,
        result.intervalDays,
        result.nextReviewAtMs,
        result.lastReviewedAtMs,
        isMastered ? 1 : 0,
        cardId,
      ],
    );
    _bumpDailyActivity(reviewed: 1, xp: result.requeueInSession ? 2 : 12);
  }

  void toggleMastered(String id, bool mastered) {
    _db.execute('UPDATE vocab_cards SET mastered = ? WHERE id = ?;', [
      mastered ? 1 : 0,
      id,
    ]);
    if (mastered) {
      _bumpDailyActivity(reviewed: 1, xp: 15);
    }
  }

  void addCustomCard({
    required TargetLanguage language,
    required LessonCategory category,
    required String term,
    required String translationAr,
    String pronunciation = '',
    String example = '',
  }) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = 'custom_$now';
    _db.execute(
      '''
      INSERT INTO vocab_cards
        (id, language_code, category_id, term, headword, translation_ar, pronunciation, ipa, example, example_translation, mastered, is_custom, created_at, repetitions, ease_factor, interval_days, next_review_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, '', 0, 1, ?, 0, 2.5, 0, ?);
      ''',
      [
        id,
        language.code,
        category.id,
        term.trim(),
        term.trim(),
        translationAr.trim(),
        pronunciation.trim(),
        pronunciation.trim(),
        example.trim(),
        now,
        now,
      ],
    );
    _bumpDailyActivity(reviewed: 1, xp: 10);
  }

  void deleteCustomCard(String id) {
    _db.execute('DELETE FROM vocab_cards WHERE id = ? AND is_custom = 1;', [
      id,
    ]);
  }

  // --- Search History (max 25, deduplicated, newest first) ---
  void addSearchHistory(
    String query, {
    String languageCode = '',
    String headword = '',
    int maxItems = 25,
  }) {
    final q = query.trim();
    if (q.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    _db.execute('DELETE FROM search_history WHERE lower(query) = lower(?);', [
      q,
    ]);
    _db.execute(
      '''
      INSERT INTO search_history (query, language_code, headword, searched_at)
      VALUES (?, ?, ?, ?);
      ''',
      [q, languageCode, headword.trim(), now],
    );
    _db.execute(
      '''
      DELETE FROM search_history
      WHERE id NOT IN (
        SELECT id FROM search_history
        ORDER BY searched_at DESC, id DESC
        LIMIT ?
      );
      ''',
      [maxItems],
    );
  }

  List<SearchHistoryItem> getSearchHistory({int limit = 25}) {
    return _db
        .select(
          '''
          SELECT * FROM search_history
          ORDER BY searched_at DESC, id DESC
          LIMIT ?;
          ''',
          [limit],
        )
        .map(
          (r) => SearchHistoryItem(
            id: r['id'] as int,
            query: r['query'] as String,
            languageCode: (r['language_code'] as String?) ?? '',
            headword: (r['headword'] as String?) ?? '',
            searchedAtMs: r['searched_at'] as int,
          ),
        )
        .toList(growable: false);
  }

  void deleteSearchHistoryItem(int id) {
    _db.execute('DELETE FROM search_history WHERE id = ?;', [id]);
  }

  void clearSearchHistory() {
    _db.execute('DELETE FROM search_history;');
  }

  void saveQuizResult({
    required TargetLanguage language,
    required String categoryId,
    required int score,
    required int total,
  }) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _db.execute(
      'INSERT INTO quiz_history (language_code, category_id, score, total, created_at) VALUES (?, ?, ?, ?, ?);',
      [language.code, categoryId, score, total, now],
    );
    _bumpDailyActivity(reviewed: total, xp: score * 10 + 20);
  }

  List<QuizRecord> getQuizHistory() {
    return _db
        .select('SELECT * FROM quiz_history ORDER BY created_at DESC LIMIT 20;')
        .map(
          (r) => QuizRecord(
            id: r['id'] as int,
            languageCode: r['language_code'] as String,
            categoryId: r['category_id'] as String,
            score: r['score'] as int,
            total: r['total'] as int,
            createdAtMs: r['created_at'] as int,
          ),
        )
        .toList(growable: false);
  }

  void _bumpDailyActivity({required int reviewed, required int xp}) {
    final key = todayDateKey();
    final rows = _db.select(
      'SELECT reviewed_count, xp FROM daily_activity WHERE date_key = ?;',
      [key],
    );
    if (rows.isEmpty) {
      _db.execute(
        'INSERT INTO daily_activity (date_key, reviewed_count, xp) VALUES (?, ?, ?);',
        [key, reviewed, xp],
      );
    } else {
      final prevR = rows.first['reviewed_count'] as int;
      final prevXp = rows.first['xp'] as int;
      _db.execute(
        'UPDATE daily_activity SET reviewed_count = ?, xp = ? WHERE date_key = ?;',
        [prevR + reviewed, prevXp + xp, key],
      );
    }
  }

  LearningStats computeStats(TargetLanguage? language) {
    final cards = getCards(language: language);
    final mastered = cards.where((c) => c.mastered).length;
    final history = getQuizHistory();
    final avgAcc = history.isEmpty
        ? 0.0
        : history.fold<double>(0.0, (s, q) => s + q.accuracy) / history.length;

    final xpRow = _db.select(
      'SELECT COALESCE(SUM(xp), 0) AS x FROM daily_activity;',
    );
    final totalXp = xpRow.first['x'] as int;

    final todayRow = _db.select(
      'SELECT reviewed_count FROM daily_activity WHERE date_key = ?;',
      [todayDateKey()],
    );
    final todayReviewed = todayRow.isEmpty
        ? 0
        : (todayRow.first['reviewed_count'] as int);

    var streak = 0;
    var cursor = DateTime.now();
    for (var i = 0; i < 60; i++) {
      final key = todayDateKey(cursor);
      final hit = _db.select(
        'SELECT 1 FROM daily_activity WHERE date_key = ? AND reviewed_count > 0;',
        [key],
      );
      if (hit.isNotEmpty) {
        streak++;
        cursor = cursor.subtract(const Duration(days: 1));
      } else {
        break;
      }
    }

    return LearningStats(
      totalXp: totalXp,
      masteredCount: mastered,
      totalCards: cards.length,
      quizCount: history.length,
      averageAccuracy: avgAcc,
      streakDays: streak,
      todayReviewed: todayReviewed,
    );
  }

  void close() => _db.close();
}
