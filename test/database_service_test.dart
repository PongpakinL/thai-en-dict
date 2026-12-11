import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:thai_en_dict/models/dictionary_entry.dart';
import 'package:thai_en_dict/services/database_service.dart';

void main() {
  sqfliteFfiInit();

  late Database db;
  late DatabaseService service;

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await DatabaseService.createSchema(db);
    service = DatabaseService(injectedDatabase: db);

    // Seed sample offline entries
    final appleId = await db.insert('entries', {
      'lang': 'en',
      'word': 'apple',
      'word_lower': 'apple',
      'ipa_us': '/ˈæp.əl/',
      'ipa_uk': '/ˈæp.əl/',
      'source': 'offline',
    });
    await db.insert('pos_groups', {
      'entry_id': appleId,
      'pos': 'Noun',
      'pos_order': 1,
      'en_definitions_json': '["A round fruit with red or green skin."]',
      'th_translations_json': '["แอปเปิ้ล"]',
      'examples_json': '["She ate a fresh apple."]',
    });

    final applyId = await db.insert('entries', {
      'lang': 'en',
      'word': 'apply',
      'word_lower': 'apply',
      'ipa_us': '/əˈplaɪ/',
      'ipa_uk': '/əˈplaɪ/',
      'source': 'offline',
    });
    await db.insert('pos_groups', {
      'entry_id': applyId,
      'pos': 'Verb',
      'pos_order': 2,
      'en_definitions_json': '["To make a formal request."]',
      'th_translations_json': '["สมัคร", "นำไปใช้"]',
      'examples_json': '["I will apply for the job."]',
    });

    final takeOffId = await db.insert('entries', {
      'lang': 'en',
      'word': 'take off',
      'word_lower': 'take off',
      'ipa_us': null,
      'ipa_uk': null,
      'source': 'offline',
    });
    await db.insert('pos_groups', {
      'entry_id': takeOffId,
      'pos': 'Verb',
      'pos_order': 2,
      'en_definitions_json': '["To leave the ground and begin to fly."]',
      'th_translations_json': '["ขึ้นบิน", "ถอดออก"]',
      'examples_json': '["The plane will take off soon."]',
    });

    final sawasdeeId = await db.insert('entries', {
      'lang': 'th',
      'word': 'สวัสดี',
      'word_lower': 'สวัสดี',
      'ipa_us': null,
      'ipa_uk': null,
      'source': 'offline',
    });
    await db.insert('pos_groups', {
      'entry_id': sawasdeeId,
      'pos': 'Interjection',
      'pos_order': 9,
      'en_definitions_json': '["hello", "greetings"]',
      'th_translations_json': '[]',
      'examples_json': '["Hello, how are you today?"]',
    });
  });

  tearDown(() async {
    await service.close();
  });

  group('DatabaseService', () {
    test('returns prefix suggestions for English with exact match first', () async {
      final suggestions = await service.searchSuggestions('app');
      expect(suggestions.map((s) => s.word).toList(), ['apple', 'apply']);
      expect(suggestions.first.preview, 'แอปเปิ้ล');

      final exactFirst = await service.searchSuggestions('apple');
      expect(exactFirst.length, 1);
      expect(exactFirst.first.word, 'apple');
    });

    test('supports multi-word phrases in suggestions and exact lookup', () async {
      final suggestions = await service.searchSuggestions('take o');
      expect(suggestions.map((s) => s.word).toList(), ['take off']);

      final entry = await service.lookupExact('  TAKE   OFF ');
      expect(entry, isNotNull);
      expect(entry!.word, 'take off');
      expect(entry.posGroups.first.thTranslations, contains('ขึ้นบิน'));
    });

    test('supports Thai prefix search and exact lookup', () async {
      final suggestions = await service.searchSuggestions('สวัส');
      expect(suggestions.length, 1);
      expect(suggestions.first.word, 'สวัสดี');
      expect(suggestions.first.preview, 'hello, greetings');

      final entry = await service.lookupExact('สวัสดี');
      expect(entry, isNotNull);
      expect(entry!.lang, DictionaryLang.th);
      expect(entry.posGroups.first.pos, 'Interjection');
      expect(entry.posGroups.first.examples, isNotEmpty);
    });
  });
}
