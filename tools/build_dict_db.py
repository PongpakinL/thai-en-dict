#!/usr/bin/env python3
"""Build the bundled offline Thai/English SQLite dictionary database.

Sources (all open/community datasets):
  1. Yaitron (NECTEC LEXiTRON) - EN<->TH translations, POS, examples
  2. Kaikki.org Thai Wiktionary - Thai headwords, POS, English glosses, examples
  3. Wordset English Dictionary - Modern English definitions, POS, examples
  4. open-dict-data IPA (en_US) - IPA phonetics for English headwords

Output:
  assets/dict.db.gz  (gzip-compressed SQLite database unpacked on first app launch)
"""

from __future__ import annotations

import argparse
import gzip
import json
import os
import re
import shutil
import sqlite3
import subprocess
import sys
import urllib.request
import zipfile
from collections import defaultdict
from pathlib import Path

ROOT_DIR = Path(__file__).resolve().parent.parent
CACHE_DIR = ROOT_DIR / "tools" / "data_cache"
ASSETS_DIR = ROOT_DIR / "assets"
RAW_DB_PATH = ASSETS_DIR / "dict.db"
GZ_DB_PATH = ASSETS_DIR / "dict.db.gz"

SOURCES = {
    "yaitron": (
        "https://codeload.github.com/veer66/Yaitron/zip/refs/heads/master",
        CACHE_DIR / "yaitron.zip",
    ),
    "kaikki_th": (
        "https://kaikki.org/dictionary/Thai/kaikki.org-dictionary-Thai.jsonl.gz",
        CACHE_DIR / "kaikki-Thai.jsonl.gz",
    ),
    "wordset": (
        "https://codeload.github.com/wordset/wordset-dictionary/zip/refs/heads/master",
        CACHE_DIR / "wordset-dictionary.zip",
    ),
    "ipa_us": (
        "https://cdn.jsdelivr.net/gh/open-dict-data/ipa-dict@master/data/en_US.txt",
        CACHE_DIR / "en_US.txt",
    ),
    "ipa_uk": (
        "https://cdn.jsdelivr.net/gh/open-dict-data/ipa-dict@master/data/en_UK.txt",
        CACHE_DIR / "en_UK.txt",
    ),
}

POS_MAP = {
    "n": "Noun",
    "noun": "Noun",
    "proper noun": "Noun",
    "name": "Noun",
    "v": "Verb",
    "vt": "Verb",
    "vi": "Verb",
    "verb": "Verb",
    "phrv": "Verb",
    "aux": "Verb",
    "auxv": "Verb",
    "adj": "Adjective",
    "adjective": "Adjective",
    "adv": "Adverb",
    "adverb": "Adverb",
    "pron": "Pronoun",
    "pronoun": "Pronoun",
    "prep": "Preposition",
    "preposition": "Preposition",
    "conj": "Conjunction",
    "conjunction": "Conjunction",
    "intj": "Interjection",
    "interj": "Interjection",
    "interjection": "Interjection",
    "det": "Determiner",
    "determiner": "Determiner",
    "art": "Determiner",
    "article": "Determiner",
    "num": "Number",
    "numeral": "Number",
    "phrase": "Phrase",
    "idiom": "Idiom",
    "proverb": "Phrase",
    "clas": "Classifier",
    "classifier": "Classifier",
    "particle": "Particle",
    "part": "Particle",
    "abbr": "Abbreviation",
    "abbrev": "Abbreviation",
    "sl": "Slang",
    "pref": "Prefix",
    "prefix": "Prefix",
    "suff": "Suffix",
    "suffix": "Suffix",
    "end": "Particle",
    "auxv": "Verb",
    "conj.": "Conjunction",
}

POS_ORDER = {
    "Noun": 1,
    "Verb": 2,
    "Adjective": 3,
    "Adverb": 4,
    "Pronoun": 5,
    "Preposition": 6,
    "Conjunction": 7,
    "Determiner": 8,
    "Interjection": 9,
    "Phrase": 10,
    "Idiom": 11,
    "Classifier": 12,
    "Particle": 13,
    "Number": 14,
    "Abbreviation": 15,
    "Prefix": 16,
    "Suffix": 17,
    "Slang": 18,
    "Other": 99,
}

