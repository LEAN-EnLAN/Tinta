import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_quill/flutter_quill.dart';

import 'screens/notes_screen.dart';
import 'services/note_storage_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Inicialización de la persistencia local (Hive). Manejo simple de error:
  // si falla, la app arranca igual y el estado de error se refleja en pantalla.
  final storage = NoteStorageService();
  Object? initError;
  try {
    await storage.init();
  } catch (e) {
    initError = e;
  }

  runApp(TintaApp(storage: storage, initError: initError));
}

/// Raíz de la app. StatefulWidget mínimo para alojar el ThemeMode (light/dark)
/// controlado por setState desde un control visible en la UI.
class TintaApp extends StatefulWidget {
  const TintaApp({super.key, required this.storage, this.initError});

  final NoteStorageService storage;
  final Object? initError;

  @override
  State<TintaApp> createState() => _TintaAppState();
}

class _TintaAppState extends State<TintaApp> {
  ThemeMode _themeMode = ThemeMode.system;

  void _toggleTheme() {
    setState(() {
      _themeMode =
          _themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
    });
  }

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF3A6EA5);

    return MaterialApp(
      title: 'Tinta',
      debugShowCheckedModeBanner: false,
      themeMode: _themeMode,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: seed,
        brightness: Brightness.light,
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: seed,
        brightness: Brightness.dark,
      ),
      // Delegates requeridos por flutter_quill además de los de Material.
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        FlutterQuillLocalizations.delegate,
      ],
      supportedLocales: const [Locale('es'), Locale('en')],
      home: NotesScreen(
        storage: widget.storage,
        initError: widget.initError,
        themeMode: _themeMode,
        onToggleTheme: _toggleTheme,
      ),
    );
  }
}
