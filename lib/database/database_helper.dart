import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart';

/// Metadata describing the bundled dictionary asset (`assets/db/db_meta.json`).
class DbMeta {
  const DbMeta({
    required this.dbFile,
    required this.schemaVersion,
    required this.sha256,
    required this.sizeBytes,
    this.entriesCount = 0,
    this.sensesCount = 0,
    this.examplesCount = 0,
    this.wordFormsCount = 0,
  });

  final String dbFile;
  final int schemaVersion;
  final String sha256;
  final int sizeBytes;
  final int entriesCount;
  final int sensesCount;
  final int examplesCount;
  final int wordFormsCount;

  static const DbMeta fallback = DbMeta(
    dbFile: 'linguaflow.db',
    schemaVersion: 5,
    sha256: '',
    sizeBytes: 0,
  );

  factory DbMeta.fromJson(Map<String, dynamic> map) {
    return DbMeta(
      dbFile: (map['db_file'] as String?) ?? 'linguaflow.db',
      schemaVersion: (map['schema_version'] as int?) ?? 5,
      sha256: (map['sha256'] as String?) ?? '',
      sizeBytes: (map['size_bytes'] as int?) ?? 0,
      entriesCount: (map['entries_count'] as int?) ?? 0,
      sensesCount: (map['senses_count'] as int?) ?? 0,
      examplesCount: (map['examples_count'] as int?) ?? 0,
      wordFormsCount: (map['word_forms_count'] as int?) ?? 0,
    );
  }
}

/// Compact summary row returned by smart dictionary search.
class EntrySummary {
  const EntrySummary({
    required this.id,
    required this.languageCode,
    required this.headword,
    required this.ipaUs,
    required this.ipaUk,
    required this.partOfSpeech,
    required this.cefrLevel,
    required this.frequencyRank,
    required this.arabicSummary,
    required this.isLearned,
    required this.isFavorite,
    this.matchedForm,
  });

  final int id;
  final String languageCode;
  final String headword;
  final String ipaUs;
  final String ipaUk;
  final String partOfSpeech;
  final String cefrLevel;
  final int frequencyRank;
  final String arabicSummary;
  final bool isLearned;
  final bool isFavorite;

  /// Non-null when this lemma was found via `word_forms` inflection lookup
  /// (e.g., searching `went` returns lemma `go` with `matchedForm == 'went'`).
  final String? matchedForm;
}

class SenseItem {
  const SenseItem({
    required this.id,
    required this.enDefinition,
    required this.arTranslation,
    required this.synonyms,
    required this.antonyms,
    this.source = 'freedict',
  });

  final int id;
  final String enDefinition;
  final String arTranslation;
  final List<String> synonyms;
  final List<String> antonyms;
  final String source;
}

class ExampleItem {
  const ExampleItem({
    required this.id,
    required this.sentence,
    required this.translation,
  });

  final int id;
  final String sentence;
  final String translation;
}

class EntryDetail {
  const EntryDetail({
    required this.summary,
    required this.senses,
    required this.examples,
    required this.wordForms,
    this.phrasalVerbs = const [],
  });

  final EntrySummary summary;
  final List<SenseItem> senses;
  final List<ExampleItem> examples;
  final List<String> wordForms;
  final List<EntrySummary> phrasalVerbs;
}

/// Asset-backed relational SQLite FTS5 DatabaseHelper for LinguaFlow.
///
/// Uses a single stable local filename (`linguaflow_dict.db`) and automatically
/// upgrades from older asset versions using `assets/db/db_meta.json`,
/// `PRAGMA user_version`, SHA-256 tracking, atomic file replacement, user flag
/// migration (`is_favorite` / `is_learned`), dynamic legacy cleanup, and
/// self-healing retry on corruption.
class DatabaseHelper {
  DatabaseHelper._(this._db);

  final Database _db;

  factory DatabaseHelper.fromDatabase(Database db) => DatabaseHelper._(db);

  /// Stable local filename — never bumped manually across dictionary updates.
  static const String localDbName = 'linguaflow_dict.db';

  static const String prefShaKey = 'dict_db_sha256';
  static const String prefSchemaVersionKey = 'dict_db_schema_version';

  static final RegExp _legacyFilePattern = RegExp(
    r'^linguaflow_fts_v\d+\.db(-wal|-shm|-journal)?$',
  );
  static final RegExp _legacyVersionedDbPattern = RegExp(
    r'^linguaflow_fts_v(\d+)\.db$',
  );

