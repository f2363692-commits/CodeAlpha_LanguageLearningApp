#!/usr/bin/env python3
"""
Builds the offline SQLite FTS5 dictionary database for LinguaFlow:
    assets/db/linguaflow.db

Tables:
- dictionary      (id, language_code, category, term, phonetic, part_of_speech,
                   translation, example, example_translation, is_learned)
- dictionary_fts  (FTS5 virtual table over term, translation, example)
- quiz_results    (id, language_code, category, mode, score, total, created_at)
- user_progress   (date_key, reviewed_count, xp)

If CSV/TSV/JSON files are placed inside `scripts/raw_data/`, they are
automatically ingested as well.
"""

import csv
import json
import os
import sqlite3
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT_DB = ROOT / "assets" / "db" / "linguaflow.db"
RAW_DIR = Path(__file__).resolve().parent / "raw_data"

SEED_ENTRIES = [
    # ---- ENGLISH: VOCABULARY ----
    ("en", "vocabulary", "Achieve", "/əˈtʃiːv/", "verb", "يُنجز / يحقق", "You can achieve anything with consistency.", "يمكنك تحقيق أي شيء بالاستمرارية."),
    ("en", "vocabulary", "Knowledge", "/ˈnɒlɪdʒ/", "noun", "المعرفة", "Knowledge grows when you share it.", "المعرفة تنمو عندما تشاركها."),
    ("en", "vocabulary", "Opportunity", "/ˌɒpəˈtjuːnəti/", "noun", "فرصة", "Every challenge is a new opportunity.", "كل تحدٍ هو فرصة جديدة."),
    ("en", "vocabulary", "Discipline", "/ˈdɪsəplɪn/", "noun", "الانضباط", "Discipline beats motivation every day.", "الانضباط يتفوق على الحماس كل يوم."),
    ("en", "vocabulary", "Confidence", "/ˈkɒnfɪdəns/", "noun", "الثقة بالنفس", "Speak with confidence and clarity.", "تحدّث بثقة ووضوح."),
    ("en", "vocabulary", "Deadline", "/ˈdedlaɪn/", "noun", "الموعد النهائي", "We met the project deadline on time.", "أنجزنا المشروع قبل الموعد النهائي."),
    ("en", "vocabulary", "Collaboration", "/kəˌlæbəˈreɪʃən/", "noun", "التعاون", "Team collaboration improves quality.", "التعاون الجماعي يرفع الجودة."),
    ("en", "vocabulary", "Solution", "/səˈluːʃən/", "noun", "حلّ", "Let us find a simple solution.", "دعنا نجد حلاً بسيطاً."),
    ("en", "vocabulary", "Journey", "/ˈdʒɜːni/", "noun", "رحلة", "Learning a language is a fun journey.", "تعلّم لغة جديدة رحلة ممتعة."),
    ("en", "vocabulary", "Progress", "/ˈprəʊɡres/", "noun", "التقدّم", "Small steps create big progress.", "الخطوات الصغيرة تصنع تقدماً كبيراً."),
    ("en", "vocabulary", "Experience", "/ɪkˈspɪəriəns/", "noun", "خبرة / تجربة", "Practical experience is priceless.", "الخبرة العملية لا تُقدّر بثمن."),
    ("en", "vocabulary", "Focus", "/ˈfəʊkəs/", "verb/noun", "التركيز", "Focus on one task at a time.", "ركّز على مهمة واحدة في كل مرة."),
    ("en", "vocabulary", "Success", "/səkˈses/", "noun", "النجاح", "Hard work leads to lasting success.", "العمل الجاد يؤدي إلى نجاح دائم."),
    ("en", "vocabulary", "Creative", "/kriˈeɪtɪv/", "adjective", "مبدع", "She shared a creative design idea.", "شاركت فكرة تصميم إبداعية."),
    ("en", "vocabulary", "Reliable", "/rɪˈlaɪəbl/", "adjective", "موثوق", "Build reliable offline-first apps.", "ابنِ تطبيقات موثوقة تعمل دون إنترنت."),
    ("en", "vocabulary", "Efficient", "/ɪˈfɪʃənt/", "adjective", "فعّال / كفء", "This algorithm is very efficient.", "هذه الخوارزمية فعّالة جداً."),
    ("en", "vocabulary", "Habit", "/ˈhæbɪt/", "noun", "عادة", "Reading daily is a great habit.", "القراءة يومياً عادة رائعة."),
    ("en", "vocabulary", "Feedback", "/ˈfiːdbæk/", "noun", "ملاحظات / تغذية راجعة", "Thank you for the helpful feedback.", "شكراً على ملاحظاتك المفيدة."),

    # ---- ENGLISH: PHRASES ----
    ("en", "phrases", "How are you doing today?", "/haʊ ɑːr juː ˈduːɪŋ təˈdeɪ/", "phrase", "كيف حالك اليوم؟", "Good morning! How are you doing today?", "صباح الخير! كيف حالك اليوم؟"),
    ("en", "phrases", "Could you please repeat that?", "/kʊd juː pliːz rɪˈpiːt ðæt/", "phrase", "هل يمكنك إعادة ذلك من فضلك؟", "Sorry, could you please repeat that slowly?", "عذراً، هل يمكنك إعادة ذلك ببطء؟"),
    ("en", "phrases", "Nice to meet you!", "/naɪs tuː miːt juː/", "phrase", "سعيد بلقائك!", "Hi, I am Faisal. Nice to meet you!", "مرحباً، أنا فيصل. سعيد بلقائك!"),
    ("en", "phrases", "What do you recommend?", "/wɒt duː juː ˌrekəˈmend/", "phrase", "بماذا تنصحني؟", "What do you recommend on the menu?", "بماذا تنصحني من القائمة؟"),
    ("en", "phrases", "Where is the boarding gate?", "/weər ɪz ðə ˈbɔːrdɪŋ ɡeɪt/", "phrase", "أين بوابة الصعود للطائرة؟", "Excuse me, where is the boarding gate?", "لو سمحت، أين بوابة الصعود؟"),
    ("en", "phrases", "Let me get back to you.", "/let miː ɡet bæk tuː juː/", "phrase", "سأعود إليك بالرد لاحقاً.", "I will check and get back to you soon.", "سأتحقق وأعود إليك قريباً."),
    ("en", "phrases", "That makes sense.", "/ðæt meɪks sens/", "phrase", "هذا منطقي ومفهوم.", "Yes, your explanation makes sense.", "نعم، شرحك منطقي تماماً."),
    ("en", "phrases", "Thank you for your time.", "/θæŋk juː fɔːr jɔːr taɪm/", "phrase", "شكراً لك على وقتك.", "Thank you for your time today!", "شكراً لك على وقتك اليوم!"),
    ("en", "phrases", "Keep up the good work!", "/kiːp ʌp ðə ɡʊd wɜːrk/", "phrase", "واصل العمل الرائع!", "You are improving fast. Keep up the good work!", "تتحسن بسرعة، واصل العمل الرائع!"),
    ("en", "phrases", "I appreciate your help.", "/aɪ əˈpriːʃieɪt jɔːr help/", "phrase", "أقدّر مساعدتك.", "I really appreciate your help with the app.", "أقدّر حقاً مساعدتك في التطبيق."),

    # ---- ENGLISH: GRAMMAR ----
    ("en", "grammar", "Present Simple (He/She + s)", "/ˈprezənt ˈsɪmpl/", "grammar", "المضارع البسيط (نضيف s مع he/she/it)", "She studies English every morning.", "هي تدرس الإنجليزية كل صباح."),
    ("en", "grammar", "Past Simple (-ed)", "/pɑːst ˈsɪmpl/", "grammar", "الماضي البسيط للأفعال المنتظمة (-ed)", "I finished the task yesterday.", "أنهيتُ المهمة أمس."),
    ("en", "grammar", "Present Continuous (am/is/are + ing)", "/ˈprezənt kənˈtɪnjuəs/", "grammar", "المضارع المستمر لما يحدث الآن", "They are building a mobile app.", "هم يبنون تطبيقاً للهاتف الآن."),
    ("en", "grammar", "Comparative (-er / more)", "/kəmˈpærətɪv/", "grammar", "المقارنة بين شيئين", "This code is cleaner and faster.", "هذا الكود أنظف وأسرع."),
    ("en", "grammar", "Modal Verbs (can / should / must)", "/ˈməʊdəl vɜːbz/", "grammar", "الأفعال المساعدة (الاستطاعة / النصيحة / الإلزام)", "You should practice every day.", "ينبغي أن تتدرب يومياً."),
    ("en", "grammar", "Prepositions of Time (at / on / in)", "/ˌprepəˈzɪʃənz/", "grammar", "حروف الجر للوقت (at للساعة، on للأيام، in للأشهر)", "The meeting is on Monday at 9 AM.", "الاجتماع يوم الاثنين الساعة 9 صباحاً."),

    # ---- SPANISH: VOCABULARY ----
    ("es", "vocabulary", "Gracias", "/ˈɡɾa.sjas/", "noun", "شكراً", "¡Muchas gracias por tu ayuda!", "شكراً جزيلاً لمساعدتك!"),
    ("es", "vocabulary", "Aprender", "/a.pɾenˈdeɾ/", "verb", "يتعلّم", "Me gusta aprender idiomas nuevos.", "أحب تعلّم اللغات الجديدة."),
    ("es", "vocabulary", "Amigo", "/aˈmi.ɣo/", "noun", "صديق", "Él es mi mejor amigo.", "هو أفضل صديق لي."),
    ("es", "vocabulary", "Trabajo", "/tɾaˈβa.xo/", "noun", "عمل / وظيفة", "El trabajo en equipo es clave.", "العمل الجماعي هو المفتاح."),
    ("es", "vocabulary", "Tiempo", "/ˈtjem.po/", "noun", "وقت / طقس", "No tengo mucho tiempo hoy.", "ليس لدي وقت كثير اليوم."),
    ("es", "vocabulary", "Proyecto", "/pɾoˈʝek.to/", "noun", "مشروع", "Terminamos el proyecto con éxito.", "أنهينا المشروع بنجاح."),
    ("es", "vocabulary", "Éxito", "/ˈek.si.to/", "noun", "النجاح", "La constancia lleva al éxito.", "الاستمرارية تقود للنجاح."),
    ("es", "vocabulary", "Salud", "/saˈluð/", "noun", "الصحة", "La salud es lo más importante.", "الصحة هي الأهم."),
    ("es", "vocabulary", "Libro", "/ˈli.βɾo/", "noun", "كتاب", "Estoy leyendo un libro interesante.", "أقرأ كتاباً ممتعاً."),
    ("es", "vocabulary", "Mañana", "/maˈɲa.na/", "noun/adv", "غداً / الصباح", "Nos vemos mañana por la mañana.", "نلتقي غداً صباحاً."),
    ("es", "vocabulary", "Fácil", "/ˈfa.sil/", "adjective", "سهل", "Aprender es más fácil cada día.", "التعلّم يصبح أسهل كل يوم."),
    ("es", "vocabulary", "Importante", "/im.poɾˈtan.te/", "adjective", "مهم", "Practicar es muy importante.", "الممارسة مهمة جداً."),

    # ---- SPANISH: PHRASES ----
    ("es", "phrases", "¿Cómo estás?", "/ˈko.mo esˈtas/", "phrase", "كيف حالك؟", "¡Hola! ¿Cómo estás hoy?", "مرحباً! كيف حالك اليوم؟"),
    ("es", "phrases", "Buenos días", "/ˈbwe.nos ˈdi.as/", "phrase", "صباح الخير", "Buenos días a todos.", "صباح الخير للجميع."),
    ("es", "phrases", "Buenas noches", "/ˈbwe.nas ˈno.tʃes/", "phrase", "مساء الخير / تصبح على خير", "Buenas noches, descansa bien.", "تصبح على خير، نم جيداً."),
    ("es", "phrases", "Mucho gusto", "/ˈmu.tʃo ˈɣus.to/", "phrase", "تشرّفت بمعرفتك", "Soy Faisal, mucho gusto.", "أنا فيصل، تشرّفت بمعرفتك."),
    ("es", "phrases", "¿Dónde está el aeropuerto?", "/ˈdon.de esˈta el a.e.ɾoˈpweɾ.to/", "phrase", "أين يقع المطار؟", "Disculpe, ¿dónde está el aeropuerto?", "عذراً، أين المطار؟"),
    ("es", "phrases", "Por favor", "/poɾ faˈβoɾ/", "phrase", "من فضلك", "Un café con leche, por favor.", "قهوة بالحليب، من فضلك."),
    ("es", "phrases", "¿Cuánto cuesta?", "/ˈkwan.to ˈkwes.ta/", "phrase", "كم السعر؟", "¿Cuánto cuesta este boleto?", "كم سعر هذه التذكرة؟"),
    ("es", "phrases", "No entiendo", "/no enˈtjen.do/", "phrase", "لا أفهم", "Lo siento, no entiendo esa palabra.", "آسف، لا أفهم هذه الكلمة."),

    # ---- SPANISH: GRAMMAR ----
    ("es", "grammar", "Ser vs Estar", "/seɾ vs esˈtaɾ/", "grammar", "ser للصفات الدائمة و estar للمكان والحالات المؤقتة", "Soy estudiante. / Estoy en casa.", "أنا طالب. / أنا في المنزل."),
    ("es", "grammar", "El / La (الـ التعريف)", "/el / la/", "grammar", "el للمذكر المفرد و la للمؤنث المفرد", "El libro / La casa.", "الكتاب / المنزل."),
    ("es", "grammar", "Presente (-ar / -er / -ir)", "/pɾeˈsen.te/", "grammar", "تصريف المضارع للأفعال المنتظمة", "Yo hablo español todos los días.", "أتحدث الإسبانية كل يوم."),
    ("es", "grammar", "Plural (+s / +es)", "/pluˈɾal/", "grammar", "الجمع بإضافة s بعد حرف علة و es بعد ساكن", "Un libro → dos libros.", "كتاب واحد ← كتابان."),
]


