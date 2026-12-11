import 'package:material_ui/material_ui.dart';

import 'screens/home_screen.dart';
import 'services/database_service.dart';
import 'services/online_dictionary_service.dart';
import 'services/tts_service.dart';
import 'state/dictionary_controller.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = DictionaryController(
    databaseService: DatabaseService(),
    onlineService: OnlineDictionaryService(),
    ttsService: TtsService(),
  );
  controller.init();
  runApp(ThaiEnDictApp(controller: controller));
}

class ThaiEnDictApp extends StatelessWidget {
  const ThaiEnDictApp({super.key, required this.controller});

  final DictionaryController controller;

  @override
  Widget build(BuildContext context) {
    const seedColor = Color(0xFF1B6B93);

    return MaterialApp(
      title: 'Dictionary',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.system,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: seedColor,
          brightness: Brightness.light,
        ),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: seedColor,
          brightness: Brightness.dark,
        ),
      ),
      home: HomeScreen(controller: controller),
    );
  }
}
