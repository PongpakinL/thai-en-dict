import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../models/dictionary_entry.dart';
import '../utils/language_detector.dart';

class OnlineLookupException implements Exception {
  const OnlineLookupException(this.message);
  final String message;

  @override
  String toString() => message;
}

class OnlineDictionaryService {
  OnlineDictionaryService({http.Client? client})
      : _client = client ?? http.Client();

  final http.Client _client;
  static const Duration _timeout = Duration(seconds: 12);

  static final RegExp _htmlTagRegex = RegExp(r'<[^>]*>');
  static final RegExp _multiSpaceRegex = RegExp(r'\s+');

  static const Map<String, int> _posOrderMap = {
    'Noun': 1,
    'Verb': 2,
    'Adjective': 3,
    'Adverb': 4,
    'Pronoun': 5,
    'Preposition': 6,
    'Conjunction': 7,
    'Determiner': 8,
    'Interjection': 9,
    'Phrase': 10,
    'Idiom': 11,
    'Other': 99,
  };

  /// Looks up a word or phrase online using structured public dictionary/translation APIs.
  /// Returns null if no online entry could be found; throws [OnlineLookupException] on network errors.
  Future<DictionaryEntry?> lookup(String rawQuery) async {
    final query = LanguageDetector.normalizeQuery(rawQuery);
    if (query.isEmpty) return null;

    final lang = LanguageDetector.detect(query);
    try {
      if (lang == DictionaryLang.en) {
        return await _lookupEnglish(query);
      } else {
        return await _lookupThai(query);
      }
    } on SocketException {
      throw const OnlineLookupException(
        'No internet connection. Please check your network and try again.',
      );
    } on TimeoutException {
      throw const OnlineLookupException(
        'Online lookup timed out. Please try again.',
      );
    } on http.ClientException {
      throw const OnlineLookupException(
        'Could not reach online dictionary service.',
      );
    }
  }