THAI_CHAR_RE = re.compile(r"[\u0E00-\u0E7F]")
HTML_TAG_RE = re.compile(r"<[^>]+>")
WHITESPACE_RE = re.compile(r"\s+")

MAX_EN_DEFS_PER_POS = 6
MAX_TH_TRANS_PER_POS = 8
MAX_EXAMPLES_PER_POS = 4


def normalize_pos(raw: str | None) -> str:
    if not raw:
        return "Other"
    key = raw.strip().lower().rstrip(".")
    return POS_MAP.get(key, POS_MAP.get(key.split()[0], "Other") if key else "Other")


def clean_text(text: str | None) -> str:
    if not text:
        return ""
    text = HTML_TAG_RE.sub("", text)
    text = WHITESPACE_RE.sub(" ", text).strip()
    return text


def add_unique(target: list[str], item: str, limit: int) -> None:
    if not item or len(target) >= limit:
        return
    key = item.casefold()
    for existing in target:
        if existing.casefold() == key:
            return
    target.append(item)


def download_file(url: str, dest: Path) -> None:
    if dest.exists() and dest.stat().st_size > 1024:
        print(f"  [cached] {dest.name} ({dest.stat().st_size / 1_048_576:.2f} MB)")
        return
    dest.parent.mkdir(parents=True, exist_ok=True)
    tmp = dest.with_suffix(dest.suffix + ".part")
    print(f"  [download] {url} -> {dest.name}")
    curl = shutil.which("curl.exe") or shutil.which("curl")
    if curl:
        cmd = [
            curl,
            "-fSL",
            "--compressed",
            "--retry",
            "3",
            "--retry-delay",
            "2",
            "-o",
            str(tmp),
            url,
        ]
        res = subprocess.run(cmd, check=False)
        if res.returncode == 0 and tmp.exists() and tmp.stat().st_size > 0:
            tmp.replace(dest)
            print(f"  [done] {dest.name} ({dest.stat().st_size / 1_048_576:.2f} MB)")
            return
    # Fallback to urllib
    req = urllib.request.Request(url, headers={"User-Agent": "ThaiEnDictBuilder/1.0"})
    with urllib.request.urlopen(req, timeout=120) as resp, open(tmp, "wb") as out:
        shutil.copyfileobj(resp, out)
    tmp.replace(dest)
    print(f"  [done] {dest.name} ({dest.stat().st_size / 1_048_576:.2f} MB)")


def load_ipa(path: Path) -> dict[str, str]:
    ipa_map: dict[str, str] = {}
    with open(path, "r", encoding="utf-8", errors="ignore") as f:
        for line in f:
            line = line.strip()
            if not line or "\t" not in line:
                continue
            word, ipa_str = line.split("\t", 1)
            word_lower = word.strip().lower()
            if not word_lower or word_lower in ipa_map:
                continue
            # Keep only the first pronunciation variant
            first_ipa = ipa_str.split(",")[0].strip()
            if first_ipa:
                ipa_map[word_lower] = first_ipa
    print(f"Loaded {len(ipa_map):,} English IPA entries.")
    return ipa_map


def new_entry(word: str) -> dict:
    return {
        "word": word,
        "ipa_us": None,
        "ipa_uk": None,
        "pos_groups": defaultdict(
            lambda: {
                "en_defs": [],
                "th_trans": [],
                "examples": [],
            }
        ),
    }