def ingest_raw_files(cur: sqlite3.Cursor) -> int:
    if not RAW_DIR.exists():
        return 0
    added = 0
    for path in sorted(RAW_DIR.iterdir()):
        if path.suffix.lower() == ".json":
            data = json.loads(path.read_text(encoding="utf-8"))
            if isinstance(data, list):
                for row in data:
                    cur.execute(
                        """
                        INSERT INTO dictionary
                          (language_code, category, term, phonetic, part_of_speech,
                           translation, example, example_translation, is_learned)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0);
                        """,
                        (
                            row.get("language_code", "en"),
                            row.get("category", "vocabulary"),
                            row.get("term", "").strip(),
                            row.get("phonetic", "").strip(),
                            row.get("part_of_speech", "word").strip(),
                            row.get("translation", "").strip(),
                            row.get("example", "").strip(),
                            row.get("example_translation", "").strip(),
                        ),
                    )
                    added += 1
        elif path.suffix.lower() in (".csv", ".tsv"):
            delim = "\t" if path.suffix.lower() == ".tsv" else ","
            with path.open("r", encoding="utf-8") as f:
                reader = csv.DictReader(f, delimiter=delim)
                for row in reader:
                    term = (row.get("term") or "").strip()
                    trans = (row.get("translation") or "").strip()
                    if not term or not trans:
                        continue
                    cur.execute(
                        """
                        INSERT INTO dictionary
                          (language_code, category, term, phonetic, part_of_speech,
                           translation, example, example_translation, is_learned)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0);
                        """,
                        (
                            (row.get("language_code") or "en").strip(),
                            (row.get("category") or "vocabulary").strip(),
                            term,
                            (row.get("phonetic") or "").strip(),
                            (row.get("part_of_speech") or "word").strip(),
                            trans,
                            (row.get("example") or "").strip(),
                            (row.get("example_translation") or "").strip(),
                        ),
                    )
                    added += 1
    return added