  Future<DictionaryEntry?> _lookupEnglish(String query) async {
    String? ipaUs;
    String? ipaUk;
    final groupsByPos = <String, _MutablePosGroup>{};

    // 1. Free Dictionary API (English definitions, US/UK IPA, POS, examples)
    final freeDictUri = Uri.parse(
      'https://api.dictionaryapi.dev/api/v2/entries/en/${Uri.encodeComponent(query)}',
    );
    try {
      final resp = await _client.get(freeDictUri).timeout(_timeout);
      if (resp.statusCode == 200) {
        final decoded = jsonDecode(resp.body);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is! Map<String, dynamic>) continue;
            final extracted = _extractIpaVariants(item);
            ipaUs ??= extracted.us;
            ipaUk ??= extracted.uk;
            final meanings = item['meanings'];
            if (meanings is! List) continue;
            for (final meaning in meanings) {
              if (meaning is! Map<String, dynamic>) continue;
              final pos = _normalizePos(meaning['partOfSpeech'] as String?);
              final grp = groupsByPos.putIfAbsent(pos, () => _MutablePosGroup(pos));
              final defs = meaning['definitions'];
              if (defs is! List) continue;
              for (final d in defs) {
                if (d is! Map<String, dynamic>) continue;
                final defText = _cleanText(d['definition'] as String?);
                if (defText.isNotEmpty) grp.addEnDef(defText);
                final exText = _cleanText(d['example'] as String?);
                if (exText.isNotEmpty) grp.addExample(exText);
              }
            }
          }
        }
      }
    } on TimeoutException {
      // Allow fallback to MyMemory / Wiktionary if Free Dictionary times out.
    }

    // 2. If Free Dictionary had nothing (e.g. phrase), try Wiktionary REST API (EN section)
    if (groupsByPos.isEmpty) {
      await _fetchWiktionaryDefinitions(query, langCode: 'en', into: groupsByPos);
    }

    // 3. MyMemory API for Thai translations
    final thTranslations = await _fetchMyMemoryTranslations(
      query,
      langPair: 'en|th',
      expectThai: true,
    );

    if (groupsByPos.isEmpty && thTranslations.isEmpty) {
      return null;
    }

    if (groupsByPos.isEmpty) {
      final grp = _MutablePosGroup('Phrase');
      for (final t in thTranslations) {
        grp.addThTrans(t);
      }
      groupsByPos['Phrase'] = grp;
    } else if (thTranslations.isNotEmpty) {
      // Attach Thai translations to the primary POS group(s)
      final sortedKeys = _sortedPosKeys(groupsByPos.keys);
      final primary = groupsByPos[sortedKeys.first]!;
      for (final t in thTranslations) {
        primary.addThTrans(t);
      }
    }

    return DictionaryEntry(
      lang: DictionaryLang.en,
      word: query,
      wordLower: query.toLowerCase(),
      ipaUs: ipaUs,
      ipaUk: ipaUk,
      source: 'online',
      posGroups: _buildPosGroups(groupsByPos),
    );
  }

  Future<DictionaryEntry?> _lookupThai(String query) async {
    final groupsByPos = <String, _MutablePosGroup>{};

    // 1. Wiktionary REST API for Thai headwords (POS, English definitions, examples)
    await _fetchWiktionaryDefinitions(query, langCode: 'th', into: groupsByPos);

    // 2. MyMemory API for English translations (supplements or serves as fallback)
    final enTranslations = await _fetchMyMemoryTranslations(
      query,
      langPair: 'th|en',
      expectThai: false,
    );

    if (groupsByPos.isEmpty && enTranslations.isEmpty) {
      return null;
    }

    if (groupsByPos.isEmpty) {
      final grp = _MutablePosGroup('Other');
      for (final t in enTranslations) {
        grp.addEnDef(t);
      }
      groupsByPos['Other'] = grp;
    } else if (enTranslations.isNotEmpty) {
      final sortedKeys = _sortedPosKeys(groupsByPos.keys);
      final primary = groupsByPos[sortedKeys.first]!;
      for (final t in enTranslations) {
        primary.addEnDef(t);
      }
    }

    return DictionaryEntry(
      lang: DictionaryLang.th,
      word: query,
      wordLower: query.toLowerCase(),
      source: 'online',
      posGroups: _buildPosGroups(groupsByPos),
    );
  }

  Future<void> _fetchWiktionaryDefinitions(
    String query, {
    required String langCode,
    required Map<String, _MutablePosGroup> into,
  }) async {
    final uri = Uri.parse(
      'https://en.wiktionary.org/api/rest_v1/page/definition/${Uri.encodeComponent(query)}',
    );
    try {
      final resp = await _client.get(
        uri,
        headers: const {'User-Agent': 'ThaiEnDictApp/1.0'},
      ).timeout(_timeout);
      if (resp.statusCode != 200) return;

      final decoded = jsonDecode(resp.body);
      if (decoded is! Map<String, dynamic>) return;
      final section = decoded[langCode];
      if (section is! List) return;

      for (final item in section) {
        if (item is! Map<String, dynamic>) continue;
        final pos = _normalizePos(item['partOfSpeech'] as String?);
        final defs = item['definitions'];
        if (defs is! List) continue;
        final grp = into.putIfAbsent(pos, () => _MutablePosGroup(pos));
        for (final d in defs) {
          if (d is! Map<String, dynamic>) continue;
          final defText = _stripHtml(d['definition'] as String?);
          if (defText.isNotEmpty) grp.addEnDef(defText);
          final parsedExamples = d['parsedExamples'];
          if (parsedExamples is List) {
            for (final ex in parsedExamples) {
              if (ex is! Map<String, dynamic>) continue;
              if (langCode == 'th') {
                // For TH->EN entries, keep only English example sentences.
                final trText = _stripHtml(ex['translation'] as String?);
                if (trText.isNotEmpty && !LanguageDetector.containsThai(trText)) {
                  grp.addExample(trText);
                }
              } else {
                final exText = _stripHtml(ex['example'] as String?);
                if (exText.isNotEmpty) {
                  grp.addExample(exText);
                }
              }
            }
          }
        }
        if (grp.enDefs.isEmpty && grp.examples.isEmpty) {
          into.remove(pos);
        }
      }
    } on TimeoutException {
      // Ignore timeout so other sources can still answer.
    }
  }

  Future<List<String>> _fetchMyMemoryTranslations(
    String query, {
    required String langPair,
    required bool expectThai,
  }) async {
    final uri = Uri.https('api.mymemory.translated.net', '/get', {
      'q': query,
      'langpair': langPair,
    });
    final resp = await _client.get(uri).timeout(_timeout);
    if (resp.statusCode != 200) return const [];

    final decoded = jsonDecode(resp.body);
    if (decoded is! Map<String, dynamic>) return const [];

    final results = <String>[];
    void addIfValid(String? raw) {
      final cleaned = _cleanText(raw);
      if (cleaned.isEmpty) return;
      if (cleaned.toLowerCase() == query.toLowerCase()) return;
      if (expectThai && !LanguageDetector.containsThai(cleaned)) return;
      if (!expectThai && LanguageDetector.containsThai(cleaned)) return;
      final lower = cleaned.toLowerCase();
      if (!results.any((e) => e.toLowerCase() == lower)) {
        results.add(cleaned);
      }
    }

    final responseData = decoded['responseData'];
    if (responseData is Map<String, dynamic>) {
      addIfValid(responseData['translatedText'] as String?);
    }

    final matches = decoded['matches'];
    if (matches is List) {
      for (final m in matches) {
        if (m is! Map<String, dynamic>) continue;
        final quality = num.tryParse('${m['quality'] ?? 0}') ?? 0;
        if (quality < 50 && results.isNotEmpty) continue;
        addIfValid(m['translation'] as String?);
        if (results.length >= 5) break;
      }
    }

    return results;
  }

  ({String? us, String? uk}) _extractIpaVariants(Map<String, dynamic> item) {
    String? us;
    String? uk;
    String? fallback;

    final phonetics = item['phonetics'];
    if (phonetics is List) {
      for (final p in phonetics) {
        if (p is! Map<String, dynamic>) continue;
        final text = _cleanText(p['text'] as String?);
        if (text.isEmpty) continue;
        final audio = (p['audio'] as String? ?? '').toLowerCase();
        if (audio.contains('-us.') || audio.contains('_us')) {
          us ??= text;
        } else if (audio.contains('-uk.') || audio.contains('_uk')) {
          uk ??= text;
        } else {
          fallback ??= text;
        }
      }
    }

    final direct = _cleanText(item['phonetic'] as String?);
    fallback ??= direct.isNotEmpty ? direct : null;

    us ??= fallback;
    uk ??= fallback;
    return (us: us, uk: uk);
  }

  String _normalizePos(String? raw) {
    if (raw == null || raw.trim().isEmpty) return 'Other';
    final lower = raw.trim().toLowerCase();
    for (final key in _posOrderMap.keys) {
      if (key.toLowerCase() == lower) return key;
    }
    return lower[0].toUpperCase() + lower.substring(1);
  }

  List<String> _sortedPosKeys(Iterable<String> keys) {
    final list = keys.toList();
    list.sort((a, b) {
      final oa = _posOrderMap[a] ?? 99;
      final ob = _posOrderMap[b] ?? 99;
      if (oa != ob) return oa.compareTo(ob);
      return a.compareTo(b);
    });
    return list;
  }

  List<PosGroup> _buildPosGroups(Map<String, _MutablePosGroup> map) {
    final keys = _sortedPosKeys(map.keys);
    return keys.map((k) {
      final g = map[k]!;
      return PosGroup(
        pos: g.pos,
        posOrder: _posOrderMap[g.pos] ?? 99,
        enDefinitions: List.unmodifiable(g.enDefs),
        thTranslations: List.unmodifiable(g.thTrans),
        examples: List.unmodifiable(g.examples),
      );
    }).toList(growable: false);
  }

  String _stripHtml(String? raw) {
    if (raw == null || raw.isEmpty) return '';
    final withoutTags = raw.replaceAll(_htmlTagRegex, '');
    final decoded = withoutTags
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&nbsp;', ' ');
    return _cleanText(decoded);
  }

  String _cleanText(String? raw) {
    if (raw == null) return '';
    return raw.replaceAll(_multiSpaceRegex, ' ').trim();
  }

  void dispose() {
    _client.close();
  }
}

class _MutablePosGroup {
  _MutablePosGroup(this.pos);
  final String pos;
  final List<String> enDefs = [];
  final List<String> thTrans = [];
  final List<String> examples = [];

  void addEnDef(String value) {
    if (enDefs.length >= 6) return;
    if (!enDefs.any((e) => e.toLowerCase() == value.toLowerCase())) {
      enDefs.add(value);
    }
  }

  void addThTrans(String value) {
    if (thTrans.length >= 6) return;
    if (!thTrans.any((e) => e.toLowerCase() == value.toLowerCase())) {
      thTrans.add(value);
    }
  }

  void addExample(String value) {
    if (examples.length >= 4) return;
    if (!examples.any((e) => e.toLowerCase() == value.toLowerCase())) {
      examples.add(value);
    }
  }
}
