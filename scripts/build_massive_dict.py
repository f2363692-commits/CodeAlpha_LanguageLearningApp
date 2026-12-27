#!/usr/bin/env python3
"""
LinguaFlow Relational Learner Dictionary ETL (Longman + DictBox style).
Builds `assets/db/linguaflow.db` with:
  - entries       (headword, ipa_us, ipa_uk, pos, cefr_level, frequency_rank, arabic_summary, arabic_normalized)
  - senses        (en_definition, ar_translation, synonyms, antonyms)
  - examples      (sentence, translation)
  - word_forms    (form -> entry_id: irregular verbs, plurals, inflections)
  - entries_fts   (SQLite FTS5 over headword + arabic_normalized)
  - quiz_results  & user_progress
"""

import json
import re
import sqlite3
import xml.etree.ElementTree as ET
from pathlib import Path

from build_dictionary_db import SEED_ENTRIES

ROOT = Path(__file__).resolve().parent.parent
RAW = Path(__file__).resolve().parent / "raw_data"
OUT_DB = ROOT / "assets" / "db" / "linguaflow.db"

AR_DIACRITICS = re.compile(r"[\u064B-\u065F\u0670\u0640]")


def normalize_arabic(text: str) -> str:
    if not text:
        return ""
    s = AR_DIACRITICS.sub("", text)
    s = s.replace("أ", "ا").replace("إ", "ا").replace("آ", "ا")
    s = s.replace("ة", "ه").replace("ى", "ي").replace("ؤ", "و").replace("ئ", "ي")
    return re.sub(r"\s+", " ", s).strip().lower()


def strip_tag(tag: str) -> str:
    return tag.split("}", 1)[-1] if "}" in tag else tag


def load_ipa(path: Path) -> dict[str, str]:
    out: dict[str, str] = {}
    if not path.exists():
        return out
    with path.open("r", encoding="utf-8", errors="ignore") as f:
        for line in f:
            parts = line.rstrip("\n").split("\t")
            if len(parts) >= 2:
                word = parts[0].strip().lower()
                ipa = parts[1].split(",")[0].strip()
                if word and ipa and word not in out:
                    out[word] = ipa
    return out


def load_freq(path: Path) -> dict[str, int]:
    out: dict[str, int] = {}
    if not path.exists():
        return out
    with path.open("r", encoding="utf-8", errors="ignore") as f:
        for rank, line in enumerate(f, start=1):
            parts = line.strip().split()
            if parts:
                w = parts[0].lower()
                out.setdefault(w, rank)
    return out


def load_word_set(path: Path) -> set[str]:
    out: set[str] = set()
    if not path.exists():
        return out
    with path.open("r", encoding="utf-8", errors="ignore") as f:
        for line in f:
            w = line.strip().lower()
            if w:
                out.add(w)
    return out


def parse_freedict_tei(path: Path):
    entries = []
    if not path.exists():
        return entries
    for _, elem in ET.iterparse(str(path), events=("end",)):
        if strip_tag(elem.tag) != "entry":
            continue
        orth = ""
        pron = ""
        pos = ""
        trans_list = []
        for child in elem.iter():
            t = strip_tag(child.tag)
            txt = (child.text or "").strip()
            if not txt:
                continue
            if t == "orth" and not orth:
                orth = txt
            elif t == "pron" and not pron:
                pron = txt
            elif t == "pos" and not pos:
                pos = txt
            elif t == "quote":
                trans_list.append(txt)
        elem.clear()
        if orth and trans_list:
            seen = []
            for q in trans_list:
                if q not in seen:
                    seen.append(q)
                if len(seen) >= 4:
                    break
            entries.append((orth, pron, pos or "word", seen))
    return entries


