import 'dart:convert';

enum DictionaryLang {
  en,
  th;

  String get code => name;

  String get displayLabel => this == DictionaryLang.en ? 'EN' : 'TH';

  static DictionaryLang fromCode(String code) {
    return code.toLowerCase() == 'th' ? DictionaryLang.th : DictionaryLang.en;
  }
}

class PosGroup {
  const PosGroup({
    required this.pos,
    required this.posOrder,
    required this.enDefinitions,
    required this.thTranslations,
    required this.examples,
  });

  final String pos;
  final int posOrder;
  final List<String> enDefinitions;
  final List<String> thTranslations;
  final List<String> examples;

  factory PosGroup.fromMap(Map<String, Object?> map) {
    return PosGroup(
      pos: (map['pos'] as String?) ?? 'Other',
      posOrder: (map['pos_order'] as int?) ?? 99,
      enDefinitions: _decodeStringList(map['en_definitions_json'] as String?),
      thTranslations: _decodeStringList(map['th_translations_json'] as String?),
      examples: _decodeStringList(map['examples_json'] as String?),
    );
  }

  Map<String, Object?> toDbMap(int entryId) {
    return {
      'entry_id': entryId,
      'pos': pos,
      'pos_order': posOrder,
      'en_definitions_json': jsonEncode(enDefinitions),
      'th_translations_json': jsonEncode(thTranslations),
      'examples_json': jsonEncode(examples),
    };
  }

  static List<String> _decodeStringList(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toList(growable: false);
      }
    } catch (_) {
      // Ignore malformed JSON gracefully.
    }
    return const [];
  }
}

class DictionaryEntry {
  const DictionaryEntry({
    this.id,
    required this.lang,
    required this.word,
    required this.wordLower,
    this.ipaUs,
    this.ipaUk,
    this.source = 'offline',
    required this.posGroups,
  });

  final int? id;
  final DictionaryLang lang;
  final String word;
  final String wordLower;
  final String? ipaUs;
  final String? ipaUk;
  final String source;
  final List<PosGroup> posGroups;

  bool get isFromOnline => source == 'online';
}

class SearchSuggestion {
  const SearchSuggestion({
    required this.lang,
    required this.word,
    required this.preview,
  });

  final DictionaryLang lang;
  final String word;
  final String preview;
}
