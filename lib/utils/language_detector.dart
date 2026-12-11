import '../models/dictionary_entry.dart';

class LanguageDetector {
  static final RegExp _thaiRegex = RegExp(r'[\u0E00-\u0E7F]');
  static final RegExp _multiSpaceRegex = RegExp(r'\s+');

  /// Auto-detects Thai vs. English from input script.
  /// Any input containing Thai Unicode characters (\u0E00-\u0E7F) is treated as Thai.
  static DictionaryLang detect(String input) {
    return _thaiRegex.hasMatch(input) ? DictionaryLang.th : DictionaryLang.en;
  }

  /// Normalizes a search query: trims edges and collapses repeated spaces.
  static String normalizeQuery(String input) {
    return input.trim().replaceAll(_multiSpaceRegex, ' ');
  }

  /// Returns true if the string contains at least one Thai character.
  static bool containsThai(String input) => _thaiRegex.hasMatch(input);
}