def ingest_yaitron(
    path: Path,
    en_entries: dict[str, dict],
    th_entries: dict[str, dict],
) -> None:
    en_count = 0
    th_count = 0

    def _iter_lines():
        if path.suffix == ".zip":
            with zipfile.ZipFile(path, "r") as zf:
                ndjson_name = next(
                    (n for n in zf.namelist() if n.endswith("yaitron.ndjson")),
                    None,
                )
                if not ndjson_name:
                    raise RuntimeError(f"yaitron.ndjson not found inside {path}")
                with zf.open(ndjson_name, "r") as fp:
                    for raw_line in fp:
                        yield raw_line.decode("utf-8", errors="ignore")
        else:
            with open(path, "r", encoding="utf-8", errors="ignore") as fp:
                yield from fp

    for line in _iter_lines():
        line = line.strip()
        if not line:
            continue
        try:
            rec = json.loads(line)
        except json.JSONDecodeError:
            continue

        headword = clean_text(rec.get("headword"))
        lang = (rec.get("lang") or "").strip().lower()
        if not headword or lang not in ("en", "th"):
            continue
        # Skip noisy/corrupted headwords
        if len(headword) > 100:
            continue
        if lang == "th" and not THAI_CHAR_RE.search(headword):
            continue

        pos = normalize_pos(rec.get("pos"))
        trans_obj = rec.get("translation") or {}
        trans_text = clean_text(
            trans_obj.get("text") if isinstance(trans_obj, dict) else str(trans_obj)
        )
        definitions = [clean_text(d) for d in (rec.get("definitions") or []) if d]
        examples = [clean_text(e) for e in (rec.get("examples") or []) if e]

        key = headword.lower()
        if lang == "en":
            entry = en_entries.get(key)
            if entry is None:
                entry = new_entry(headword)
                en_entries[key] = entry
                en_count += 1
            grp = entry["pos_groups"][pos]
            if trans_text:
                for part in re.split(r"[;,]", trans_text):
                    add_unique(grp["th_trans"], clean_text(part), MAX_TH_TRANS_PER_POS)
            for d in definitions:
                # Yaitron EN definitions are often in Thai; route by script
                if THAI_CHAR_RE.search(d):
                    add_unique(grp["th_trans"], d, MAX_TH_TRANS_PER_POS)
                else:
                    add_unique(grp["en_defs"], d, MAX_EN_DEFS_PER_POS)
            for ex in examples:
                add_unique(grp["examples"], ex, MAX_EXAMPLES_PER_POS)
        else:
            entry = th_entries.get(key)
            if entry is None:
                entry = new_entry(headword)
                th_entries[key] = entry
                th_count += 1
            grp = entry["pos_groups"][pos]
            if trans_text:
                add_unique(grp["en_defs"], trans_text, MAX_EN_DEFS_PER_POS)
            for ex in examples:
                # Keep only English example sentences for TH->EN entries.
                if ex and not THAI_CHAR_RE.search(ex):
                    add_unique(grp["examples"], ex, MAX_EXAMPLES_PER_POS)

    print(f"Yaitron ingested: {en_count:,} EN entries, {th_count:,} TH entries.")


def ingest_kaikki_thai(path: Path, th_entries: dict[str, dict]) -> None:
    added = 0
    enriched = 0
    with gzip.open(path, "rt", encoding="utf-8", errors="ignore") as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            try:
                rec = json.loads(line)
            except json.JSONDecodeError:
                continue

            word = clean_text(rec.get("word"))
            if not word or len(word) > 100 or not THAI_CHAR_RE.search(word):
                continue

            senses = rec.get("senses") or []
            if not senses:
                continue

            pos = normalize_pos(rec.get("pos"))
            key = word.lower()
            is_new = key not in th_entries
            entry = th_entries.get(key)
            if entry is None:
                entry = new_entry(word)
                th_entries[key] = entry
                added += 1
            else:
                enriched += 1

            grp = entry["pos_groups"][pos]
            for sense in senses:
                glosses = sense.get("glosses") or []
                for g in glosses:
                    g_clean = clean_text(g)
                    # Skip Wiktionary form-of meta glosses when we already have defs
                    if not g_clean:
                        continue
                    add_unique(grp["en_defs"], g_clean, MAX_EN_DEFS_PER_POS)
                for ex_obj in sense.get("examples") or []:
                    if not isinstance(ex_obj, dict):
                        continue
                    # For TH->EN entries, keep only English example sentences.
                    ex_eng = clean_text(ex_obj.get("english") or ex_obj.get("translation"))
                    if ex_eng and not THAI_CHAR_RE.search(ex_eng):
                        if ex_eng[0].islower():
                            ex_eng = ex_eng[0].upper() + ex_eng[1:]
                        add_unique(grp["examples"], ex_eng, MAX_EXAMPLES_PER_POS)

            # Remove empty POS groups if nothing useful was extracted
            if not grp["en_defs"] and not grp["examples"]:
                del entry["pos_groups"][pos]
            if is_new and not entry["pos_groups"]:
                del th_entries[key]
                added -= 1

    print(f"Kaikki Thai ingested: {added:,} new TH entries, {enriched:,} enriched.")