def main() -> None:
    OUT_DB.parent.mkdir(parents=True, exist_ok=True)
    if OUT_DB.exists():
        OUT_DB.unlink()

    con = sqlite3.connect(str(OUT_DB))
    cur = con.cursor()

    cur.executescript(
        """
        CREATE TABLE dictionary (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            language_code TEXT NOT NULL,
            category TEXT NOT NULL,
            term TEXT NOT NULL,
            phonetic TEXT NOT NULL DEFAULT '',
            part_of_speech TEXT NOT NULL DEFAULT 'word',
            translation TEXT NOT NULL,
            example TEXT NOT NULL DEFAULT '',
            example_translation TEXT NOT NULL DEFAULT '',
            is_learned INTEGER NOT NULL DEFAULT 0
        );

        CREATE VIRTUAL TABLE dictionary_fts USING fts5(
            term,
            translation,
            example,
            content='dictionary',
            content_rowid='id'
        );

        CREATE TRIGGER dictionary_ai AFTER INSERT ON dictionary BEGIN
            INSERT INTO dictionary_fts(rowid, term, translation, example)
            VALUES (new.id, new.term, new.translation, new.example);
        END;

        CREATE TRIGGER dictionary_ad AFTER DELETE ON dictionary BEGIN
            INSERT INTO dictionary_fts(dictionary_fts, rowid, term, translation, example)
            VALUES('delete', old.id, old.term, old.translation, old.example);
        END;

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

    cur.executemany(
        """
        INSERT INTO dictionary
          (language_code, category, term, phonetic, part_of_speech,
           translation, example, example_translation, is_learned)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, 0);
        """,
        SEED_ENTRIES,
    )
    raw_added = ingest_raw_files(cur)
    con.commit()

    total = cur.execute("SELECT COUNT(*) FROM dictionary;").fetchone()[0]
    fts_total = cur.execute("SELECT COUNT(*) FROM dictionary_fts;").fetchone()[0]
    con.close()

    size_kb = OUT_DB.stat().st_size / 1024
    print(f"Built {OUT_DB} ({size_kb:.1f} KB) | dictionary={total} (raw={raw_added}) | fts5={fts_total}")


if __name__ == "__main__":
    main()