  static const List<String> _requiredTables = [
    'entries',
    'senses',
    'examples',
    'word_forms',
    'entries_fts',
  ];

  // Single-flight lock so concurrent callers never race to copy/replace the DB.
  static Future<DatabaseHelper>? _openFuture;

  /// Opens the latest verified dictionary DB using single-flight locking.
  static Future<DatabaseHelper> openAssetDatabase({bool forceReplace = false}) {
    if (!forceReplace && _openFuture != null) {
      return _openFuture!;
    }
    final future = _openWithSelfHealing(forceReplace: forceReplace);
    _openFuture = future;
    future.whenComplete(() {
      if (identical(_openFuture, future)) {
        _openFuture = null;
      }
    });
    return future;
  }

  static Future<DatabaseHelper> _openWithSelfHealing({
    bool forceReplace = false,
  }) async {
    final dir = await getApplicationDocumentsDirectory();
    await Directory(dir.path).create(recursive: true);
    final prefs = await SharedPreferences.getInstance();
    final meta = await _loadDbMeta();

    Future<Uint8List> loadAssetBytes() async {
      final data = await rootBundle.load('assets/db/${meta.dbFile}');
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    }

    try {
      final db = await ensureLatestDatabaseInDirectory(
        dir: dir,
        meta: meta,
        prefs: prefs,
        loadAssetBytes: loadAssetBytes,
        forceReplace: forceReplace,
      );
      return DatabaseHelper._(db);
    } on SqliteException {
      if (forceReplace) rethrow;
      await prefs.remove(prefShaKey);
      await prefs.remove(prefSchemaVersionKey);
      final db = await ensureLatestDatabaseInDirectory(
        dir: dir,
        meta: meta,
        prefs: prefs,
        loadAssetBytes: loadAssetBytes,
        forceReplace: true,
      );
      return DatabaseHelper._(db);
    }
  }

