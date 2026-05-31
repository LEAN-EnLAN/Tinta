import 'package:hive_flutter/hive_flutter.dart';

import '../models/note.dart';

/// Servicio de persistencia local de Tinta (Fase 2; vigente en Fase 3.3).
///
/// Decisión de persistencia: `hive_flutter` guardando **Map JSON** por nota.
/// Se evitan adapters generados y `build_runner` por completo: cada nota se
/// almacena con `box.put(note.id, note.toMap())` y se lee con `Note.fromMap`.
///
/// Formato exacto en disco (box `notes`):
///   key   = Note.id (String)
///   value = Map<String, dynamic> { id, title, quillDeltaJson,
///                                  plainTextContent, codeSnippets,
///                                  createdAt, updatedAt }
///   donde codeSnippets = List<Map> { id, language, code }
///
/// No hay backend, red ni autenticación: todo es local en el dispositivo/navegador.
class NoteStorageService {
  NoteStorageService();

  static const String _boxName = 'notes';

  Box<dynamic>? _box;

  /// Inicializa Hive y abre el box. Debe llamarse una vez al arrancar.
  Future<void> init() async {
    await Hive.initFlutter();
    _box = await Hive.openBox<dynamic>(_boxName);
  }

  bool get isReady => _box != null;

  /// Carga todas las notas ordenadas por fecha de actualización (más reciente
  /// primero). Lanza si el box no fue inicializado.
  List<Note> loadNotes() {
    final box = _requireBox();
    final notes = <Note>[];
    for (final value in box.values) {
      if (value is Map) {
        notes.add(Note.fromMap(Map<String, dynamic>.from(value)));
      }
    }
    notes.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return notes;
  }

  /// Inserta o actualiza una nota (upsert) usando su id como clave.
  Future<void> upsertNote(Note note) async {
    final box = _requireBox();
    await box.put(note.id, note.toMap());
  }

  /// Borra una nota por id.
  Future<void> deleteNote(String id) async {
    final box = _requireBox();
    await box.delete(id);
  }

  /// Cierra el box (útil en pruebas o cierre de app).
  Future<void> close() async {
    await _box?.close();
    _box = null;
  }

  Box<dynamic> _requireBox() {
    final box = _box;
    if (box == null) {
      throw StateError(
        'NoteStorageService no inicializado: llamá a init() antes de usarlo.',
      );
    }
    return box;
  }
}