# High-value learner enrichment (definitions, synonyms, antonyms, contextual examples)
RICH_ENRICHMENTS = {
    "book": {
        "pos": "noun / verb",
        "senses": [
            ("A written or printed work consisting of pages glued or sewn together.", "كتاب مطبوع أو إلكتروني", "volume, publication, novel", ""),
            ("To reserve a room, ticket, or table in advance.", "يحجز (فندقاً / تذكرة / طاولة)", "reserve, schedule", "cancel"),
        ],
        "examples": [
            ("I am reading a fascinating book about history.", "أقرأ كتاباً شيّقاً عن التاريخ."),
            ("Did you book our flight tickets yet?", "هل حجزت تذاكر رحلتنا بعد؟"),
        ],
    },
    "go": {
        "pos": "verb",
        "senses": [
            ("To move from one place to another; to travel.", "يذهب / ينتقل / يسافر", "travel, move, head, depart", "stay, stop, return"),
            ("To leave or depart from a place.", "يغادر", "leave, exit", "arrive, stay"),
        ],
        "examples": [
            ("I go to the gym every morning before work.", "أذهب إلى النادي الرياضي كل صباح قبل العمل."),
            ("She went to London last summer.", "ذهبت إلى لندن الصيف الماضي."),
        ],
    },
    "resilient": {
        "pos": "adjective",
        "senses": [
            ("Able to recover quickly from difficulties or adapt well to change.", "مرن / قادر على التعافي والنهوض سريعاً بعد الصعوبات", "strong, adaptable, tough, flexible", "fragile, weak, rigid"),
        ],
        "examples": [
            ("She stayed resilient despite all the challenges.", "بقيت مرنة وقوية رغم كل التحديات."),
            ("Resilient teams learn quickly from mistakes.", "الفرق المرنة تتعلّم بسرعة من الأخطاء."),
        ],
    },
    "achieve": {
        "pos": "verb",
        "senses": [
            ("To successfully reach a desired objective or result by effort.", "يُنجز / يحقق هدفاً بالجهد", "accomplish, attain, reach, fulfill", "fail, miss, abandon"),
        ],
        "examples": [
            ("You can achieve your goals with daily practice.", "يمكنك تحقيق أهدافك بالممارسة اليومية."),
        ],
    },
    "knowledge": {
        "pos": "noun",
        "senses": [
            ("Facts, information, and skills acquired through experience or education.", "المعرفة والعلم والخبرة", "wisdom, understanding, learning", "ignorance"),
        ],
        "examples": [
            ("Knowledge grows when you share it with others.", "المعرفة تنمو عندما تشاركها مع الآخرين."),
        ],
    },
    "opportunity": {
        "pos": "noun",
        "senses": [
            ("A time or set of circumstances that makes it possible to do something.", "فرصة مواتية", "chance, opening, prospect", "obstacle, misfortune"),
        ],
        "examples": [
            ("Every challenge is a new opportunity to grow.", "كل تحدٍ هو فرصة جديدة للنمو."),
        ],
    },
    "discipline": {
        "pos": "noun",
        "senses": [
            ("The practice of training yourself to obey rules or follow a consistent routine.", "الانضباط والالتزام", "self-control, consistency, order", "chaos, laziness"),
        ],
        "examples": [
            ("Daily discipline creates long-term success.", "الانضباط اليومي يصنع النجاح طويل المدى."),
        ],
    },
    "mouse": {
        "pos": "noun",
        "senses": [
            ("A small rodent with a long tail.", "فأر (الحيوان)", "rodent", ""),
            ("A handheld device used to control a computer cursor.", "فأرة الحاسوب", "pointer device", ""),
        ],
        "examples": [
            ("Three mice ran across the wooden floor.", "ركضت ثلاثة فئران عبر الأرضية الخشبية."),
        ],
    },
    "child": {
        "pos": "noun",
        "senses": [
            ("A young human being below the age of puberty.", "طفل", "kid, youngster, youth", "adult"),
        ],
        "examples": [
            ("The children are playing happily in the park.", "يلعب الأطفال بسعادة في الحديقة."),
        ],
    },
}

# Irregular English verb & plural forms -> lemma
WORD_FORMS_SEED = {
    "went": "go", "gone": "go", "goes": "go", "going": "go",
    "ran": "run", "running": "run", "runs": "run",
    "ate": "eat", "eaten": "eat", "eating": "eat", "eats": "eat",
    "saw": "see", "seen": "see", "seeing": "see",
    "took": "take", "taken": "take", "taking": "take",
    "made": "make", "making": "make", "makes": "make",
    "wrote": "write", "written": "write", "writing": "write",
    "spoke": "speak", "spoken": "speak", "speaking": "speak",
    "broke": "break", "broken": "break", "breaking": "break",
    "came": "come", "coming": "come",
    "gave": "give", "given": "give", "giving": "give",
    "knew": "know", "known": "know", "knowing": "know",
    "thought": "think", "thinking": "think",
    "bought": "buy", "buying": "buy",
    "brought": "bring", "bringing": "bring",
    "found": "find", "finding": "find",
    "felt": "feel", "feeling": "feel",
    "kept": "keep", "keeping": "keep",
    "left": "leave", "leaving": "leave",
    "lost": "lose", "losing": "lose",
    "met": "meet", "meeting": "meet",
    "paid": "pay", "paying": "pay",
    "read": "read", "reading": "read",
    "said": "say", "saying": "say",
    "sold": "sell", "selling": "sell",
    "sent": "send", "sending": "send",
    "slept": "sleep", "sleeping": "sleep",
    "spent": "spend", "spending": "spend",
    "stood": "stand", "standing": "stand",
    "taught": "teach", "teaching": "teach",
    "told": "tell", "telling": "tell",
    "understood": "understand", "understanding": "understand",
    "won": "win", "winning": "win",
    "began": "begin", "begun": "begin", "beginning": "begin",
    "chose": "choose", "chosen": "choose",
    "drove": "drive", "driven": "drive",
    "fell": "fall", "fallen": "fall",
    "flew": "fly", "flown": "fly",
    "forgot": "forget", "forgotten": "forget",
    "grew": "grow", "grown": "grow",
    "held": "hold", "holding": "hold",
    "built": "build", "building": "build",
    "books": "book", "booked": "book", "booking": "book",
    "children": "child",
    "mice": "mouse",
    "men": "man",
    "women": "woman",
    "feet": "foot",
    "teeth": "tooth",
    "people": "person",
    "geese": "goose",
    "oxen": "ox",
    "better": "good", "best": "good",
    "worse": "bad", "worst": "bad",
    "was": "be", "were": "be", "been": "be", "am": "be", "is": "be", "are": "be",
    "had": "have", "has": "have", "having": "have",
    "did": "do", "done": "do", "does": "do", "doing": "do",
    "achieves": "achieve", "achieved": "achieve", "achieving": "achieve",
}


