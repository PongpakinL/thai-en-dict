import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:thai_en_dict/main.dart';
import 'package:thai_en_dict/models/dictionary_entry.dart';
import 'package:thai_en_dict/services/database_service.dart';
import 'package:thai_en_dict/services/online_dictionary_service.dart';
import 'package:thai_en_dict/services/tts_service.dart';
import 'package:thai_en_dict/state/dictionary_controller.dart';

class _FakeTtsService extends TtsService {
  final List<(String, TtsAccent)> spoken = [];

  @override
  Future<void> speak(String text, {TtsAccent accent = TtsAccent.us}) async {
    spoken.add((text, accent));
  }

  @override
  Future<void> stop() async {}
}

class _FakeOnlineService extends OnlineDictionaryService {
  _FakeOnlineService(this.responses);
  final Map<String, DictionaryEntry?> responses;

  @override
  Future<DictionaryEntry?> lookup(String rawQuery) async {
    return responses[rawQuery.toLowerCase()];
  }
}

void main() {
  sqfliteFfiInit();

  late Database db;
  late DatabaseService dbService;
  late _FakeTtsService ttsService;
  late _FakeOnlineService onlineService;
  late DictionaryController controller;

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await DatabaseService.createSchema(db);
    dbService = DatabaseService(injectedDatabase: db);

    final appleId = await db.insert('entries', {
      'lang': 'en',
      'word': 'apple',
      'word_lower': 'apple',
      'ipa_us': '/ˈæpəɫ/',
      'ipa_uk': '/ˈæpəl/',
      'source': 'offline',
    });
    await db.insert('pos_groups', {
      'entry_id': appleId,
      'pos': 'Noun',
      'pos_order': 1,
      'en_definitions_json': '["A round crisp fruit."]',
      'th_translations_json': '["แอปเปิ้ล"]',
      'examples_json': '["An apple a day keeps the doctor away."]',
    });

    final thId = await db.insert('entries', {
      'lang': 'th',
      'word': 'สวัสดี',
      'word_lower': 'สวัสดี',
      'ipa_us': null,
      'ipa_uk': null,
      'source': 'offline',
    });
    await db.insert('pos_groups', {
      'entry_id': thId,
      'pos': 'Interjection',
      'pos_order': 9,
      'en_definitions_json': '["hello", "greetings"]',
      'th_translations_json': '[]',
      'examples_json': '["Hello, nice to meet you."]',
    });

    ttsService = _FakeTtsService();
    onlineService = _FakeOnlineService({
      'neologism': const DictionaryEntry(
        lang: DictionaryLang.en,
        word: 'neologism',
        wordLower: 'neologism',
        ipaUs: '/niˈɑl.ə.dʒɪz.əm/',
        ipaUk: '/niˈɒl.ə.dʒɪz.əm/',
        source: 'online',
        posGroups: [
          PosGroup(
            pos: 'Noun',
            posOrder: 1,
            enDefinitions: ['A newly coined word or expression.'],
            thTranslations: ['คำศัพท์บัญญัติใหม่'],
            examples: ['Selfie was once a neologism.'],
          ),
        ],
      ),
    });

    controller = DictionaryController(
      databaseService: dbService,
      onlineService: onlineService,
      ttsService: ttsService,
    );
    await controller.init();
  });

  tearDown(() async {
    controller.dispose();
    await dbService.close();
  });

  Future<void> enterSearchAndWait(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    // Advance past the 120ms debounce timer in FakeAsync, then let sqflite_common_ffi
    // complete its real isolate query.
    await tester.pump(const Duration(milliseconds: 150));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 80));
    });
    await tester.pumpAndSettle();
  }

  testWidgets('English lookup displays IPA, speaker icon, EN meaning before TH, and examples', (tester) async {
    await tester.pumpWidget(ThaiEnDictApp(controller: controller));
    await tester.pumpAndSettle();

    await enterSearchAndWait(tester, 'app');

    expect(find.text('EN'), findsOneWidget);
    expect(find.text('apple'), findsOneWidget);

    await tester.tap(find.text('apple'));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 80));
    });
    await tester.pumpAndSettle();

    expect(find.text('UK'), findsOneWidget);
    expect(find.text('US'), findsOneWidget);
    expect(find.text('/ˈæpəl/'), findsOneWidget);
    expect(find.text('/ˈæpəɫ/'), findsOneWidget);
    expect(find.byIcon(Icons.volume_up_rounded), findsNWidgets(2));
    expect(find.text('Noun'), findsOneWidget);
    expect(find.text('A round crisp fruit.'), findsOneWidget);
    expect(find.text('แอปเปิ้ล'), findsOneWidget);
    expect(find.text('An apple a day keeps the doctor away.'), findsOneWidget);

    // Verify English Meaning appears above Thai Translation
    final enPos = tester.getTopLeft(find.text('English Meaning')).dy;
    final thPos = tester.getTopLeft(find.text('Thai Translation')).dy;
    final exPos = tester.getTopLeft(find.text('Examples')).dy;
    expect(enPos, lessThan(thPos));
    expect(thPos, lessThan(exPos));

    // Tap UK and US speaker chips
    await tester.tap(find.text('UK'));
    await tester.pump();
    await tester.tap(find.text('US'));
    await tester.pump();
    expect(ttsService.spoken, [
      ('apple', TtsAccent.uk),
      ('apple', TtsAccent.us),
    ]);
  });

  testWidgets('Thai lookup displays POS, English meaning, examples, and no speaker icon', (tester) async {
    await tester.pumpWidget(ThaiEnDictApp(controller: controller));
    await tester.pumpAndSettle();

    await enterSearchAndWait(tester, 'สวัส');

    expect(find.text('TH'), findsOneWidget);
    await tester.tap(find.text('สวัสดี'));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 80));
    });
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.volume_up_rounded), findsNothing);
    expect(find.text('Interjection'), findsOneWidget);
    expect(find.text('hello'), findsOneWidget);
    expect(find.text('Hello, nice to meet you.'), findsOneWidget);
  });

  testWidgets('Online fallback searches without storing in offline corpus and opens MeaningScreen', (tester) async {
    await tester.pumpWidget(ThaiEnDictApp(controller: controller));
    await tester.pumpAndSettle();

    await enterSearchAndWait(tester, 'neologism');

    expect(find.text('Search online'), findsOneWidget);
    await tester.tap(find.text('Search online'));
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();

    expect(find.text('Online result'), findsOneWidget);
    expect(find.text('A newly coined word or expression.'), findsOneWidget);
    expect(find.text('คำศัพท์บัญญัติใหม่'), findsOneWidget);

    // Verify it is NOT stored in the offline SQLite corpus
    final cached = await tester.runAsync(() => dbService.lookupExact('neologism'));
    expect(cached, isNull);
  });

  testWidgets('Search field auto-focuses on launch and when returning from MeaningScreen', (tester) async {
    await tester.pumpWidget(ThaiEnDictApp(controller: controller));
    await tester.pumpAndSettle();

    // Auto-focused on launch
    final textField = tester.widget<TextField>(find.byType(TextField));
    expect(textField.autofocus, isTrue);
    expect(textField.focusNode!.hasFocus, isTrue);

    // Open MeaningScreen
    await enterSearchAndWait(tester, 'apple');
    await tester.tap(find.text('apple').last);
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 80));
    });
    await tester.pumpAndSettle();

    // Return from MeaningScreen
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Re-focused automatically upon return
    final returnedField = tester.widget<TextField>(find.byType(TextField));
    expect(returnedField.focusNode!.hasFocus, isTrue);
  });
}
