import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/dictionary_entry.dart';
import '../utils/language_detector.dart';

class DatabaseService {
  DatabaseService({Database? injectedDatabase}) : _db = injectedDatabase;

  static const String _dbFileName = 'thai_en_dict_v2.db';
  static const String _assetPath = 'assets/dict.db.gz';

  Database? _db;

  bool get isReady => _db != null;

  /// Initializes the SQLite database, unpacking the bundled gzipped asset on first run.
  Future<void> init() async {
    if (_db != null) return;

    final databasesDir = await getDatabasesPath();
    final dbPath = p.join(databasesDir, _dbFileName);
    final dbFile = File(dbPath);

    if (!await dbFile.exists() || await dbFile.length() == 0) {
      await dbFile.parent.create(recursive: true);
      final assetBytes = await rootBundle.load(_assetPath);
      final compressed = assetBytes.buffer.asUint8List(
        assetBytes.offsetInBytes,
        assetBytes.lengthInBytes,
      );

      // Decompress in a background isolate so startup stays responsive.
      final rawBytes = await Isolate.run(() => gzip.decode(compressed));

      final tmpFile = File('$dbPath.tmp');
      await tmpFile.writeAsBytes(rawBytes, flush: true);
      await tmpFile.rename(dbPath);
    }

    _db = await openDatabase(
      dbPath,
      version: 2,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
    );
  }

  /// Creates an empty schema (useful for unit tests with in-memory databases).
  static Future<void> createSchema(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS meta (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS entries (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        lang TEXT NOT NULL CHECK(lang IN ('en', 'th')),
        word TEXT NOT NULL,
        word_lower TEXT NOT NULL,
        ipa_us TEXT,
        ipa_uk TEXT,
        source TEXT NOT NULL DEFAULT 'offline',
        UNIQUE(lang, word_lower)
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS pos_groups (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        entry_id INTEGER NOT NULL REFERENCES entries(id) ON DELETE CASCADE,
        pos TEXT NOT NULL,
        pos_order INTEGER NOT NULL DEFAULT 99,
        en_definitions_json TEXT NOT NULL,
        th_translations_json TEXT NOT NULL,
        examples_json TEXT NOT NULL
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_entries_lang_word_lower ON entries(lang, word_lower)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_pos_groups_entry_id ON pos_groups(entry_id)',
    );
  }

  Database get _database {
    final db = _db;
    if (db == null) {
      throw StateError('DatabaseService.init() must be called before querying.');
    }
    return db;
  }

  /// Fast indexed prefix autocomplete for words and multi-word phrases.
  Future<List<SearchSuggestion>> searchSuggestions(
    String rawQuery, {
    int limit = 25,
  }) async {
    final normalized = LanguageDetector.normalizeQuery(rawQuery);
    if (normalized.isEmpty) return const [];

    final lang = LanguageDetector.detect(normalized);
    final prefix = normalized.toLowerCase();
    final upperBound = _prefixUpperBound(prefix);

    // Range scan uses idx_entries_lang_word_lower directly for instant autocomplete.
    final rows = await _database.rawQuery(
      '''
      SELECT e.id, e.lang, e.word, e.word_lower,
             (SELECT g.en_definitions_json FROM pos_groups g WHERE g.entry_id = e.id ORDER BY g.pos_order ASC LIMIT 1) AS en_defs,
             (SELECT g.th_translations_json FROM pos_groups g WHERE g.entry_id = e.id ORDER BY g.pos_order ASC LIMIT 1) AS th_trans
      FROM entries e
      WHERE e.lang = ? AND e.word_lower >= ? AND e.word_lower < ?
      ORDER BY
        CASE WHEN e.word_lower = ? THEN 0 ELSE 1 END,
        LENGTH(e.word_lower) ASC,
        e.word_lower ASC
      LIMIT ?
      ''',
      [lang.code, prefix, upperBound, prefix, limit],
    );

    return rows.map((row) {
      final rowLang = DictionaryLang.fromCode((row['lang'] as String?) ?? 'en');
      final preview = _extractPreview(
        rowLang,
        enDefsJson: row['en_defs'] as String?,
        thTransJson: row['th_trans'] as String?,
      );
      return SearchSuggestion(
        lang: rowLang,
        word: (row['word'] as String?) ?? '',
        preview: preview,
      );
    }).toList(growable: false);
  }

  /// Looks up an exact word or phrase (case-insensitive for English).
  Future<DictionaryEntry?> lookupExact(
    String rawQuery, {
    DictionaryLang? lang,
  }) async {
    final normalized = LanguageDetector.normalizeQuery(rawQuery);
    if (normalized.isEmpty) return null;

    final targetLang = lang ?? LanguageDetector.detect(normalized);
    final lower = normalized.toLowerCase();

    final entryRows = await _database.query(
      'entries',
      where: 'lang = ? AND word_lower = ?',
      whereArgs: [targetLang.code, lower],
      limit: 1,
    );
    if (entryRows.isEmpty) return null;

    final entryRow = entryRows.first;
    final entryId = entryRow['id'] as int;

    final groupRows = await _database.query(
      'pos_groups',
      where: 'entry_id = ?',
      whereArgs: [entryId],
      orderBy: 'pos_order ASC, pos ASC',
    );

    return DictionaryEntry(
      id: entryId,
      lang: DictionaryLang.fromCode((entryRow['lang'] as String?) ?? 'en'),
      word: (entryRow['word'] as String?) ?? normalized,
      wordLower: (entryRow['word_lower'] as String?) ?? lower,
      ipaUs: entryRow['ipa_us'] as String?,
      ipaUk: entryRow['ipa_uk'] as String?,
      source: (entryRow['source'] as String?) ?? 'offline',
      posGroups: groupRows.map(PosGroup.fromMap).toList(growable: false),
    );
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }

  static String _prefixUpperBound(String prefix) {
    final lastCodeUnit = prefix.codeUnitAt(prefix.length - 1);
    return prefix.substring(0, prefix.length - 1) +
        String.fromCharCode(lastCodeUnit + 1);
  }

  static String _extractPreview(
    DictionaryLang lang, {
    String? enDefsJson,
    String? thTransJson,
  }) {
    if (lang == DictionaryLang.en) {
      final th = _firstFromJsonList(thTransJson);
      if (th.isNotEmpty) return th;
      return _firstFromJsonList(enDefsJson);
    }
    return _firstFromJsonList(enDefsJson);
  }

  static String _firstFromJsonList(String? raw) {
    if (raw == null || raw.isEmpty) return '';
    try {
      final list = jsonDecode(raw);
      if (list is List && list.isNotEmpty) {
        return list.take(2).map((e) => e.toString().trim()).where((s) => s.isNotEmpty).join(', ');
      }
    } catch (_) {}
    return '';
  }
}
