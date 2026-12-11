import 'package:flutter_test/flutter_test.dart';
import 'package:thai_en_dict/models/dictionary_entry.dart';
import 'package:thai_en_dict/utils/language_detector.dart';

void main() {
  group('LanguageDetector', () {
    test('detects English single word and phrase', () {
      expect(LanguageDetector.detect('apple'), DictionaryLang.en);
      expect(LanguageDetector.detect('take off'), DictionaryLang.en);
      expect(LanguageDetector.detect('  Hello World  '), DictionaryLang.en);
    });

    test('detects Thai single word and phrase', () {
      expect(LanguageDetector.detect('สวัสดี'), DictionaryLang.th);
      expect(LanguageDetector.detect('ขอบคุณมาก'), DictionaryLang.th);
      expect(LanguageDetector.detect('ไม่เป็นไร'), DictionaryLang.th);
    });

    test('treats mixed Thai and Latin input as Thai', () {
      expect(LanguageDetector.detect('ร้าน coffee'), DictionaryLang.th);
    });

    test('normalizes whitespace cleanly', () {
      expect(LanguageDetector.normalizeQuery('  take   off  '), 'take off');
      expect(LanguageDetector.normalizeQuery('   '), '');
      expect(LanguageDetector.normalizeQuery('\tสวัสดี  ครับ\n'), 'สวัสดี ครับ');
    });
  });
}