  static Future<DbMeta> _loadDbMeta() async {
    try {
      final raw = await rootBundle.loadString('assets/db/db_meta.json');
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return DbMeta.fromJson(decoded);
      }
    } catch (_) {}
    return DbMeta.fallback;
  }

  /// Core atomic upgrade/migration/cleanup routine. Exposed for unit tests.
  @visibleForTesting
  static Future<Database> ensureLatestDatabaseInDirectory({
    required Directory dir,
    required DbMeta meta,
    required SharedPreferences prefs,
    required Future<Uint8List> Function() loadAssetBytes,
    bool forceReplace = false,
  }) async {
    await dir.create(recursive: true);
    final targetPath = p.join(dir.path, localDbName);
    final targetFile = File(targetPath);

    bool isUpToDate = false;
    if (!forceReplace && await targetFile.exists()) {
      final len = await targetFile.length();
      final sizeOk = meta.sizeBytes > 0 ? len == meta.sizeBytes : len > 0;
      final prefsSha = prefs.getString(prefShaKey) ?? '';
      final prefsVersion = prefs.getInt(prefSchemaVersionKey) ?? -1;
      final prefsOk =
          prefsVersion == meta.schemaVersion &&
          (meta.sha256.isEmpty || prefsSha == meta.sha256);

      if (sizeOk && prefsOk) {
        Database? probe;
        try {
          probe = sqlite3.open(targetPath);
          final uv =
              probe.select('PRAGMA user_version;').first.values.first as int;
          if (uv == meta.schemaVersion && _isSchemaHealthy(probe)) {
            isUpToDate = true;
          }
        } catch (_) {
          isUpToDate = false;
        } finally {
          probe?.close();
        }
      }
    }

    if (isUpToDate) {
      await _cleanupLegacyFiles(dir);
      return sqlite3.open(targetPath);
    }

    // 1. Migrate user flags (`is_favorite`, `is_learned`) from target or newest legacy DB
    final savedFlags = await _extractUserFlags(dir, targetPath);

    // 2. Remove stale SQLite sidecars before atomic swap
    await _deleteSidecars(targetPath);

    // 3. Write asset bytes to temp file and verify length
    final tmpPath = '$targetPath.tmp';
    final tmpFile = File(tmpPath);
    if (await tmpFile.exists()) {
      await tmpFile.delete();
    }
    final bytes = await loadAssetBytes();
    final sink = tmpFile.openWrite();
    sink.add(bytes);
    await sink.flush();
    await sink.close();

    final tmpLen = await tmpFile.length();
    if (meta.sizeBytes > 0 && tmpLen != meta.sizeBytes) {
      if (await tmpFile.exists()) {
        await tmpFile.delete();
      }
      throw StateError(
        'Dictionary temp file size mismatch: got $tmpLen, expected ${meta.sizeBytes}',
      );
    }

    // 4. Atomic swap into stable `linguaflow_dict.db`
    if (await targetFile.exists()) {
      try {
        await tmpFile.rename(targetPath);
      } catch (_) {
        await targetFile.delete();
        await tmpFile.rename(targetPath);
      }
    } else {
      await tmpFile.rename(targetPath);
    }
    await _deleteSidecars(targetPath);

    // 5. Open new DB, verify schema, re-apply user flags in a transaction
    final db = sqlite3.open(targetPath);
    if (!_isSchemaHealthy(db)) {
      db.close();
      throw StateError(
        'Newly copied dictionary DB failed schema integrity check',
      );
    }

    if (savedFlags.isNotEmpty) {
      db.execute('BEGIN IMMEDIATE;');
      try {
        final stmt = db.prepare('''
          UPDATE entries
          SET is_favorite = ?, is_learned = ?
          WHERE language_code = ? AND lower(headword) = ?;
          ''');
        for (final entry in savedFlags.entries) {
          final parts = entry.key.split('\t');
          if (parts.length != 2) continue;
          stmt.execute([
            entry.value.isFavorite ? 1 : 0,
            entry.value.isLearned ? 1 : 0,
            parts[0],
            parts[1],
          ]);
        }
        stmt.close();
        db.execute('COMMIT;');
      } catch (_) {
        db.execute('ROLLBACK;');
      }
    }

    // 6. Persist metadata LAST only after everything succeeded
    if (meta.sha256.isNotEmpty) {
      await prefs.setString(prefShaKey, meta.sha256);
    }
    await prefs.setInt(prefSchemaVersionKey, meta.schemaVersion);

    // 7. Dynamically clean up legacy `linguaflow_fts_v*.db*` and orphan `*.tmp`
    await _cleanupLegacyFiles(dir);
    return db;
  }

  static bool _isSchemaHealthy(Database db) {
    try {
      final tables = db
          .select("SELECT name FROM sqlite_master WHERE type='table';")
          .map((r) => r['name'] as String)
          .toSet();
      for (final req in _requiredTables) {
        if (!tables.contains(req)) return false;
      }
      final senseCols = db
          .select('PRAGMA table_info(senses);')
          .map((r) => r['name'] as String)
          .toSet();
      return senseCols.contains('source');
    } catch (_) {
      return false;
    }
  }

  static Future<Map<String, ({bool isFavorite, bool isLearned})>>
  _extractUserFlags(Directory dir, String targetPath) async {
    final candidates = <String>[];
    if (await File(targetPath).exists()) {
      candidates.add(targetPath);
    }

    final legacyMatches = <({int version, String path})>[];
    try {
      await for (final entity in dir.list()) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        final match = _legacyVersionedDbPattern.firstMatch(name);
        if (match != null) {
          final v = int.tryParse(match.group(1) ?? '') ?? 0;
          legacyMatches.add((version: v, path: entity.path));
        }
      }
    } catch (_) {}
    legacyMatches.sort((a, b) => b.version.compareTo(a.version));
    candidates.addAll(legacyMatches.map((m) => m.path));

    final flags = <String, ({bool isFavorite, bool isLearned})>{};
    for (final path in candidates) {
      Database? oldDb;
      try {
        oldDb = sqlite3.open(path, mode: OpenMode.readOnly);
        final cols = oldDb
            .select('PRAGMA table_info(entries);')
            .map((r) => r['name'] as String)
            .toSet();
        if (!cols.contains('headword') || !cols.contains('language_code')) {
          continue;
        }
        final hasFav = cols.contains('is_favorite');
        final hasLearned = cols.contains('is_learned');
        if (!hasFav && !hasLearned) continue;

        final whereParts = <String>[];
        if (hasFav) whereParts.add('is_favorite = 1');
        if (hasLearned) whereParts.add('is_learned = 1');
        final selFav = hasFav ? 'is_favorite' : '0 AS is_favorite';
        final selLearned = hasLearned ? 'is_learned' : '0 AS is_learned';

        final rows = oldDb.select('''
          SELECT language_code, lower(headword) AS hw, $selFav, $selLearned
          FROM entries
          WHERE ${whereParts.join(' OR ')};
          ''');
        for (final r in rows) {
          final key = '${r['language_code']}\t${r['hw']}';
          final prev = flags[key];
          final fav =
              ((r['is_favorite'] as int?) ?? 0) == 1 ||
              (prev?.isFavorite ?? false);
          final lrn =
              ((r['is_learned'] as int?) ?? 0) == 1 ||
              (prev?.isLearned ?? false);
          flags[key] = (isFavorite: fav, isLearned: lrn);
        }
      } catch (_) {
        // Skip unreadable or corrupt legacy file safely.
      } finally {
        oldDb?.close();
      }
    }
    return flags;
  }

  static Future<void> _deleteSidecars(String dbPath) async {
    for (final suffix in const ['-wal', '-shm', '-journal']) {
      final f = File('$dbPath$suffix');
      if (await f.exists()) {
        try {
          await f.delete();
        } catch (_) {}
      }
    }
  }

  static Future<void> _cleanupLegacyFiles(Directory dir) async {
    try {
      await for (final entity in dir.list()) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        if (_legacyFilePattern.hasMatch(name) || name.endsWith('.tmp')) {
          try {
            await entity.delete();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  static final RegExp _arabicDiacritics = RegExp(
    r'[\u064B-\u065F\u0670\u0640]',
  );

  /// Normalizes Arabic text for search: strips diacritics/tatweel and unifies
  /// أ/إ/آ→ا, ة→ه, ى→ي.
  static String normalizeArabic(String input) {
    return input
        .replaceAll(_arabicDiacritics, '')
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي')
        .trim();
  }

  /// Smart ranked search following Longman / DictBox ordering:
  /// 1) Exact `headword` match (handles multi-word phrasal verbs like `give up`)
  /// 2) `word_forms` inflection lemma match (`written` -> `write`)
  /// 3) Prefix match sorted by `frequency_rank ASC`
  /// 4) FTS5 match across `headword` and `arabic_normalized`
  List<EntrySummary> searchSmart(
    String query, {
    String? languageCode,
    String? cefrFilter,
    int limit = 60,
  }) {
    final q = query.trim();
    if (q.isEmpty) {
      final where = <String>[];
      final args = <Object?>[];
      if (languageCode != null) {
        where.add('language_code = ?');
        args.add(languageCode);
      }
      if (cefrFilter != null && cefrFilter.isNotEmpty) {
        where.add('cefr_level = ?');
        args.add(cefrFilter);
      }
      final sql = where.isEmpty
          ? 'SELECT * FROM entries ORDER BY frequency_rank ASC, id ASC LIMIT ?;'
          : 'SELECT * FROM entries WHERE ${where.join(' AND ')} ORDER BY frequency_rank ASC, id ASC LIMIT ?;';
      args.add(limit);
      return _db.select(sql, args).map((r) => _rowToSummary(r)).toList();
    }

    final seen = <int>{};
    final results = <EntrySummary>[];
    final qLower = q.toLowerCase();
    final qNorm = normalizeArabic(q);

    void addIfNew(EntrySummary item) {
      if (seen.add(item.id) && results.length < limit) {
        results.add(item);
      }
    }

    bool matchesFilters(EntrySummary s) {
      if (languageCode != null && s.languageCode != languageCode) return false;
      if (cefrFilter != null &&
          cefrFilter.isNotEmpty &&
          s.cefrLevel != cefrFilter) {
        return false;
      }
      return true;
    }

    // 1. Exact headword match
    final exactRows = _db.select(
      '''
      SELECT * FROM entries
      WHERE lower(headword) = ?
      ORDER BY frequency_rank ASC
      LIMIT 10;
      ''',
      [qLower],
    );
    for (final r in exactRows) {
      final s = _rowToSummary(r);
      if (matchesFilters(s)) addIfNew(s);
    }

    // 2. Inflection / word_forms lemma match (e.g., written -> write)
    final wfRows = _db.select(
      '''
      SELECT e.* FROM word_forms wf
      JOIN entries e ON e.id = wf.entry_id
      WHERE lower(wf.form) = ?
      ORDER BY e.frequency_rank ASC
      LIMIT 10;
      ''',
      [qLower],
    );
    for (final r in wfRows) {
      final s = _rowToSummary(r, matchedForm: qLower);
      if (matchesFilters(s)) addIfNew(s);
    }

    // 3. Prefix match ordered by frequency_rank ASC
    if (results.length < limit) {
      final prefixRows = _db.select(
        '''
        SELECT * FROM entries
        WHERE lower(headword) LIKE ?
        ORDER BY frequency_rank ASC, length(headword) ASC
        LIMIT ?;
        ''',
        ['$qLower%', limit],
      );
      for (final r in prefixRows) {
        final s = _rowToSummary(r);
        if (matchesFilters(s)) addIfNew(s);
      }
    }

    // 4. FTS5 search (handles Arabic normalized queries + multi-word hits)
    if (results.length < limit) {
      final safeFts = qNorm.replaceAll('"', '').trim();
      if (safeFts.isNotEmpty) {
        try {
          final ftsRows = _db.select(
            '''
            SELECT e.* FROM entries_fts f
            JOIN entries e ON e.id = f.rowid
            WHERE entries_fts MATCH ?
            ORDER BY e.frequency_rank ASC
            LIMIT ?;
            ''',
            ['"$safeFts"*', limit],
          );
          for (final r in ftsRows) {
            final s = _rowToSummary(r);
            if (matchesFilters(s)) addIfNew(s);
          }
        } catch (_) {}
      }
    }

    // 5. Fallback LIKE search for partial Arabic substrings
    if (results.isEmpty) {
      final likeRows = _db.select(
        '''
        SELECT * FROM entries
        WHERE arabic_normalized LIKE ? OR lower(headword) LIKE ?
        ORDER BY frequency_rank ASC
        LIMIT ?;
        ''',
        ['%$qNorm%', '%$qLower%', limit],
      );
      for (final r in likeRows) {
        final s = _rowToSummary(r);
        if (matchesFilters(s)) addIfNew(s);
      }
    }

    return results;
  }

  /// Fetches full relational detail (senses, examples, word_forms, phrasalVerbs).
  EntryDetail? getEntryDetail(int entryId) {
    final rows = _db.select('SELECT * FROM entries WHERE id = ? LIMIT 1;', [
      entryId,
    ]);
    if (rows.isEmpty) return null;
    final summary = _rowToSummary(rows.first);

    final senseRows = _db.select(
      '''
      SELECT * FROM senses
      WHERE entry_id = ?
      ORDER BY CASE source
        WHEN 'simple_wikt' THEN 0
        WHEN 'oewn_2026' THEN 1
        WHEN 'phrasal_verb' THEN 2
        ELSE 3
      END ASC, id ASC;
      ''',
      [entryId],
    );
    final senses = senseRows
        .map(
          (r) => SenseItem(
            id: r['id'] as int,
            enDefinition: (r['en_definition'] as String?) ?? '',
            arTranslation: (r['ar_translation'] as String?) ?? '',
            synonyms: _splitList((r['synonyms'] as String?) ?? ''),
            antonyms: _splitList((r['antonyms'] as String?) ?? ''),
            source:
                (r.containsKey('source') ? (r['source'] as String?) : null) ??
                'freedict',
          ),
        )
        .toList(growable: false);

    final exRows = _db.select(
      'SELECT * FROM examples WHERE entry_id = ? ORDER BY id ASC;',
      [entryId],
    );
    final examples = exRows
        .map(
          (r) => ExampleItem(
            id: r['id'] as int,
            sentence: (r['sentence'] as String?) ?? '',
            translation: (r['translation'] as String?) ?? '',
          ),
        )
        .toList(growable: false);

    final wfRows = _db.select(
      'SELECT form FROM word_forms WHERE entry_id = ? ORDER BY form ASC;',
      [entryId],
    );
    final forms = wfRows.map((r) => r['form'] as String).toList();

    final pvRows =
        summary.languageCode == 'en' &&
            summary.partOfSpeech != 'phrasal verb' &&
            !summary.headword.contains(' ')
        ? _db.select(
            '''
            SELECT * FROM entries
            WHERE language_code = 'en'
              AND part_of_speech = 'phrasal verb'
              AND lower(headword) LIKE ?
            ORDER BY headword ASC
            LIMIT 12;
            ''',
            ['${summary.headword.toLowerCase()} %'],
          )
        : const <Row>[];
    final phrasalVerbs = pvRows.map((r) => _rowToSummary(r)).toList();

    return EntryDetail(
      summary: summary,
      senses: senses,
      examples: examples,
      wordForms: forms,
      phrasalVerbs: phrasalVerbs,
    );
  }

  int insertEntry({
    required String languageCode,
    required String headword,
    String ipaUs = '',
    String ipaUk = '',
    String partOfSpeech = 'word',
    String cefrLevel = '',
    required String arabicSummary,
    String example = '',
  }) {
    final norm = normalizeArabic(arabicSummary);
    _db.execute(
      '''
      INSERT INTO entries
        (language_code, headword, ipa_us, ipa_uk, part_of_speech, cefr_level, frequency_rank, arabic_summary, arabic_normalized, is_learned, is_favorite)
      VALUES (?, ?, ?, ?, ?, ?, 999999, ?, ?, 0, 0);
      ''',
      [
        languageCode,
        headword,
        ipaUs,
        ipaUk,
        partOfSpeech,
        cefrLevel,
        arabicSummary,
        norm,
      ],
    );
    final id = _db.lastInsertRowId;
    if (example.trim().isNotEmpty) {
      _db.execute(
        'INSERT INTO examples (entry_id, sentence, translation) VALUES (?, ?, ?);',
        [id, example.trim(), ''],
      );
    }
    return id;
  }

  void toggleFavorite(int id, bool fav) {
    _db.execute('UPDATE entries SET is_favorite = ? WHERE id = ?;', [
      fav ? 1 : 0,
      id,
    ]);
  }

  void setLearned(int id, bool learned) {
    _db.execute('UPDATE entries SET is_learned = ? WHERE id = ?;', [
      learned ? 1 : 0,
      id,
    ]);
  }

  int countEntries() {
    return _db.select('SELECT COUNT(*) AS c FROM entries;').first['c'] as int;
  }

  /// Returns counts of Oxford/CEFR levels: level -> (total, learned).
  Map<String, ({int total, int learned})> getOxfordStats() {
    final rows = _db.select('''
      SELECT cefr_level,
             COUNT(*) AS total,
             SUM(CASE WHEN is_learned = 1 THEN 1 ELSE 0 END) AS learned
      FROM entries
      WHERE cefr_level != ''
      GROUP BY cefr_level;
    ''');
    final out = <String, ({int total, int learned})>{};
    for (final r in rows) {
      final level = r['cefr_level'] as String;
      out[level] = (
        total: r['total'] as int,
        learned: (r['learned'] as int?) ?? 0,
      );
    }
    return out;
  }

  /// Returns `(maskedSentence, matchedForm)` if [targetWord] or any of its
  /// [forms] appears in [sentence] (case-insensitive word-boundary match).
  /// Returns `null` when no form matches.
  static ({String masked, String matchedForm})? maskWordInSentence(
    String sentence,
    String targetWord, {
    List<String> forms = const [],
  }) {
    final candidates =
        <String>{
            targetWord.trim(),
            ...forms.map((f) => f.trim()),
          }.where((w) => w.isNotEmpty).toList()
          ..sort((a, b) => b.length.compareTo(a.length));

    for (final form in candidates) {
      final rx = RegExp(
        r'\b' + RegExp.escape(form) + r'\b',
        caseSensitive: false,
      );
      final match = rx.firstMatch(sentence);
      if (match != null) {
        final matched = match.group(0)!;
        final masked = sentence.replaceFirst(rx, '_____');
        return (masked: masked, matchedForm: matched);
      }
    }
    return null;
  }

  /// Fetches dictionary entries that have contextual examples (prioritizing
  /// translated Tatoeba sentences) along with their word forms for Cloze quiz.
  List<({EntrySummary entry, ExampleItem example, List<String> forms})>
  getClozeCandidates({String? cefrLevel, int limit = 40}) {
    final where = <String>["e.language_code = 'en'"];
    final args = <Object?>[];
    if (cefrLevel != null && cefrLevel.isNotEmpty) {
      where.add('e.cefr_level = ?');
      args.add(cefrLevel);
    } else {
      where.add("e.cefr_level IN ('A1', 'A2', 'B1', 'B2')");
    }
    args.add(limit);

    final rows = _db.select('''
      SELECT e.*, ex.id AS ex_id, ex.sentence AS ex_sentence, ex.translation AS ex_translation
      FROM entries e
      JOIN examples ex ON ex.entry_id = e.id
      WHERE ${where.join(' AND ')}
        AND length(e.headword) >= 2
      ORDER BY (CASE WHEN ex.translation != '' THEN 0 ELSE 1 END) ASC,
               RANDOM()
      LIMIT ?;
      ''', args);

    final out =
        <({EntrySummary entry, ExampleItem example, List<String> forms})>[];
    for (final r in rows) {
      final entry = _rowToSummary(r);
      final forms = _db
          .select('SELECT form FROM word_forms WHERE entry_id = ?;', [entry.id])
          .map((fr) => fr['form'] as String)
          .toList(growable: false);
      out.add((
        entry: entry,
        example: ExampleItem(
          id: r['ex_id'] as int,
          sentence: r['ex_sentence'] as String,
          translation: (r['ex_translation'] as String?) ?? '',
        ),
        forms: forms,
      ));
    }
    return out;
  }

  List<String> getWordFormsForHeadword(String headword) {
    final rows = _db.select(
      '''
      SELECT wf.form FROM word_forms wf
      JOIN entries e ON e.id = wf.entry_id
      WHERE lower(e.headword) = ?
      LIMIT 20;
      ''',
      [headword.trim().toLowerCase()],
    );
    return rows.map((r) => r['form'] as String).toList(growable: false);
  }

  List<String> getRandomDistractorHeadwords({
    required String exclude,
    String languageCode = 'en',
    int count = 3,
  }) {
    final rows = _db.select(
      '''
      SELECT headword FROM entries
      WHERE language_code = ?
        AND lower(headword) != ?
        AND cefr_level IN ('A1', 'A2', 'B1', 'B2')
      ORDER BY RANDOM()
      LIMIT ?;
      ''',
      [languageCode, exclude.trim().toLowerCase(), count],
    );
    return rows.map((r) => r['headword'] as String).toList(growable: false);
  }

  /// Queries Oxford / CEFR vocabulary sorted by frequency rank.
  List<EntrySummary> getOxfordEntries({
    String? cefrLevel,
    String query = '',
    bool onlyUnlearned = false,
    bool onlyFavorites = false,
    int limit = 150,
    int offset = 0,
  }) {
    final where = <String>[];
    final args = <Object?>[];

    if (cefrLevel != null && cefrLevel.isNotEmpty) {
      where.add('cefr_level = ?');
      args.add(cefrLevel);
    } else {
      where.add("cefr_level IN ('A1', 'A2', 'B1', 'B2', 'C1')");
    }

    if (onlyUnlearned) {
      where.add('is_learned = 0');
    }
    if (onlyFavorites) {
      where.add('is_favorite = 1');
    }

    final q = query.trim();
    if (q.isNotEmpty) {
      final norm = normalizeArabic(q);
      where.add('(lower(headword) LIKE ? OR arabic_normalized LIKE ?)');
      args.addAll(['%${q.toLowerCase()}%', '%$norm%']);
    }

    args.addAll([limit, offset]);
    final sql =
        '''
      SELECT * FROM entries
      WHERE ${where.join(' AND ')}
      ORDER BY frequency_rank ASC, headword ASC
      LIMIT ? OFFSET ?;
    ''';
    return _db.select(sql, args).map((r) => _rowToSummary(r)).toList();
  }

  List<String> _splitList(String raw) {
    return raw
        .split(RegExp(r'[,;|]'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
  }

  EntrySummary _rowToSummary(Row r, {String? matchedForm}) => EntrySummary(
    id: r['id'] as int,
    languageCode: r['language_code'] as String,
    headword: r['headword'] as String,
    ipaUs: (r['ipa_us'] as String?) ?? '',
    ipaUk: (r['ipa_uk'] as String?) ?? '',
    partOfSpeech: (r['part_of_speech'] as String?) ?? 'word',
    cefrLevel: (r['cefr_level'] as String?) ?? '',
    frequencyRank: (r['frequency_rank'] as int?) ?? 999999,
    arabicSummary: r['arabic_summary'] as String,
    isLearned: (r['is_learned'] as int) == 1,
    isFavorite: (r['is_favorite'] as int) == 1,
    matchedForm: matchedForm,
  );

  void close() => _db.close();
}
