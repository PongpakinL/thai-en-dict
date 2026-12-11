import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/dictionary_entry.dart';
import '../services/database_service.dart';
import '../services/online_dictionary_service.dart';
import '../services/tts_service.dart';
import '../utils/language_detector.dart';

class DictionaryController extends ChangeNotifier {
  DictionaryController({
    required DatabaseService databaseService,
    required OnlineDictionaryService onlineService,
    required TtsService ttsService,
  })  : _db = databaseService,
        _online = onlineService,
        _tts = ttsService;

  final DatabaseService _db;
  final OnlineDictionaryService _online;
  final TtsService _tts;

  bool _isInitializing = true;
  String? _initError;

  String _query = '';
  List<SearchSuggestion> _suggestions = const [];
  bool _isSearchingOffline = false;

  bool _isSearchingOnline = false;
  String? _onlineError;
  bool _onlineNotFound = false;

  Timer? _debounce;
  int _searchToken = 0;
  bool _disposed = false;

  void _safeNotify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  bool get isInitializing => _isInitializing;
  String? get initError => _initError;

  String get query => _query;
  String get normalizedQuery => LanguageDetector.normalizeQuery(_query);
  DictionaryLang get detectedLang => LanguageDetector.detect(_query);

  List<SearchSuggestion> get suggestions => _suggestions;
  bool get isSearchingOffline => _isSearchingOffline;

  bool get isSearchingOnline => _isSearchingOnline;
  String? get onlineError => _onlineError;
  bool get onlineNotFound => _onlineNotFound;

  Future<void> init() async {
    _isInitializing = true;
    _initError = null;
    _safeNotify();

    try {
      await _db.init();
      _isInitializing = false;
      _safeNotify();
    } catch (e) {
      _isInitializing = false;
      _initError = 'Failed to prepare offline dictionary: $e';
      _safeNotify();
    }
  }

  void onQueryChanged(String value) {
    _query = value;
    _onlineError = null;
    _onlineNotFound = false;
    _debounce?.cancel();

    final normalized = LanguageDetector.normalizeQuery(value);
    if (normalized.isEmpty) {
      _suggestions = const [];
      _isSearchingOffline = false;
      _safeNotify();
      return;
    }

    _isSearchingOffline = true;
    _safeNotify();

    final token = ++_searchToken;
    _debounce = Timer(const Duration(milliseconds: 120), () async {
      try {
        final results = await _db.searchSuggestions(normalized);
        if (token != _searchToken || _disposed) return;
        _suggestions = results;
      } catch (_) {
        if (token != _searchToken || _disposed) return;
        _suggestions = const [];
      } finally {
        if (token == _searchToken && !_disposed) {
          _isSearchingOffline = false;
          _safeNotify();
        }
      }
    });
  }

  void clearQuery() {
    onQueryChanged('');
  }

  /// Looks up an exact word/phrase in the offline database.
  Future<DictionaryEntry?> lookupOffline(
    String word, {
    DictionaryLang? lang,
  }) async {
    return _db.lookupExact(word, lang: lang);
  }

  /// Searches online for [rawQuery] without storing it in the offline corpus,
  /// returning the fetched [DictionaryEntry] (or null if not found / failed).
  Future<DictionaryEntry?> searchOnline(String rawQuery) async {
    final normalized = LanguageDetector.normalizeQuery(rawQuery);
    if (normalized.isEmpty) return null;

    _isSearchingOnline = true;
    _onlineError = null;
    _onlineNotFound = false;
    _safeNotify();

    try {
      final fetched = await _online.lookup(normalized);
      if (fetched == null) {
        _onlineNotFound = true;
        return null;
      }
      return fetched;
    } on OnlineLookupException catch (e) {
      _onlineError = e.message;
      return null;
    } catch (_) {
      _onlineError = 'Online search failed. Please try again.';
      return null;
    } finally {
      _isSearchingOnline = false;
      _safeNotify();
    }
  }

  Future<void> speakEnglish(String word, {TtsAccent accent = TtsAccent.us}) async {
    await _tts.speak(word, accent: accent);
  }

  Future<void> stopSpeaking() async {
    await _tts.stop();
  }

  @override
  void dispose() {
    _disposed = true;
    _debounce?.cancel();
    _online.dispose();
    super.dispose();
  }
}
