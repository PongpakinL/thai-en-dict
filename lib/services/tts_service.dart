import 'package:flutter/services.dart';

enum TtsAccent {
  us('en-US'),
  uk('en-GB');

  const TtsAccent(this.localeCode);
  final String localeCode;
}

/// Offline Android Text-to-Speech via native MethodChannel (zero KGP plugin deps).
class TtsService {
  TtsService({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('com.thaiendict/tts');

  final MethodChannel _channel;

  Future<void> speak(String text, {TtsAccent accent = TtsAccent.us}) async {
    final cleaned = text.trim();
    if (cleaned.isEmpty) return;
    try {
      await _channel.invokeMethod<void>('speak', {
        'text': cleaned,
        'locale': accent.localeCode,
      });
    } on MissingPluginException {
      // Ignore when running on non-Android host during tests.
    }
  }

  Future<void> stop() async {
    try {
      await _channel.invokeMethod<void>('stop');
    } on MissingPluginException {
      // Ignore when running on non-Android host during tests.
    }
  }
}