def main() -> None:
    OUT_DB.parent.mkdir(parents=True, exist_ok=True)
    if OUT_DB.exists():
        OUT_DB.unlink()

    ipa_us = load_ipa(RAW / "ipa_en_US.txt")
    ipa_uk = load_ipa(RAW / "ipa_en_UK.txt")
    freq = load_freq(RAW / "freq_en_50k.txt")
    ox3k = load_word_set(RAW / "oxford_3000.txt")
    ox5k = load_word_set(RAW / "oxford_5000.txt")

    def cefr_for(word: str, rank: int) -> str:
        lw = word.lower()
        if lw in ox3k:
            if rank <= 800:
                return "A1"
            if rank <= 2000:
                return "A2"
            return "B1"
        if lw in ox5k:
            if rank <= 6000:
                return "B2"
            return "C1"
        if rank <= 3000:
            return "Top 3000"
        return ""

    con = sqlite3.connect(str(OUT_DB))
    cur = con.cursor()
    cur.executescript(
        """
        PRAGMA journal_mode=OFF;
        PRAGMA synchronous=OFF;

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
            source TEXT NOT NULL DEFAULT 'freedict',
            FOREIGN KEY (entry_id) REFERENCES entries(id) ON DELETE CASCADE
        );

        CREATE TABLE examples (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            entry_id INTEGER NOT NULL,
            sentence TEXT NOT NULL,
            translation TEXT NOT NULL DEFAULT '',
            FOREIGN KEY (entry_id) REFERENCES entries(id) ON DELETE CASCADE
        );

        CREATE TABLE word_forms (
            form TEXT NOT NULL,
            entry_id INTEGER NOT NULL,
            PRIMARY KEY (form, entry_id),
            FOREIGN KEY (entry_id) REFERENCES entries(id) ON DELETE CASCADE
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

        CREATE INDEX idx_entries_lang_hw ON entries(language_code, headword COLLATE NOCASE);
        CREATE INDEX idx_entries_freq ON entries(frequency_rank ASC);
        CREATE INDEX idx_word_forms_form ON word_forms(form COLLATE NOCASE);
        CREATE INDEX idx_senses_entry ON senses(entry_id);
        CREATE INDEX idx_examples_entry ON examples(entry_id);

        CREATE TABLE quiz_results (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            language_code TEXT NOT NULL,
            category TEXT NOT NULL,
            mode TEXT NOT NULL DEFAULT 'mcq',
            score INTEGER NOT NULL,
            total INTEGER NOT NULL,
            created_at INTEGER NOT NULL
        );

        CREATE TABLE user_progress (
            date_key TEXT PRIMARY KEY,
            reviewed_count INTEGER NOT NULL DEFAULT 0,
            xp INTEGER NOT NULL DEFAULT 0
        );
        """
    )

    headword_to_id: dict[tuple[str, str], int] = {}

    def insert_entry(lang: str, headword: str, pos: str, ar_summary: str, pron_fallback: str = "") -> int:
        hw = headword.strip()
        if not hw or len(hw) > 100 or not ar_summary.strip():
            return -1
        key = (lang, hw.lower())
        if key in headword_to_id:
            return headword_to_id[key]

        lw = hw.lower()
        us = ipa_us.get(lw, pron_fallback) if lang == "en" else pron_fallback
        uk = ipa_uk.get(lw, "") if lang == "en" else ""
        rank = freq.get(lw, 999999) if lang == "en" else 999999
        cefr = cefr_for(lw, rank) if lang == "en" else ""
        rich = RICH_ENRICHMENTS.get(lw) if lang == "en" else None
        final_pos = rich["pos"] if rich else (pos.strip() or "word")
        ar_norm = normalize_arabic(ar_summary)

        cur.execute(
            """
            INSERT INTO entries
              (language_code, headword, ipa_us, ipa_uk, part_of_speech,
               cefr_level, frequency_rank, arabic_summary, arabic_normalized, is_learned, is_favorite)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0, 0);
            """,
            (lang, hw, us, uk, final_pos, cefr, rank, ar_summary.strip(), ar_norm),
        )
        eid = cur.lastrowid
        headword_to_id[key] = eid

        if rich:
            for en_def, ar_tr, syn, ant in rich.get("senses", []):
                cur.execute(
                    "INSERT INTO senses (entry_id, en_definition, ar_translation, synonyms, antonyms, source) VALUES (?, ?, ?, ?, ?, 'freedict');",
                    (eid, en_def, ar_tr, syn, ant),
                )
            for sent, tr in rich.get("examples", []):
                cur.execute(
                    "INSERT INTO examples (entry_id, sentence, translation) VALUES (?, ?, ?);",
                    (eid, sent, tr),
                )
        return eid

    # 1. Seed curated lessons & examples first
    for lang, cat, term, pron, pos, trans, ex, ex_tr in SEED_ENTRIES:
        eid = insert_entry(lang, term, pos, trans, pron)
        if eid > 0 and ex:
            cur.execute(
                "INSERT INTO examples (entry_id, sentence, translation) VALUES (?, ?, ?);",
                (eid, ex, ex_tr),
            )

    # 2. Top 1,000 aligned words (AR / EN / ES / HI)
    ar_map: dict[int, str] = {}
    en_to_ar: dict[str, str] = {}
    ar_path = RAW / "common_ar.json"
    if ar_path.exists():
        for w in json.loads(ar_path.read_text(encoding="utf-8")).get("words", []):
            r = int(w.get("rank", 0))
            ar = (w.get("targetWord") or "").strip()
            en = (w.get("englishWord") or "").strip()
            if r and ar:
                ar_map[r] = ar
            if en and ar:
                en_to_ar.setdefault(en.lower(), ar)
                insert_entry("en", en, "common", ar)

    for code, fname in [("es", "common_es.json"), ("hi", "common_hi.json")]:
        fp = RAW / fname
        if fp.exists():
            for w in json.loads(fp.read_text(encoding="utf-8")).get("words", []):
                r = int(w.get("rank", 0))
                target = (w.get("targetWord") or "").strip()
                en = (w.get("englishWord") or "").strip()
                ar = ar_map.get(r) or en_to_ar.get(en.lower(), "")
                if target and ar:
                    insert_entry(code, target, "common", f"{ar} ({en})" if en else ar)

    # 3. FreeDict English <-> Arabic (full ArabEyes-derived lexicon)
    eng_ara = parse_freedict_tei(RAW / "freedict_eng_ara.tei")
    for orth, pron, pos, meanings in eng_ara:
        en_to_ar.setdefault(orth.lower(), meanings[0])
        ar_summary = " ، ".join(meanings)
        eid = insert_entry("en", orth, pos, ar_summary, pron)
        if eid > 0 and orth.lower() not in RICH_ENRICHMENTS and len(meanings) > 1:
            for m in meanings:
                cur.execute(
                    "INSERT INTO senses (entry_id, en_definition, ar_translation, synonyms, antonyms, source) VALUES (?, '', ?, '', '', 'freedict');",
                    (eid, m),
                )

    # 4. FreeDict Spanish <-> English (bridged to Arabic)
    spa_eng = parse_freedict_tei(RAW / "freedict_spa_eng.tei")
    for orth, pron, pos, meanings in spa_eng:
        first_en = meanings[0].strip().lower()
        ar = en_to_ar.get(first_en, "")
        eng_str = " ، ".join(meanings)
        final_ar = f"{ar} ({eng_str})" if ar else eng_str
        insert_entry("es", orth, pos, final_ar, pron)

    # 4b. Common English Phrasal Verbs (CSV/TSV)
    import csv as _csv
    import glob as _glob
    import gzip as _gzip
    import re as _re

    pv_path = RAW / "phrasal_verbs.csv"
    pv_examples: dict[str, list[str]] = {}
    pv_words: list[str] = []
    if pv_path.exists():
        with pv_path.open("r", encoding="utf-8", errors="ignore") as f:
            reader = _csv.DictReader(f, delimiter="\t")
            seen_pv: set[str] = set()
            for row in reader:
                pv = (row.get("phrasal") or "").strip().lower()
                if not pv or " " not in pv:
                    continue
                phrase = (row.get("phrase") or "").strip()
                if pv not in seen_pv:
                    seen_pv.add(pv)
                    pv_words.append(pv)
                if phrase and 4 <= len(phrase.split()) <= 18:
                    bucket = pv_examples.setdefault(pv, [])
                    if phrase not in bucket and len(bucket) < 3:
                        bucket.append(phrase)

        for pv in pv_words:
            ar_sum = en_to_ar.get(pv, "")
            if not ar_sum:
                ar_sum = pv  # Will still be searchable & get English definitions from Simple Wikt / OEWN
            eid = headword_to_id.get(("en", pv))
            if eid is None:
                eid = insert_entry("en", pv, "phrasal verb", ar_sum)
            else:
                cur.execute(
                    "UPDATE entries SET part_of_speech = 'phrasal verb' WHERE id = ?;",
                    (eid,),
                )
        print(f"Phrasal verbs indexed: {len(pv_words):,}")

    # 5. Stream Simple English Wiktionary (simple-extract.jsonl.gz)
    #    - Fill missing ipa_us / ipa_uk
    #    - Collect simple English definitions, examples, and inflected forms
    simple_senses: dict[int, list[tuple[str, str, str, str]]] = {}
    simple_examples: dict[int, list[str]] = {}
    wf_rows: set[tuple[str, int]] = set()
    ipa_us_updates: list[tuple[str, int]] = []
    ipa_uk_updates: list[tuple[str, int]] = []

    simple_gz = RAW / "simple-extract.jsonl.gz"
    if simple_gz.exists():
        wikt_hits = 0
        with _gzip.open(simple_gz, "rt", encoding="utf-8", errors="ignore") as f:
            for line in f:
                try:
                    obj = json.loads(line)
                except Exception:
                    continue
                if obj.get("lang_code") != "en":
                    continue
                word = (obj.get("word") or "").strip()
                if not word:
                    continue
                lw = word.lower()
                eid = headword_to_id.get(("en", lw))
                if eid is None:
                    continue
                wikt_hits += 1

                # Forms -> word_forms
                for form_obj in obj.get("forms") or []:
                    form = (form_obj.get("form") or "").strip().lower()
                    if form and form != lw and len(form) <= 40 and _re.fullmatch(r"[a-z][a-z'\- ]*", form):
                        wf_rows.add((form, eid))

                # Sounds -> fill missing IPA US / UK
                sounds = obj.get("sounds") or []
                for snd in sounds:
                    ipa_val = (snd.get("ipa") or "").strip()
                    if not ipa_val:
                        continue
                    tags = [t.lower() for t in (snd.get("tags") or [])]
                    if "us" in tags or "general-american" in tags:
                        if lw not in ipa_us:
                            ipa_us[lw] = ipa_val
                            ipa_us_updates.append((ipa_val, eid))
                    elif "uk" in tags or "received-pronunciation" in tags:
                        if lw not in ipa_uk:
                            ipa_uk[lw] = ipa_val
                            ipa_uk_updates.append((ipa_val, eid))
                    elif lw not in ipa_us:
                        ipa_us[lw] = ipa_val
                        ipa_us_updates.append((ipa_val, eid))

                # Senses & examples
                sb = simple_senses.setdefault(eid, [])
                eb = simple_examples.setdefault(eid, [])
                for sense in obj.get("senses") or []:
                    glosses = sense.get("glosses") or []
                    if glosses and len(sb) < 3:
                        g = glosses[0].strip()
                        if g and len(g) >= 5 and g not in [x[0] for x in sb]:
                            syns = ", ".join(
                                (s.get("word") or "").strip()
                                for s in (sense.get("synonyms") or [])[:5]
                                if (s.get("word") or "").strip()
                            )
                            ants = ", ".join(
                                (a.get("word") or "").strip()
                                for a in (sense.get("antonyms") or [])[:4]
                                if (a.get("word") or "").strip()
                            )
                            sb.append((g, "", syns, ants))
                    for ex_obj in sense.get("examples") or []:
                        if len(eb) >= 2:
                            break
                        txt = (ex_obj.get("text") or "").strip()
                        if 4 <= len(txt.split()) <= 16 and txt not in eb:
                            eb.append(txt)

        if ipa_us_updates:
            cur.executemany(
                "UPDATE entries SET ipa_us = ? WHERE id = ? AND ipa_us = '';",
                ipa_us_updates,
            )
        if ipa_uk_updates:
            cur.executemany(
                "UPDATE entries SET ipa_uk = ? WHERE id = ? AND ipa_uk = '';",
                ipa_uk_updates,
            )
        print(f"Simple Wiktionary matched records: {wikt_hits:,} | senses entries: {len(simple_senses):,}")

    # 5b. Populate `word_forms` (curated irregulars + Michal Mechura's lemmatization-en.txt)
    for form, lemma in WORD_FORMS_SEED.items():
        eid = headword_to_id.get(("en", lemma.lower()))
        if eid and form.lower() != lemma.lower():
            wf_rows.add((form.lower(), eid))

    lemma_path = RAW / "lemmatization-en.txt"
    if lemma_path.exists():
        for line in lemma_path.read_text(encoding="utf-8", errors="ignore").splitlines():
            parts = line.strip().split("\t")
            if len(parts) < 2:
                continue
            lemma = parts[0].strip().lower()
            form = parts[1].strip().lower()
            if not lemma or not form or form == lemma:
                continue
            eid = headword_to_id.get(("en", lemma))
            if eid:
                wf_rows.add((form, eid))

    cur.executemany(
        "INSERT OR IGNORE INTO word_forms (form, entry_id) VALUES (?, ?);",
        list(wf_rows),
    )
    print(f"Inserted word_forms (Simple Wikt + lemmatization-en): {len(wf_rows):,}")

    # 6. Open English WordNet 2026 JSON (prioritize Oxford 5000 + Phrasal Verbs + top 50,000)
    oewn_dir = RAW / "oewn_2026"
    oewn_senses_by_id: dict[int, list[tuple[str, str, str, str]]] = {}
    oewn_examples_by_id: dict[int, list[str]] = {}
    oewn_pos_updates: list[tuple[str, int]] = []
    pos_map = {"n": "noun", "v": "verb", "a": "adj", "s": "adj", "r": "adv"}

    if oewn_dir.exists():
        synsets: dict[str, dict] = {}
        entry_synsets: dict[str, list[tuple[str, str, list[str]]]] = {}
        sense_id_to_word: dict[str, str] = {}

        all_json = sorted(_glob.glob(str(oewn_dir / "**" / "*.json"), recursive=True))
        for fp in all_json:
            name = Path(fp).name
            data = json.loads(Path(fp).read_text(encoding="utf-8"))
            if name.startswith("entries-"):
                for hw, pos_dict in data.items():
                    lw = hw.lower()
                    if lw not in headword_to_id_en if False else ("en", lw) not in headword_to_id:
                        continue
                    for pos_key, info in pos_dict.items():
                        for s_obj in info.get("sense") or []:
                            sid = s_obj.get("id") or ""
                            syn_id = s_obj.get("synset") or ""
                            ants = s_obj.get("antonym") or []
                            if sid:
                                sense_id_to_word[sid] = hw
                            if syn_id:
                                entry_synsets.setdefault(lw, []).append((pos_key, syn_id, ants))
            else:
                # Synset files (noun.*, verb.*, adj.*, adv.*)
                for syn_id, s_data in data.items():
                    if isinstance(s_data, dict) and "definition" in s_data:
                        synsets[syn_id] = s_data

        top_en_rows = cur.execute(
            """
            SELECT id, lower(headword), part_of_speech
            FROM entries
            WHERE language_code = 'en'
            ORDER BY (CASE
                        WHEN part_of_speech = 'phrasal verb' THEN 0
                        WHEN cefr_level != '' THEN 1
                        ELSE 2
                      END) ASC,
                     frequency_rank ASC,
                     id ASC
            LIMIT 50000;
            """
        ).fetchall()

        for eid, lw, cur_pos in top_en_rows:
            items = entry_synsets.get(lw)
            if not items:
                continue
            if cur_pos in ("", "word", "common"):
                mapped = pos_map.get(items[0][0], "")
                if mapped:
                    oewn_pos_updates.append((mapped, eid))

            sb = oewn_senses_by_id.setdefault(eid, [])
            eb = oewn_examples_by_id.setdefault(eid, [])
            seen_syn_ids: set[str] = set()
            for _, syn_id, ant_ids in items:
                if syn_id in seen_syn_ids or len(sb) >= 4:
                    continue
                seen_syn_ids.add(syn_id)
                sd = synsets.get(syn_id)
                if not sd:
                    continue
                defs = sd.get("definition") or []
                if not defs:
                    continue
                en_def = defs[0].strip()
                if not en_def:
                    continue
                syns = [
                    m for m in (sd.get("members") or [])
                    if m.lower() != lw
                ][:5]
                ants = []
                for aid in ant_ids[:4]:
                    aw = sense_id_to_word.get(aid)
                    if aw and aw not in ants:
                        ants.append(aw)
                sb.append((en_def, "", ", ".join(syns), ", ".join(ants)))
                for ex in sd.get("example") or []:
                    ex_raw = ex.get("text", "") if isinstance(ex, dict) else (ex if isinstance(ex, str) else "")
                    ex_clean = ex_raw.strip()
                    if 4 <= len(ex_clean.split()) <= 16 and ex_clean not in eb and len(eb) < 2:
                        eb.append(ex_clean)

        if oewn_pos_updates:
            cur.executemany(
                "UPDATE entries SET part_of_speech = ? WHERE id = ?;",
                oewn_pos_updates,
            )
        print(f"OEWN 2026 synsets loaded: {len(synsets):,} | matched entries: {len(oewn_senses_by_id):,}")

    # Insert senses ordered by priority: simple_wikt -> oewn_2026 -> (existing freedict)
    # Cap at 6 English-definition senses per entry to keep DB compact.
    all_sense_rows: list[tuple[int, str, str, str, str, str]] = []
    all_eids_with_new_senses = set(simple_senses.keys()) | set(oewn_senses_by_id.keys())
    for eid in all_eids_with_new_senses:
        added = 0
        seen_defs: set[str] = set()
        for en_def, ar_tr, syn, ant in simple_senses.get(eid, []):
            if added >= 6:
                break
            dnorm = en_def.lower()
            if dnorm not in seen_defs:
                seen_defs.add(dnorm)
                all_sense_rows.append((eid, en_def, ar_tr, syn, ant, "simple_wikt"))
                added += 1
        for en_def, ar_tr, syn, ant in oewn_senses_by_id.get(eid, []):
            if added >= 6:
                break
            dnorm = en_def.lower()
            if dnorm not in seen_defs:
                seen_defs.add(dnorm)
                all_sense_rows.append((eid, en_def, ar_tr, syn, ant, "oewn_2026"))
                added += 1

    # Rebuild senses ordering so simple_wikt & oewn_2026 come first, followed by freedict
    if all_sense_rows:
        cur.executemany(
            "INSERT INTO senses (entry_id, en_definition, ar_translation, synonyms, antonyms, source) VALUES (?, ?, ?, ?, ?, ?);",
            all_sense_rows,
        )
    print(f"Total new senses inserted (simple_wikt + oewn_2026): {len(all_sense_rows):,}")

    # 7. Enrich `examples`:
    #    - Phrasal verb examples from CSV
    #    - Tatoeba eng-ara pairs (top 15,000 English words, 2-3 short examples 4..14 words)
    #    - Simple Wiktionary & OEWN 2026 English examples as fallback
    top_15k_rows = cur.execute(
        """
        SELECT id, lower(headword)
        FROM entries
        WHERE language_code = 'en'
        ORDER BY (CASE WHEN cefr_level != '' THEN 0 ELSE 1 END) ASC,
                 frequency_rank ASC,
                 id ASC
        LIMIT 15000;
        """
    ).fetchall()
    top_15k_map: dict[str, int] = {}
    for eid, lw in top_15k_rows:
        if len(lw) >= 2 and lw.isalpha() and lw not in top_15k_map:
            top_15k_map[lw] = eid

    ex_counts: dict[int, int] = {}
    for (eid,) in cur.execute("SELECT entry_id FROM examples;").fetchall():
        ex_counts[eid] = ex_counts.get(eid, 0) + 1

    ex_batch: list[tuple[int, str, str]] = []
    seen_ex: set[tuple[int, str]] = set()

    # Phrasal verb examples first
    for pv, phrases in pv_examples.items():
        eid = headword_to_id.get(("en", pv))
        if not eid:
            continue
        for ph in phrases:
            if ex_counts.get(eid, 0) >= 3:
                break
            key = (eid, ph)
            if key not in seen_ex:
                seen_ex.add(key)
                ex_counts[eid] = ex_counts.get(eid, 0) + 1
                ex_batch.append((eid, ph, ""))

    # Tatoeba eng-ara pairs (short natural sentences 4..14 words)
    tatoeba_path = RAW / "tatoeba_ara_eng.tsv"
    token_re = _re.compile(r"[a-z]{2,}")
    if tatoeba_path.exists():
        with tatoeba_path.open("r", encoding="utf-8", errors="ignore") as f:
            for line in f:
                parts = line.rstrip("\n").split("\t")
                if len(parts) < 2:
                    continue
                en_s = parts[0].strip()
                ar_s = parts[1].strip()
                wc = len(en_s.split())
                if not (4 <= wc <= 14) or not ar_s:
                    continue
                for tok in set(token_re.findall(en_s.lower())):
                    eid = top_15k_map.get(tok)
                    if eid is None or ex_counts.get(eid, 0) >= 3:
                        continue
                    key = (eid, en_s)
                    if key in seen_ex:
                        continue
                    seen_ex.add(key)
                    ex_counts[eid] = ex_counts.get(eid, 0) + 1
                    ex_batch.append((eid, en_s, ar_s))

    # Fallback: Simple Wiktionary then OEWN 2026 English examples
    for source_dict in (simple_examples, oewn_examples_by_id):
        for eid, exs in source_dict.items():
            for ex_s in exs:
                if ex_counts.get(eid, 0) >= 3:
                    break
                key = (eid, ex_s)
                if key in seen_ex:
                    continue
                seen_ex.add(key)
                ex_counts[eid] = ex_counts.get(eid, 0) + 1
                ex_batch.append((eid, ex_s, ""))

    if ex_batch:
        cur.executemany(
            "INSERT INTO examples (entry_id, sentence, translation) VALUES (?, ?, ?);",
            ex_batch,
        )
    print(f"Examples added (PV + Tatoeba + Simple Wikt + OEWN): {len(ex_batch):,}")

    con.commit()
    SCHEMA_VERSION = 5
    cur.execute(f"PRAGMA user_version = {SCHEMA_VERSION};")
    cur.execute("PRAGMA optimize;")
    cur.execute("VACUUM;")

    # --- Verification Audits ---
    total_entries = cur.execute("SELECT COUNT(*) FROM entries;").fetchone()[0]
    total_senses = cur.execute("SELECT COUNT(*) FROM senses;").fetchone()[0]
    total_examples = cur.execute("SELECT COUNT(*) FROM examples;").fetchone()[0]
    total_forms = cur.execute("SELECT COUNT(*) FROM word_forms;").fetchone()[0]
    total_pv = cur.execute("SELECT COUNT(*) FROM entries WHERE part_of_speech = 'phrasal verb';").fetchone()[0]
    s_wikt = cur.execute("SELECT COUNT(*) FROM senses WHERE source = 'simple_wikt';").fetchone()[0]
    s_oewn = cur.execute("SELECT COUNT(*) FROM senses WHERE source = 'oewn_2026';").fetchone()[0]
    s_fd = cur.execute("SELECT COUNT(*) FROM senses WHERE source = 'freedict';").fetchone()[0]
    with_ipa_us = cur.execute("SELECT COUNT(*) FROM entries WHERE ipa_us != '';").fetchone()[0]
    with_ipa_uk = cur.execute("SELECT COUNT(*) FROM entries WHERE ipa_uk != '';").fetchone()[0]
    with_cefr = cur.execute("SELECT COUNT(*) FROM entries WHERE cefr_level != '';").fetchone()[0]
    con.commit()
    con.close()

    import hashlib as _hashlib

    raw_bytes = OUT_DB.read_bytes()
    sha256_hex = _hashlib.sha256(raw_bytes).hexdigest()
    meta_path = OUT_DB.parent / "db_meta.json"
    meta = {
        "db_file": OUT_DB.name,
        "schema_version": SCHEMA_VERSION,
        "sha256": sha256_hex,
        "size_bytes": len(raw_bytes),
        "entries_count": total_entries,
        "senses_count": total_senses,
        "examples_count": total_examples,
        "word_forms_count": total_forms,
        "phrasal_verbs_count": total_pv,
    }
    meta_path.write_text(json.dumps(meta, indent=2), encoding="utf-8")

    print(f"Schema version:  {SCHEMA_VERSION}")
    print(f"SHA-256:         {sha256_hex}")
    print(f"Size bytes:      {len(raw_bytes):,} ({len(raw_bytes) / (1024*1024):.2f} MB)")
    print(f"Total entries:   {total_entries:,}")
    print(f"Phrasal verbs:   {total_pv:,}")
    print(f"Total senses:    {total_senses:,} (simple_wikt={s_wikt:,}, oewn_2026={s_oewn:,}, freedict={s_fd:,})")
    print(f"Total examples:  {total_examples:,}")
    print(f"Total forms:     {total_forms:,}")
    print(f"With IPA US:     {with_ipa_us:,}")
    print(f"With IPA UK:     {with_ipa_uk:,}")
    print(f"With CEFR:       {with_cefr:,}")
    print(f"Meta written:    {meta_path}")

    # Test smart queries
    con = sqlite3.connect(str(OUT_DB))
    cur = con.cursor()
    for test_q in ["book", "resilient", "written", "studies", "give up", "take off", "كتاب"]:
        norm = normalize_arabic(test_q)
        exact = cur.execute(
            "SELECT id, headword, part_of_speech, cefr_level, ipa_us, arabic_summary FROM entries WHERE lower(headword)=? ORDER BY frequency_rank ASC LIMIT 1;",
            (test_q.lower(),),
        ).fetchall()
        wf = cur.execute(
            "SELECT e.id, e.headword, e.arabic_summary FROM word_forms wf JOIN entries e ON e.id=wf.entry_id WHERE lower(wf.form)=? LIMIT 1;",
            (test_q.lower(),),
        ).fetchall()
        fts = cur.execute(
            "SELECT e.id, e.headword, e.arabic_summary FROM entries_fts f JOIN entries e ON e.id=f.rowid WHERE entries_fts MATCH ? ORDER BY e.frequency_rank ASC LIMIT 2;",
            (f'"{norm}"*',),
        ).fetchall()
        target_id = exact[0][0] if exact else (wf[0][0] if wf else (fts[0][0] if fts else None))
        s_cnt = cur.execute("SELECT COUNT(*) FROM senses WHERE entry_id=?;", (target_id,)).fetchone()[0] if target_id else 0
        e_cnt = cur.execute("SELECT COUNT(*) FROM examples WHERE entry_id=?;", (target_id,)).fetchone()[0] if target_id else 0
        print(f"Query '{test_q}': exact={exact[:1]} | wf={wf[:1]} | senses={s_cnt} | examples={e_cnt}")

    con.close()


if __name__ == "__main__":
    main()