def ingest_wordset(
    zip_path: Path,
    en_entries: dict[str, dict],
    include_unmatched: bool = False,
) -> dict[tuple[str, str], list[str]]:
    enriched = 0
    added = 0
    en_examples_index: dict[tuple[str, str], list[str]] = defaultdict(list)

    with zipfile.ZipFile(zip_path, "r") as zf:
        json_files = [
            n
            for n in zf.namelist()
            if "/data/" in n and n.endswith(".json") and not n.endswith("misc.json")
        ]
        for fname in sorted(json_files):
            with zf.open(fname) as fp:
                data = json.load(fp)
            for word_key, rec in data.items():
                if not isinstance(rec, dict):
                    continue
                word = clean_text(rec.get("word") or word_key)
                if not word or len(word) > 80:
                    continue
                key = word.lower()
                meanings = rec.get("meanings") or []
                if not meanings:
                    continue

                # Index clean English example sentences for TH->EN enrichment
                for m in meanings:
                    pos = normalize_pos(m.get("speech_part"))
                    example = clean_text(m.get("example"))
                    if example and not THAI_CHAR_RE.search(example):
                        if example[0].islower():
                            example = example[0].upper() + example[1:]
                        add_unique(en_examples_index[(key, pos)], example, 3)
                        add_unique(en_examples_index[(key, "*")], example, 3)

                entry = en_entries.get(key)
                if entry is None:
                    if not include_unmatched:
                        continue
                    entry = new_entry(word)
                    en_entries[key] = entry
                    added += 1
                else:
                    enriched += 1

                for m in meanings:
                    pos = normalize_pos(m.get("speech_part"))
                    definition = clean_text(m.get("def"))
                    example = clean_text(m.get("example"))
                    grp = entry["pos_groups"][pos]
                    if definition:
                        # Capitalize first letter for clean dictionary presentation
                        if definition[0].islower():
                            definition = definition[0].upper() + definition[1:]
                        if not definition.endswith((".", "!", "?")):
                            definition += "."
                        add_unique(grp["en_defs"], definition, MAX_EN_DEFS_PER_POS)
                    if example:
                        if example[0].islower():
                            example = example[0].upper() + example[1:]
                        add_unique(grp["examples"], example, MAX_EXAMPLES_PER_POS)

    print(
        f"Wordset EN ingested: {enriched:,} enriched, {added:,} new EN entries, "
        f"{len(en_examples_index):,} example index keys."
    )
    return en_examples_index


def enrich_thai_english_examples(
    th_entries: dict[str, dict],
    en_examples_index: dict[tuple[str, str], list[str]],
) -> None:
    enriched_groups = 0
    for entry in th_entries.values():
        for pos, grp in entry["pos_groups"].items():
            if len(grp["examples"]) >= MAX_EXAMPLES_PER_POS:
                continue
            before = len(grp["examples"])
            for def_text in grp["en_defs"]:
                if len(grp["examples"]) >= MAX_EXAMPLES_PER_POS:
                    break
                # Split glosses like "to eat; to consume" or "hello, hi"
                for raw_part in re.split(r"[;,/]", def_text):
                    if len(grp["examples"]) >= MAX_EXAMPLES_PER_POS:
                        break
                    # Strip parenthetical notes & leading "to " / "a " / "an " / "the "
                    cand = re.sub(r"\([^)]*\)", "", raw_part).strip().rstrip(".:!?").lower()
                    cand = re.sub(r"^(to|a|an|the)\s+", "", cand).strip()
                    if not cand or len(cand) > 40:
                        continue
                    examples = en_examples_index.get((cand, pos)) or en_examples_index.get(
                        (cand, "*")
                    )
                    if examples:
                        for ex in examples:
                            add_unique(grp["examples"], ex, MAX_EXAMPLES_PER_POS)
                            if len(grp["examples"]) >= MAX_EXAMPLES_PER_POS:
                                break
            if len(grp["examples"]) > before:
                enriched_groups += 1
    print(f"Enriched {enriched_groups:,} TH->EN POS groups with English example sentences.")


