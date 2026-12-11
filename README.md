# Dictionary (Offline Thai ↔ English Android App)

A simple, fast, offline-first **Thai ↔ English** dictionary app for Android built with **Flutter** and **Material 3**.

> **Disclaimer**: This application was built strictly for **personal use** and as a **learning project for writing Android apps** with Flutter. It is not intended for commercial distribution. Dictionary data is compiled from open community and academic datasets (see Attribution below); all rights to those datasets remain with their respective authors and licenses.

## Features

- **Single Smart Search Bar**: Accepts single words and multi-word phrases (just like a physical dictionary), automatically detecting **Thai** (`\u0E00–\u0E7F`) vs. **English** input with live prefix autocomplete.
- **English → Thai Meaning Page**:
  - Displays both **UK** and **US** IPA phonetic transcriptions with dedicated offline Android Text-to-Speech speaker buttons (`en-GB` and `en-US`).
  - Grouped by **Part of Speech**: **English meanings first**, followed by **Thai translations** and **example sentences**.
- **Thai → English Meaning Page**:
  - Grouped by **Part of Speech**: **English meanings** and **English example sentences**.
- **Offline-First with In-App Online Fallback**:
  - Ships with a prebuilt, compressed SQLite database (`assets/dict.db.gz`, ~9.5 MB compressed, 93,000+ EN/TH entries) unpacked in a background isolate on first launch.
  - When a word or phrase is not found offline, tap **Search online** to fetch structured definitions in-app (without modifying the offline corpus).
- **Material 3 UI**: Clean, minimal design with system-aware Light & Dark mode.

## Tech Stack

- **Flutter** (Material 3, Dart)
- **SQLite** (`sqflite`) for fast indexed offline prefix autocomplete and exact lookup
- **Native Android Text-to-Speech** (`android.speech.tts.TextToSpeech` via `MethodChannel` in `MainActivity.kt`)
- **HTTP** (`http`) for in-app online fallback lookups (Free Dictionary API, Wiktionary REST API, MyMemory API)
- **Python 3** data pipeline (`tools/build_dict_db.py`) to build the bundled SQLite database

## Project Structure

```text
lib/
├── main.dart                          # App entry point & Material 3 theme
├── models/dictionary_entry.dart       # DictionaryEntry, PosGroup, SearchSuggestion
├── screens/
│   ├── home_screen.dart               # Search bar, autocomplete, online fallback card
│   └── meaning_screen.dart            # Grouped POS meaning view + UK/US TTS chips
├── services/
│   ├── database_service.dart          # Asset DB unpacking & SQLite queries
│   ├── online_dictionary_service.dart # In-app online API fallback
│   └── tts_service.dart               # MethodChannel wrapper for Android TTS
├── state/dictionary_controller.dart   # ChangeNotifier app state
└── utils/language_detector.dart       # Thai/English script auto-detection
tools/
└── build_dict_db.py                   # Offline SQLite corpus builder
```

## Rebuilding the Offline Database

The bundled `assets/dict.db.gz` can be rebuilt anytime from the open source datasets:

```bash
python tools/build_dict_db.py
```

Downloaded source archives are cached under `tools/data_cache/` (gitignored).

## Running & Testing

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --debug
```

## Data Attribution

- **LEXiTRON** (NECTEC) via [veer66/Yaitron](https://github.com/veer66/Yaitron) — EN↔TH bilingual lexicon
- **Wiktionary** via [Kaikki.org](https://kaikki.org/) — Thai entries & glosses (CC BY-SA)
- **Wordset English Dictionary** ([wordset/wordset-dictionary](https://github.com/wordset/wordset-dictionary)) — English definitions & example sentences (CC BY-SA 4.0)
- **open-dict-data / ipa-dict** ([open-dict-data/ipa-dict](https://github.com/open-dict-data/ipa-dict)) — US & UK IPA phonetic transcriptions
