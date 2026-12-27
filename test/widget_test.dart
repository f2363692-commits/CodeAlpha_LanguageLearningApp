import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:linguaflow/core/database/lingua_database.dart';
import 'package:linguaflow/database/database_helper.dart';
import 'package:linguaflow/features/learning/domain/models.dart';
import 'package:linguaflow/features/learning/presentation/lingua_providers.dart';
import 'package:linguaflow/features/learning/presentation/quiz_screen.dart';
import 'package:linguaflow/main.dart';
import 'package:linguaflow/services/sm2_scheduler.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  test('LinguaDatabase seeds EN/HI/ES cards, custom CRUD & XP/streak', () {
    final db = LinguaDatabase.inMemory();
    addTearDown(db.close);

    expect(db.getCards(language: TargetLanguage.english), isNotEmpty);
    expect(db.getCards(language: TargetLanguage.hindi), isNotEmpty);
    expect(db.getCards(language: TargetLanguage.spanish), isNotEmpty);

    // Master one card -> XP + streak
    final first = db.getCards(language: TargetLanguage.english).first;
    db.toggleMastered(first.id, true);
    var stats = db.computeStats(TargetLanguage.english);
    expect(stats.masteredCount, 1);
    expect(stats.totalXp, 15);
    expect(stats.streakDays, 1);

    // Add & delete custom card
    db.addCustomCard(
      language: TargetLanguage.english,
      category: LessonCategory.workTech,
      term: 'Architecture',
      translationAr: 'معمارية البرمجيات',
    );
    final custom = db
        .getCards(language: TargetLanguage.english, query: 'Architecture')
        .first;
    expect(custom.isCustom, isTrue);
    db.deleteCustomCard(custom.id);
    expect(
      db.getCards(language: TargetLanguage.english, query: 'Architecture'),
      isEmpty,
    );

    // Quiz generation & save history
    final qs = generateQuizQuestions(
      db.getCards(language: TargetLanguage.english),
      maxQuestions: 4,
    );
    expect(qs.length, 4);
    db.saveQuizResult(
      language: TargetLanguage.english,
      categoryId: 'all',
      score: 4,
      total: 4,
    );
    expect(db.getQuizHistory().length, 1);
    stats = db.computeStats(TargetLanguage.english);
    expect(stats.averageAccuracy, closeTo(1.0, 0.01));
  });

  testWidgets('LinguaFlowApp RTL flows: language switch, flashcards & quiz', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({'lingua.ui_ar': true});
    final prefs = await SharedPreferences.getInstance();
    final db = LinguaDatabase.inMemory();
    addTearDown(db.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          linguaDatabaseProvider.overrideWithValue(db),
        ],
        child: const LinguaFlowApp(),
      ),
    );
    await tester.pumpAndSettle();

    // Switch target language to Hindi
    await tester.tap(find.byKey(const Key('lang_chip_hi')));
    await tester.pumpAndSettle();
    expect(find.textContaining('الهندية'), findsWidgets);

    // Start Daily Lesson Flashcards -> Show Answer -> Next -> Back
    await tester.tap(find.byKey(const Key('start_daily_lesson_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('flashcard_translation_text')), findsNothing);
    await tester.tap(find.byKey(const Key('flashcard_show_answer_btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('flashcard_translation_text')), findsOneWidget);
    await tester.tap(find.byKey(const Key('flashcard_next_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    // Navigate to Quiz tab & launch Full Quiz
    await tester.tap(find.text('الاختبارات'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('start_mixed_quiz_tile')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('quiz_option_0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('quiz_next_btn')), findsOneWidget);
  });

  test(
    'DatabaseHelper relational smart search, word_forms & Arabic normalization',
    () {
      expect(
        DatabaseHelper.normalizeArabic('إِنْجازٌ كِتابَةُ'),
        'انجاز كتابه',
      );

      final mem = sqlite3.openInMemory();
      mem.execute('''
      CREATE TABLE entries (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        language_code TEXT NOT NULL,
        headword TEXT NOT NULL,
        ipa_us TEXT NOT NULL DEFAULT '',
        ipa_uk TEXT NOT NULL DEFAULT '',
        part_of_speech TEXT NOT NULL DEFAULT 'word',
        cefr_level TEXT NOT NULL DEFAULT '',
        frequency_rank INTEGER NOT NULL DEFAULT 999999,
        arabic_summary TEXT NOT NULL,
        arabic_normalized TEXT NOT NULL,
        is_learned INTEGER NOT NULL DEFAULT 0,
        is_favorite INTEGER NOT NULL DEFAULT 0
      );
      CREATE TABLE senses (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        entry_id INTEGER NOT NULL,
        en_definition TEXT NOT NULL DEFAULT '',
        ar_translation TEXT NOT NULL DEFAULT '',
        synonyms TEXT NOT NULL DEFAULT '',
        antonyms TEXT NOT NULL DEFAULT '',
        source TEXT NOT NULL DEFAULT 'freedict'
      );
      CREATE TABLE examples (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        entry_id INTEGER NOT NULL,
        sentence TEXT NOT NULL,
        translation TEXT NOT NULL DEFAULT ''
      );
      CREATE TABLE word_forms (
        form TEXT NOT NULL,
        entry_id INTEGER NOT NULL,
        PRIMARY KEY (form, entry_id)
      );
      CREATE VIRTUAL TABLE entries_fts USING fts5(
        headword,
        arabic_normalized,
        content='entries',
        content_rowid='id'
      );
      CREATE TRIGGER entries_ai AFTER INSERT ON entries BEGIN
        INSERT INTO entries_fts(rowid, headword, arabic_normalized)
        VALUES (new.id, new.headword, new.arabic_normalized);
      END;
    ''');

      final helper = DatabaseHelper.fromDatabase(mem);
      addTearDown(helper.close);

      final goId = helper.insertEntry(
        languageCode: 'en',
        headword: 'go',
        ipaUs: '/ɡoʊ/',
        ipaUk: '/ɡəʊ/',
        partOfSpeech: 'verb',
        cefrLevel: 'A1',
        arabicSummary: 'يذهب',
        example: 'I go to school every day.',
      );
      mem.execute('INSERT INTO word_forms (form, entry_id) VALUES (?, ?);', [
        'went',
        goId,
      ]);
      mem.execute(
        'INSERT INTO senses (entry_id, en_definition, ar_translation, synonyms, antonyms) VALUES (?, ?, ?, ?, ?);',
        [
          goId,
          'to move from one place to another',
          'ينتقل أو يذهب',
          'leave, travel',
          'stay',
        ],
      );

      final wfHits = helper.searchSmart('went');
      expect(wfHits, isNotEmpty);
      expect(wfHits.first.headword, 'go');
      expect(wfHits.first.matchedForm, 'went');

      final detail = helper.getEntryDetail(goId);
      expect(detail, isNotNull);
      expect(detail!.senses.first.synonyms, ['leave', 'travel']);
      expect(detail.examples.first.sentence, 'I go to school every day.');
      expect(detail.wordForms, ['went']);

      helper.toggleFavorite(goId, true);
      expect(helper.getEntryDetail(goId)!.summary.isFavorite, isTrue);

      final oxStats = helper.getOxfordStats();
      expect(oxStats['A1']?.total, 1);
      expect(oxStats['A1']?.learned, 0);
      final oxHits = helper.getOxfordEntries(cefrLevel: 'A1');
      expect(oxHits.length, 1);
      expect(oxHits.first.headword, 'go');
      helper.setLearned(goId, true);
      expect(helper.getOxfordStats()['A1']?.learned, 1);
      expect(
        helper.getOxfordEntries(cefrLevel: 'A1', onlyUnlearned: true),
        isEmpty,
      );

      // Test phrasal verb lookup & related phrasal verbs on base verb
      final giveId = helper.insertEntry(
        languageCode: 'en',
        headword: 'give',
        partOfSpeech: 'verb',
        cefrLevel: 'A1',
        arabicSummary: 'يعطي',
      );
      final giveUpId = helper.insertEntry(
        languageCode: 'en',
        headword: 'give up',
        partOfSpeech: 'phrasal verb',
        arabicSummary: 'يستسلم',
        example: 'Never give up on your dreams.',
      );
      mem.execute(
        'INSERT INTO senses (entry_id, en_definition, ar_translation, synonyms, antonyms, source) VALUES (?, ?, ?, ?, ?, ?);',
        [giveUpId, 'formal wordnet def', '', 'quit', '', 'oewn_2026'],
      );
      mem.execute(
        'INSERT INTO senses (entry_id, en_definition, ar_translation, synonyms, antonyms, source) VALUES (?, ?, ?, ?, ?, ?);',
        [giveUpId, 'simple stop trying', '', 'quit', '', 'simple_wikt'],
      );

      final pvHits = helper.searchSmart('give up');
      expect(pvHits, isNotEmpty);
      expect(pvHits.first.headword, 'give up');
      expect(pvHits.first.partOfSpeech, 'phrasal verb');

      final pvDetail = helper.getEntryDetail(giveUpId)!;
      expect(pvDetail.senses.first.source, 'simple_wikt');
      expect(pvDetail.senses.last.source, 'oewn_2026');

      final giveDetail = helper.getEntryDetail(giveId)!;
      expect(giveDetail.phrasalVerbs.map((e) => e.headword), ['give up']);

      // Test written -> write inflection lookup
      final writeId = helper.insertEntry(
        languageCode: 'en',
        headword: 'write',
        partOfSpeech: 'verb',
        cefrLevel: 'A1',
        arabicSummary: 'يكتب',
      );
      mem.execute('INSERT INTO word_forms (form, entry_id) VALUES (?, ?);', [
        'written',
        writeId,
      ]);
      final writtenHits = helper.searchSmart('written');
      expect(writtenHits.any((e) => e.headword == 'write'), isTrue);
    },
  );

  test(
    'Atomic DB upgrade migrates flags, cleans legacy files & matches db_meta.json',
    () async {
      final tmpDir = await Directory.systemTemp.createTemp('linguaflow_test_');
      addTearDown(() async {
        if (await tmpDir.exists()) {
          await tmpDir.delete(recursive: true);
        }
      });

      // 1. Seed fake legacy versioned files + sidecars + orphan .tmp
      final v2 = File(p.join(tmpDir.path, 'linguaflow_fts_v2.db'));
      final v3 = File(p.join(tmpDir.path, 'linguaflow_fts_v3.db'));
      final v4 = File(p.join(tmpDir.path, 'linguaflow_fts_v4.db'));
      final v4Wal = File(p.join(tmpDir.path, 'linguaflow_fts_v4.db-wal'));
      final v4Shm = File(p.join(tmpDir.path, 'linguaflow_fts_v4.db-shm'));
      final orphanTmp = File(p.join(tmpDir.path, 'old.tmp'));
      await v2.writeAsString('dummy-v2');
      await v3.writeAsString('dummy-v3');
      await v4Wal.writeAsString('wal');
      await v4Shm.writeAsString('shm');
      await orphanTmp.writeAsString('tmp');

      // Populate legacy v4 DB with user favorite & learned flags
      final legacyDb = sqlite3.open(v4.path);
      legacyDb.execute('''
        CREATE TABLE entries (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          language_code TEXT NOT NULL,
          headword TEXT NOT NULL,
          is_learned INTEGER NOT NULL DEFAULT 0,
          is_favorite INTEGER NOT NULL DEFAULT 0
        );
        INSERT INTO entries (language_code, headword, is_learned, is_favorite)
        VALUES ('en', 'book', 1, 1), ('en', 'give up', 0, 1);
      ''');
      legacyDb.close();

      // 2. Load real asset DB & db_meta.json from disk
      final metaJson =
          jsonDecode(await File('assets/db/db_meta.json').readAsString())
              as Map<String, dynamic>;
      final meta = DbMeta.fromJson(metaJson);
      final assetBytes = Uint8List.fromList(
        await File('assets/db/${meta.dbFile}').readAsBytes(),
      );

      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      // 3. Run atomic upgrade
      final newDb = await DatabaseHelper.ensureLatestDatabaseInDirectory(
        dir: tmpDir,
        meta: meta,
        prefs: prefs,
        loadAssetBytes: () async => assetBytes,
      );
      addTearDown(newDb.close);

      // Verify legacy cleanup kept only linguaflow_dict.db
      final remaining = tmpDir
          .listSync()
          .whereType<File>()
          .map((f) => p.basename(f.path))
          .toList();
      expect(remaining, contains(DatabaseHelper.localDbName));
      expect(await v2.exists(), isFalse);
      expect(await v3.exists(), isFalse);
      expect(await v4.exists(), isFalse);
      expect(await v4Wal.exists(), isFalse);
      expect(await v4Shm.exists(), isFalse);
      expect(await orphanTmp.exists(), isFalse);

      // Verify PRAGMA user_version & `source` column
      final uv = newDb.select('PRAGMA user_version;').first.values.first as int;
      expect(uv, meta.schemaVersion);
      final senseCols = newDb
          .select('PRAGMA table_info(senses);')
          .map((r) => r['name'] as String)
          .toSet();
      expect(senseCols.contains('source'), isTrue);

      // Verify prefs persisted
      expect(prefs.getString(DatabaseHelper.prefShaKey), meta.sha256);
      expect(
        prefs.getInt(DatabaseHelper.prefSchemaVersionKey),
        meta.schemaVersion,
      );

      // Verify user flags migrated + real searches work
      final helper = DatabaseHelper.fromDatabase(newDb);
      final bookHits = helper.searchSmart('book');
      expect(bookHits, isNotEmpty);
      expect(bookHits.first.isLearned, isTrue);
      expect(bookHits.first.isFavorite, isTrue);

      final giveUpHits = helper.searchSmart('give up');
      expect(giveUpHits, isNotEmpty);
      expect(giveUpHits.first.isFavorite, isTrue);

      final writtenHits = helper.searchSmart('written');
      expect(writtenHits.any((e) => e.headword == 'write'), isTrue);
    },
  );

  test('Sm2Scheduler handles all 4 ratings and enforces easeFactor >= 1.3', () {
    const t0 = 1700000000000;

    // Good progression: 1 day -> 6 days -> round(6 * 2.5) = 15 days
    final g1 = Sm2Scheduler.schedule(
      repetitions: 0,
      easeFactor: 2.5,
      intervalDays: 0,
      rating: ReviewRating.good,
      nowMs: t0,
    );
    expect(g1.repetitions, 1);
    expect(g1.intervalDays, 1);
    expect(g1.requeueInSession, isFalse);

    final g2 = Sm2Scheduler.schedule(
      repetitions: g1.repetitions,
      easeFactor: g1.easeFactor,
      intervalDays: g1.intervalDays,
      rating: ReviewRating.good,
      nowMs: t0,
    );
    expect(g2.repetitions, 2);
    expect(g2.intervalDays, 6);

    final g3 = Sm2Scheduler.schedule(
      repetitions: g2.repetitions,
      easeFactor: g2.easeFactor,
      intervalDays: g2.intervalDays,
      rating: ReviewRating.good,
      nowMs: t0,
    );
    expect(g3.repetitions, 3);
    expect(g3.intervalDays, 15);

    // Easy first time -> 4 days, easeFactor +0.15
    final e1 = Sm2Scheduler.schedule(
      repetitions: 0,
      easeFactor: 2.5,
      intervalDays: 0,
      rating: ReviewRating.easy,
      nowMs: t0,
    );
    expect(e1.intervalDays, 4);
    expect(e1.easeFactor, closeTo(2.65, 0.001));

    // Hard after 10 days -> round(10 * 1.2) = 12, easeFactor -0.15
    final h = Sm2Scheduler.schedule(
      repetitions: 2,
      easeFactor: 2.5,
      intervalDays: 10,
      rating: ReviewRating.hard,
      nowMs: t0,
    );
    expect(h.intervalDays, 12);
    expect(h.easeFactor, closeTo(2.35, 0.001));

    // Again resets repetitions, requeues in session, and floors EF at 1.3
    final a = Sm2Scheduler.schedule(
      repetitions: 4,
      easeFactor: 1.35,
      intervalDays: 30,
      rating: ReviewRating.again,
      nowMs: t0,
    );
    expect(a.repetitions, 0);
    expect(a.requeueInSession, isTrue);
    expect(a.easeFactor, greaterThanOrEqualTo(1.3));
    expect(a.easeFactor, closeTo(1.3, 0.001));
  });

  test(
    'LinguaDatabase SM-2 deck deduplication, due cards & search_history cap 25',
    () {
      final db = LinguaDatabase.inMemory();
      addTearDown(db.close);

      final added1 = db.upsertCardFromDictionary(
        languageCode: 'en',
        headword: 'Serendipity',
        translationAr: 'صدفة سعيدة',
        ipa: '/ˌsɛrənˈdɪpɪti/',
        example: 'Finding this book was pure serendipity.',
      );
      final added2 = db.upsertCardFromDictionary(
        languageCode: 'en',
        headword: 'serendipity',
        translationAr: 'صدفة سعيدة',
      );
      expect(added1, isTrue);
      expect(added2, isFalse);
      expect(db.isWordInReviewDeck('en', 'serendipity'), isTrue);

      final due = db.getDueCards(languageCode: 'en', limit: 100);
      expect(due.any((c) => c.term.toLowerCase() == 'serendipity'), isTrue);

      final stats = db.getReviewStats();
      expect(stats.dueCount, greaterThan(0));

      // Search history dedupe + max 25 items cap
      for (var i = 1; i <= 30; i++) {
        db.addSearchHistory('word_$i', languageCode: 'en');
      }
      db.addSearchHistory('word_10', languageCode: 'en');
      final hist = db.getSearchHistory();
      expect(hist.length, 25);
      expect(hist.first.query, 'word_10');
      expect(hist.where((h) => h.query == 'word_10').length, 1);

      db.deleteSearchHistoryItem(hist.first.id);
      expect(db.getSearchHistory().length, 24);
      db.clearSearchHistory();
      expect(db.getSearchHistory(), isEmpty);
    },
  );

  test('maskWordInSentence masks base words and inflections accurately', () {
    final m1 = DatabaseHelper.maskWordInSentence(
      'This book was written by a famous author.',
      'write',
      forms: ['wrote', 'written', 'writing'],
    );
    expect(m1, isNotNull);
    expect(m1!.matchedForm, 'written');
    expect(m1.masked, 'This book was _____ by a famous author.');

    final m2 = DatabaseHelper.maskWordInSentence(
      'I bought three Books yesterday.',
      'book',
      forms: ['books', 'booked'],
    );
    expect(m2, isNotNull);
    expect(m2!.matchedForm, 'Books');
    expect(m2.masked, 'I bought three _____ yesterday.');

    expect(DatabaseHelper.maskWordInSentence('The cat sleeps.', 'dog'), isNull);
  });
}