def attach_ipa(
    en_entries: dict[str, dict],
    ipa_us_map: dict[str, str],
    ipa_uk_map: dict[str, str],
) -> None:
    matched_us = 0
    matched_uk = 0
    for key, entry in en_entries.items():
        us = ipa_us_map.get(key)
        uk = ipa_uk_map.get(key)
        if us:
            entry["ipa_us"] = us
            matched_us += 1
        if uk:
            entry["ipa_uk"] = uk
            matched_uk += 1
    print(
        f"Attached IPA to EN entries: {matched_us:,} US, {matched_uk:,} UK "
        f"(out of {len(en_entries):,})."
    )


def write_sqlite(
    db_path: Path,
    en_entries: dict[str, dict],
    th_entries: dict[str, dict],
) -> tuple[int, int]:
    db_path.parent.mkdir(parents=True, exist_ok=True)
    if db_path.exists():
        db_path.unlink()

    conn = sqlite3.connect(str(db_path))
    cur = conn.cursor()
    cur.executescript(
        """
        PRAGMA page_size = 4096;
        PRAGMA journal_mode = OFF;
        PRAGMA synchronous = OFF;
        PRAGMA temp_store = MEMORY;

        CREATE TABLE meta (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
        );

        CREATE TABLE entries (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            lang TEXT NOT NULL CHECK(lang IN ('en', 'th')),
            word TEXT NOT NULL,
            word_lower TEXT NOT NULL,
            ipa_us TEXT,
            ipa_uk TEXT,
            source TEXT NOT NULL DEFAULT 'offline',
            UNIQUE(lang, word_lower)
        );

        CREATE TABLE pos_groups (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            entry_id INTEGER NOT NULL REFERENCES entries(id) ON DELETE CASCADE,
            pos TEXT NOT NULL,
            pos_order INTEGER NOT NULL DEFAULT 99,
            en_definitions_json TEXT NOT NULL,
            th_translations_json TEXT NOT NULL,
            examples_json TEXT NOT NULL
        );
        """
    )

    total_entries = 0
    total_groups = 0

    for lang, store in (("en", en_entries), ("th", th_entries)):
        for key, entry in sorted(store.items()):
            valid_groups = []
            for pos, grp in entry["pos_groups"].items():
                if grp["en_defs"] or grp["th_trans"]:
                    valid_groups.append((POS_ORDER.get(pos, 99), pos, grp))
            if not valid_groups:
                continue
            valid_groups.sort(key=lambda x: (x[0], x[1]))

            cur.execute(
                "INSERT INTO entries (lang, word, word_lower, ipa_us, ipa_uk, source) VALUES (?, ?, ?, ?, ?, 'offline')",
                (lang, entry["word"], key, entry["ipa_us"], entry["ipa_uk"]),
            )
            entry_id = cur.lastrowid
            total_entries += 1

            for order_val, pos, grp in valid_groups:
                cur.execute(
                    """
                    INSERT INTO pos_groups
                        (entry_id, pos, pos_order, en_definitions_json, th_translations_json, examples_json)
                    VALUES (?, ?, ?, ?, ?, ?)
                    """,
                    (
                        entry_id,
                        pos,
                        order_val,
                        json.dumps(grp["en_defs"], ensure_ascii=False, separators=(",", ":")),
                        json.dumps(grp["th_trans"], ensure_ascii=False, separators=(",", ":")),
                        json.dumps(grp["examples"], ensure_ascii=False, separators=(",", ":")),
                    ),
                )
                total_groups += 1

    cur.executemany(
        "INSERT INTO meta (key, value) VALUES (?, ?)",
        [
            ("schema_version", "2"),
            ("db_version", "2"),
            ("sources", "Yaitron (LEXiTRON), Kaikki Thai Wiktionary, Wordset EN, ipa-dict (US+UK)"),
        ],
    )

    cur.executescript(
        """
        CREATE INDEX idx_entries_lang_word_lower ON entries(lang, word_lower);
        CREATE INDEX idx_pos_groups_entry_id ON pos_groups(entry_id);
        ANALYZE;
        VACUUM;
        """
    )
    conn.commit()
    conn.close()
    return total_entries, total_groups


