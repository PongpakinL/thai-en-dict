import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:thai_en_dict/models/dictionary_entry.dart';
import 'package:thai_en_dict/services/online_dictionary_service.dart';

void main() {
  group('OnlineDictionaryService', () {
    test('merges Free Dictionary API and MyMemory for English words', () async {
      final mockClient = MockClient((request) async {
        if (request.url.host == 'api.dictionaryapi.dev') {
          return http.Response(
            jsonEncode([
              {
                'word': 'serendipity',
                'phonetic': '/ˌsɛr.ənˈdɪp.ɪ.ti/',
                'meanings': [
                  {
                    'partOfSpeech': 'noun',
                    'definitions': [
                      {
                        'definition': 'An unsought, unintended, and/or unexpected, but fortunate, discovery.',
                        'example': 'Finding that book was pure serendipity.',
                      },
                    ],
                  },
                ],
              },
            ]),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (request.url.host == 'api.mymemory.translated.net') {
          return http.Response(
            jsonEncode({
              'responseData': {'translatedText': 'ความโชคดีโดยบังเอิญ'},
              'matches': [],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('Not Found', 404);
      });

      final service = OnlineDictionaryService(client: mockClient);
      final entry = await service.lookup('serendipity');

      expect(entry, isNotNull);
      expect(entry!.lang, DictionaryLang.en);
      expect(entry.isFromOnline, isTrue);
      expect(entry.ipaUs, '/ˌsɛr.ənˈdɪp.ɪ.ti/');
      expect(entry.ipaUk, '/ˌsɛr.ənˈdɪp.ɪ.ti/');
      expect(entry.posGroups.length, 1);
      expect(entry.posGroups.first.pos, 'Noun');
      expect(entry.posGroups.first.enDefinitions.first, contains('fortunate'));
      expect(entry.posGroups.first.thTranslations, ['ความโชคดีโดยบังเอิญ']);
      expect(entry.posGroups.first.examples.first, contains('pure serendipity'));
    });

    test('parses Wiktionary HTML and MyMemory for Thai words', () async {
      final mockClient = MockClient((request) async {
        if (request.url.host == 'en.wiktionary.org') {
          return http.Response(
            jsonEncode({
              'th': [
                {
                  'partOfSpeech': 'Verb',
                  'definitions': [
                    {
                      'definition': '<span>to <b>eat</b>; to consume</span>',
                      'parsedExamples': [
                        {
                          'example': 'กินข้าว',
                          'translation': 'to eat rice',
                        },
                      ],
                    },
                  ],
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        if (request.url.host == 'api.mymemory.translated.net') {
          return http.Response(
            jsonEncode({
              'responseData': {'translatedText': 'eat'},
              'matches': [],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }
        return http.Response('Not Found', 404);
      });

      final service = OnlineDictionaryService(client: mockClient);
      final entry = await service.lookup('กิน');

      expect(entry, isNotNull);
      expect(entry!.lang, DictionaryLang.th);
      expect(entry.posGroups.first.pos, 'Verb');
      expect(entry.posGroups.first.enDefinitions, contains('to eat; to consume'));
      expect(entry.posGroups.first.examples, ['to eat rice']);
    });

    test('throws OnlineLookupException when offline', () async {
      final mockClient = MockClient((_) async {
        throw const SocketException('Network unreachable');
      });

      final service = OnlineDictionaryService(client: mockClient);
      expect(
        () => service.lookup('apple'),
        throwsA(isA<OnlineLookupException>()),
      );
    });
  });
}
