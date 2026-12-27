# LinguaFlow — Interactive Language Learning & Smart Dictionary App

**CodeAlpha Mobile App Development Internship — Task 4**

An offline-first, bilingual (**Arabic RTL + English LTR**) interactive language learning and dictionary app built with **Flutter**, **Riverpod**, **SQLite (`sqlite3`)**, **`just_audio`**, **`flutter_tts`**, and Material **`animations`**.

## Key Features

### 1. Massive Offline Relational Dictionary (`linguaflow.db` v5)
- **93,546 dictionary entries** (`33.53 MB` bundled SQLite + FTS5) with automatic SHA-256 & `PRAGMA user_version` verification (`assets/db/db_meta.json`).
- **Atomic Database Upgrades:** Safe single-flight migration into a stable local file (`linguaflow_dict.db`), preserving `is_favorite` and `is_learned` flags, cleaning legacy `linguaflow_fts_v*.db` files, and self-healing on corruption.
- **Rich Sources Merged:**
  - **110,400 senses** (`Simple English Wiktionary`: 53,277 · `Open English WordNet 2026`: 54,576 · `FreeDict`: 2,547)
  - **41,856 example sentences** (prioritizing **Tatoeba `eng-ara`** bilingual pairs)
  - **92,437 word inflections (`word_forms`)** for lemmatized smart search (e.g., searching `written` finds `write`)
  - **346 common phrasal verbs** with cross-linked detail views
  - **US/UK IPA pronunciations** (50,445 US · 52,338 UK)
- **Clean Dictionary Search UX:** Starts with an empty focused field, showing **Recent Search History** (deduplicated, capped at 25 in `LinguaDatabase`), sample chips, CEFR filters, and online fallback API.
- **Word Detail Screen:** Longman/DictBox-inspired layout with `Phrasal Verb` and source badges (`Simple` / `WordNet`), **Tap-to-Lookup** bottom sheet on definition words, related phrasal verbs, and one-tap **Add to SM-2 Review Deck**.

### 2. Oxford 3000 / 5000 Hub
- Dedicated **Oxford 3000/5000** explorer (`5,906` CEFR-tagged entries across `A1`, `A2`, `B1`, `B2`, `C1`, and `Top 3000`).
- Level chips, progress bar, unlearned/favorites filters, and direct flashcard deck launching.

### 3. SM-2 Spaced Repetition System
- Pure Dart **`Sm2Scheduler`** supporting Anki-style ratings: **Again**, **Hard**, **Good**, and **Easy** (with `ease_factor >= 1.3`, in-session requeue on *Again*, and localized interval previews).
- User review schedules and search history live in **`LinguaDatabase`** (separate from dictionary assets) so user progress survives future dictionary upgrades.
- **Home Daily Review Card:** Displays due count, learning/mastered breakdown, and quick-launch button.
- **132 Curated Learning Cards** across 3 target languages (**English**: 60, **Hindi**: 36, **Spanish**: 36) and 6 categories.

### 4. Smart Quizzes
- Configurable quiz setup allowing selection of **word source** (Current Lesson, Saved Dictionary/Review Cards, or Oxford `A1`–`B2`) and **question mode**:
  - **Multiple Choice (MCQ)** with same-language distractors from `linguaflow_dict.db`
  - **Listening Quiz** with hidden word, US/UK replay, and `0.5x` slow playback
  - **Cloze (Fill-in-the-Blank)** built from Tatoeba examples and `word_forms` inflections (`maskWordInSentence`) with optional translation hint and full-sentence audio playback.

### 5. Hybrid Pronunciation Engine
- Real human **MP3 audio** playback & local caching (`just_audio` + Free Dictionary API) for single English words (with `0.65x` slow mode).
- Automatic fallback to **`com.google.android.tts`** (preferring neural/wavenet voices) for sentences and offline use, configured with `<queries>` in `AndroidManifest.xml`.

### 6. Editorial UI & Native Transitions
- Refined light/dark editorial palette (warm parchment `#FAF9F5` / obsidian `#181715`, terracotta `#CC785C`, editorial teal `#2A9D8F`) with full **Arabic RTL / English LTR** support.
- Smooth transitions powered by **`animations`**: `OpenContainer` (`fadeThrough`) on hub cards, `SharedAxisTransition` (`horizontal`) across tabs/flashcards/quiz steps, and deterministic `Hero` elements into word details.

## Tech Stack
- Flutter · Dart · Material 3
- Riverpod (`flutter_riverpod`)
- SQLite (`sqlite3` + `sqlite3_flutter_libs` + FTS5)
- Audio (`just_audio` + `flutter_tts`)
- Animations (`animations`)
- Local Preferences (`shared_preferences`)

## Project Structure
- `lib/database/database_helper.dart` — Atomic dictionary loader, FTS5 smart search, Oxford queries, Cloze masking
- `lib/core/database/lingua_database.dart` — User progress, SM-2 review deck, 132 seeded cards, search history
- `lib/services/sm2_scheduler.dart` — Pure Dart SM-2 spaced repetition engine
- `lib/services/tts_service.dart` — Hybrid cached MP3 + Google Neural TTS audio service
- `lib/screens/` — Dictionary Search, Word Detail, Oxford Hub
- `lib/features/learning/presentation/` — Flashcards (with SM-2 mode) & Smart Quiz
- `scripts/build_massive_dict.py` — Dictionary builder script generating `linguaflow.db` & `db_meta.json`

## Verification & Build
```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release --split-per-abi
```

**Latest Verified Status:**
- `flutter analyze --no-pub`: **0 issues**
- `flutter test --no-pub`: **7/7 passed**
- Release APK (`arm64-v8a`): `33.51 MB`