def compress_db(src: Path, dst: Path) -> None:
    with open(src, "rb") as f_in, gzip.open(dst, "wb", compresslevel=9) as f_out:
        shutil.copyfileobj(f_in, f_out)


def verify_sample_lookups(db_path: Path) -> None:
    conn = sqlite3.connect(str(db_path))
    cur = conn.cursor()
    samples = [
        ("en", "apple"),
        ("en", "run"),
        ("en", "take off"),
        ("th", "สวัสดี"),
        ("th", "กิน"),
        ("th", "โรงเรียน"),
    ]
    print("\nSample verification lookups:")
    for lang, word in samples:
        row = cur.execute(
            "SELECT id, word, ipa_us, ipa_uk FROM entries WHERE lang = ? AND word_lower = ?",
            (lang, word.lower()),
        ).fetchone()
        if not row:
            print(f"  [{lang}] {word} -> NOT FOUND")
            continue
        eid, w, ipa_us, ipa_uk = row
        groups = cur.execute(
            "SELECT pos, en_definitions_json, th_translations_json, examples_json "
            "FROM pos_groups WHERE entry_id = ? ORDER BY pos_order",
            (eid,),
        ).fetchall()
        print(f"  [{lang}] {w} (US={ipa_us}, UK={ipa_uk}) -> {len(groups)} POS groups")
        for pos, en_j, th_j, ex_j in groups[:2]:
            en_d = json.loads(en_j)
            th_t = json.loads(th_j)
            ex_l = json.loads(ex_j)
            print(
                f"      {pos}: en={en_d[:1]} | th={th_t[:2]} | ex={ex_l[:1]}"
            )
    conn.close()


def main() -> int:
    parser = argparse.ArgumentParser(description="Build offline Thai/English SQLite dictionary.")
    parser.add_argument(
        "--include-all-wordset",
        action="store_true",
        help="Also include Wordset English words without a Thai translation.",
    )
    parser.add_argument(
        "--keep-raw-db",
        action="store_true",
        help="Keep uncompressed assets/dict.db alongside assets/dict.db.gz.",
    )
    args = parser.parse_args()

    print("1/5 Downloading/verifying open dictionary datasets...")
    for _, (url, dest) in SOURCES.items():
        download_file(url, dest)

    print("\n2/5 Loading sources and merging entries...")
    en_entries: dict[str, dict] = {}
    th_entries: dict[str, dict] = {}

    ingest_kaikki_thai(SOURCES["kaikki_th"][1], th_entries)
    ingest_yaitron(SOURCES["yaitron"][1], en_entries, th_entries)
    en_examples_index = ingest_wordset(
        SOURCES["wordset"][1],
        en_entries,
        include_unmatched=args.include_all_wordset,
    )
    enrich_thai_english_examples(th_entries, en_examples_index)
    ipa_us_map = load_ipa(SOURCES["ipa_us"][1])
    ipa_uk_map = load_ipa(SOURCES["ipa_uk"][1])
    attach_ipa(en_entries, ipa_us_map, ipa_uk_map)

    print("\n3/5 Writing SQLite database...")
    total_entries, total_groups = write_sqlite(RAW_DB_PATH, en_entries, th_entries)
    raw_mb = RAW_DB_PATH.stat().st_size / 1_048_576
    print(f"SQLite written: {total_entries:,} entries, {total_groups:,} POS groups ({raw_mb:.2f} MB raw).")

    print("\n4/5 Compressing database to assets/dict.db.gz...")
    compress_db(RAW_DB_PATH, GZ_DB_PATH)
    gz_mb = GZ_DB_PATH.stat().st_size / 1_048_576
    print(f"Compressed DB: {GZ_DB_PATH} ({gz_mb:.2f} MB)")

    print("\n5/5 Running sample verification...")
    verify_sample_lookups(RAW_DB_PATH)

    if not args.keep_raw_db and RAW_DB_PATH.exists():
        RAW_DB_PATH.unlink()

    return 0


if __name__ == "__main__":
    sys.exit(main())
