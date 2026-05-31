import 'dart:async';

import 'package:flutter/material.dart';

import '../models/code_snippet.dart';
import '../models/note.dart';
import '../services/note_storage_service.dart';
import '../widgets/empty_note_state.dart';
import '../widgets/note_editor_panel.dart';
import '../widgets/notes_sidebar.dart';

/// Pantalla única de Tinta. StatefulWidget dueño del estado:
/// lista de notas (respaldada por Hive) y nota seleccionada.
///
/// Fase 3.3 — autosave robusto + **operaciones de storage serializadas por
/// `noteId`**. Invariantes:
/// - El snapshot del editor se vuelca a `_notes` INMEDIATAMENTE (setState), no
///   tras el debounce. Navegar/borrar nunca pierde lo escrito.
/// - El debounce sólo difiere el write a Hive, y es POR `noteId`.
/// - Toda escritura/borrado de un mismo `noteId` se encola en `_writeChains`,
///   de modo que un `deleteNote` espera a cualquier `upsertNote` en vuelo y
///   nunca corren en paralelo ni fuera de orden.
/// - Cada edición incrementa `_revisions[noteId]`; un save sólo marca `saved`
///   si su revisión sigue vigente y el id no está deleting/invalidated.
/// - Borrar marca el id como `deleting` (bloquea el editor) e `invalidated`
///   (bloquea flushes nuevos) antes de encolar el delete; ningún upsert tardío
///   resucita la nota.
class NotesScreen extends StatefulWidget {
  const NotesScreen({
    super.key,
    required this.storage,
    required this.themeMode,
    required this.onToggleTheme,
    this.initError,
  });

  final NoteStorageService storage;
  final ThemeMode themeMode;
  final VoidCallback onToggleTheme;
  final Object? initError;

  @override
  State<NotesScreen> createState() => _NotesScreenState();
}

class _NotesScreenState extends State<NotesScreen> {
  /// Lista en memoria respaldada por almacenamiento local (Hive).
  final List<Note> _notes = <Note>[];

  /// Id de la nota seleccionada; null = ninguna seleccionada.
  String? _selectedId;

  /// Contador para reforzar unicidad de ids generados.
  int _idSeq = 0;

  /// Mensaje de error de almacenamiento visible (manejo simple de errores).
  String? _storageError;

  // ---- Infraestructura de autosave por noteId ----
  /// Timers de persistencia diferida, uno por noteId.
  final Map<String, Timer> _saveTimers = <String, Timer>{};

  /// Revisión incremental por noteId: cada edición la incrementa.
  final Map<String, int> _revisions = <String, int>{};

  /// Estado de guardado visible por noteId.
  final Map<String, SaveStatus> _saveStatus = <String, SaveStatus>{};

  /// Ids invalidados (borrados): bloquea cualquier flush tardío residual.
  final Set<String> _invalidated = <String>{};

  /// Ids con un delete en proceso: bloquea el editor de esa nota.
  final Set<String> _deleting = <String>{};

  /// Cola de operaciones de storage por noteId: SERIALIZA upserts y delete del
  /// mismo id (un delete espera al upsert en vuelo; nunca corren en paralelo).
  final Map<String, Future<void>> _writeChains = <String, Future<void>>{};

  static const double _wideBreakpoint = 720;
  static const Duration _debounceDelay = Duration(milliseconds: 800);

  @override
  void initState() {
    super.initState();
    if (widget.initError != null) {
      _storageError =
          'No se pudo iniciar el almacenamiento local. Los cambios vivirán '
          'sólo en memoria durante esta sesión.';
    }
    _loadNotes();
  }

  @override
  void dispose() {
    for (final timer in _saveTimers.values) {
      timer.cancel();
    }
    _saveTimers.clear();
    super.dispose();
  }

  void _loadNotes() {
    if (!widget.storage.isReady) return;
    try {
      final loaded = widget.storage.loadNotes();
      setState(() {
        _notes
          ..clear()
          ..addAll(loaded);
        _selectedId = _notes.isNotEmpty ? _notes.first.id : null;
      });
    } catch (_) {
      setState(() => _storageError = 'No se pudieron cargar las notas.');
    }
  }

  Note? _noteById(String id) {
    for (final note in _notes) {
      if (note.id == id) return note;
    }
    return null;
  }

  Note? get _selectedNote =>
      _selectedId == null ? null : _noteById(_selectedId!);

  /// Encola [op] detrás de cualquier operación de storage previa del mismo
  /// `noteId` y la devuelve. La cadena se RECUPERA de errores previos: si una
  /// operación anterior falló, igual se ejecuta la siguiente (un delete puede
  /// correr aunque un save previo haya fallado). El future devuelto (`next`)
  /// propaga el resultado real de [op] (éxito o error) al llamador.
  ///
  /// La limpieza de `_writeChains[noteId]` se hace con un handler que cubre
  /// éxito Y error SIN crear un future auxiliar con error sin manejar: no usamos
  /// `whenComplete()` (que devolvería un future que reenvía el error y quedaría
  /// ignorado). El error original sigue viviendo en `next`, que el caller
  /// captura con su propio `try/await`.
  Future<void> _enqueue(String noteId, Future<void> Function() op) {
    final previous = _writeChains[noteId] ?? Future<void>.value();
    final next = previous.then<void>(
      (_) => op(),
      onError: (Object _, StackTrace __) => op(),
    );
    _writeChains[noteId] = next;

    void cleanup() {
      // Limpiar la entrada sólo si nadie encoló algo más nuevo.
      if (identical(_writeChains[noteId], next)) {
        _writeChains.remove(noteId);
      }
    }

    // Handler propio sobre `next`: maneja ambas ramas y NO relanza el error,
    // por lo que este future auxiliar siempre completa con éxito (no queda un
    // error asíncrono sin manejar). El caller de `_enqueue` recibe el error
    // original a través del `next` retornado.
    next.then<void>(
      (_) => cleanup(),
      onError: (Object _, StackTrace __) => cleanup(),
    );

    return next;
  }

  // ----------------------------------------------------------------- CREATE
  Future<void> _createNote() async {
    final now = DateTime.now();
    final note = Note(
      id: 'note_${_idSeq++}_${now.microsecondsSinceEpoch}',
      title: 'Nueva nota',
      quillDeltaJson: Note.emptyDelta,
      plainTextContent: '',
      codeSnippets: <CodeSnippet>[],
      createdAt: now,
      updatedAt: now,
    );

    setState(() {
      _notes.insert(0, note);
      _selectedId = note.id;
    });

    final outcome = await _persistNow(note.id);
    switch (outcome) {
      case SaveOutcome.persisted:
        _showSnackBar('Nota creada');
      case SaveOutcome.memoryOnly:
        _showSnackBar('Nota creada (sólo en memoria, sin almacenamiento)');
      case SaveOutcome.failed:
        _showSnackBar('Nota creada pero no se pudo guardar en disco');
    }
  }

  // ----------------------------------------------------------------- UPDATE
  /// Recibe el snapshot del editor. Vuelca a memoria de inmediato, incrementa la
  /// revisión y agenda el debounce de persistencia, todo localizado por noteId.
  void _onEditorChanged({
    required String noteId,
    required String title,
    required String quillDeltaJson,
    required String plainText,
    required List<CodeSnippet> codeSnippets,
  }) {
    // No aceptar cambios de notas borradas o en proceso de borrado.
    if (_invalidated.contains(noteId) || _deleting.contains(noteId)) return;
    final note = _noteById(noteId);
    if (note == null) return;

    setState(() {
      note.title = title;
      note.quillDeltaJson = quillDeltaJson;
      note.plainTextContent = plainText;
      note.codeSnippets =
          codeSnippets.map((s) => s.copyWith()).toList(growable: true);
      note.updatedAt = DateTime.now();

      _revisions[noteId] = (_revisions[noteId] ?? 0) + 1;
      _saveStatus[noteId] = SaveStatus.saving;
    });

    _saveTimers[noteId]?.cancel();
    _saveTimers[noteId] = Timer(_debounceDelay, () {
      _flush(noteId);
    });
  }

  /// Persiste la nota agendada: captura un snapshot INMUTABLE, lo encola detrás
  /// de operaciones previas del mismo id y respeta la revisión (anti-carrera).
  Future<void> _flush(String noteId) async {
    _saveTimers.remove(noteId);
    if (_invalidated.contains(noteId) || _deleting.contains(noteId)) return;
    final note = _noteById(noteId);
    if (note == null) return;

    final revisionAtSend = _revisions[noteId] ?? 0;

    if (!widget.storage.isReady) {
      if (mounted && revisionAtSend == (_revisions[noteId] ?? 0)) {
        setState(() => _saveStatus[noteId] = SaveStatus.memoryOnly);
      }
      return;
    }

    // Snapshot inmutable: copia de la nota + copia profunda de sus snippets.
    final snapshot = note.copyWith(
      codeSnippets:
          note.codeSnippets.map((s) => s.copyWith()).toList(growable: false),
    );

    SaveOutcome outcome;
    try {
      await _enqueue(noteId, () => widget.storage.upsertNote(snapshot));
      outcome = SaveOutcome.persisted;
    } catch (_) {
      outcome = SaveOutcome.failed;
    }

    if (!mounted) return;
    // La nota pudo entrar en borrado mientras persistíamos.
    if (_invalidated.contains(noteId) || _deleting.contains(noteId)) return;

    final stillCurrent = revisionAtSend == (_revisions[noteId] ?? 0);
    setState(() {
      if (outcome == SaveOutcome.failed) {
        // Honestidad ante carrera: si ya hay una edición posterior pendiente,
        // mantener "saving" (no tapar la nueva edición con un error viejo); si
        // el fallo corresponde a la revisión vigente, mostrar "error".
        _saveStatus[noteId] =
            stillCurrent ? SaveStatus.error : SaveStatus.saving;
      } else if (stillCurrent) {
        _saveStatus[noteId] = SaveStatus.saved;
      } else {
        // Hubo una edición más nueva: sigue pendiente.
        _saveStatus[noteId] = SaveStatus.saving;
      }
    });
  }

  /// Persistencia usada en create: también pasa por la cola del id. Reporta
  /// resultado real (nunca marca "Guardado" sin storage confirmado).
  Future<SaveOutcome> _persistNow(String noteId) async {
    final note = _noteById(noteId);
    if (note == null) return SaveOutcome.failed;
    if (!widget.storage.isReady) {
      if (mounted) {
        setState(() => _saveStatus[noteId] = SaveStatus.memoryOnly);
      }
      return SaveOutcome.memoryOnly;
    }

    // Revisión del snapshot que vamos a enviar (anti-carrera, igual que _flush).
    final revisionAtSend = _revisions[noteId] ?? 0;
    final snapshot = note.copyWith(
      codeSnippets:
          note.codeSnippets.map((s) => s.copyWith()).toList(growable: false),
    );

    SaveOutcome outcome;
    try {
      await _enqueue(noteId, () => widget.storage.upsertNote(snapshot));
      outcome = SaveOutcome.persisted;
    } catch (_) {
      outcome = SaveOutcome.failed;
    }

    if (!mounted) return outcome;
    // La nota pudo entrar en borrado mientras persistíamos: no tocar su estado.
    if (_invalidated.contains(noteId) || _deleting.contains(noteId)) {
      return outcome;
    }

    final stillCurrent = revisionAtSend == (_revisions[noteId] ?? 0);
    setState(() {
      if (outcome == SaveOutcome.failed) {
        // Honestidad ante carrera: si ya hay una edición posterior pendiente,
        // mantener "saving" (no está guardada); si el fallo corresponde a la
        // revisión vigente, mostrar "error".
        _saveStatus[noteId] =
            stillCurrent ? SaveStatus.error : SaveStatus.saving;
      } else if (stillCurrent) {
        // Sólo "Guardado" si nadie editó después del snapshot enviado.
        _saveStatus[noteId] = SaveStatus.saved;
      } else {
        // Hubo una edición más nueva en debounce: aún no está guardada.
        _saveStatus[noteId] = SaveStatus.saving;
      }
    });
    return outcome;
  }

  // ----------------------------------------------------------------- DELETE
  Future<void> _confirmDelete(Note note) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Borrar nota'),
          content: Text(
            '¿Querés borrar "${note.displayTitle}"? '
            'Esta acción no se puede deshacer.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton.tonal(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Borrar'),
            ),
          ],
        );
      },
    );

    if (confirmed == true) {
      await _deleteNote(note);
    }
  }

  /// Delete serializado + anti-resurrección:
  /// 1) cancela el timer pendiente de esa nota;
  /// 2) marca el id como `deleting` (bloquea el editor) e `invalidated` (bloquea
  ///    flushes) ANTES de aceptar más cambios;
  /// 3) encola `deleteNote` DETRÁS de cualquier upsert en vuelo del mismo id;
  /// 4) sólo tras delete exitoso remueve la nota de la UI;
  /// 5) si falla, quita bloqueo/invalidación, conserva la nota y avisa.
  Future<void> _deleteNote(Note note) async {
    final id = note.id;

    // 1) Si NO hay storage, no cancelamos el timer de autosave: dejamos que el
    //    flujo de autosave complete honestamente (estado memoryOnly). No se
    //    finge un borrado persistente.
    if (!widget.storage.isReady) {
      _showSnackBar(
        'No hay almacenamiento: no se puede borrar de forma persistente.',
      );
      return;
    }

    // 2) Storage listo: recién ahora cancelamos el autosave pendiente y
    //    marcamos la nota como deleting/invalidated.
    _saveTimers.remove(id)?.cancel();

    setState(() {
      _deleting.add(id);
      _invalidated.add(id);
    });

    bool ok;
    try {
      // Encolado detrás de writes previos del mismo id (serialización).
      await _enqueue(id, () => widget.storage.deleteNote(id));
      ok = true;
    } catch (_) {
      ok = false;
    }

    if (!mounted) return;

    if (!ok) {
      // 3) Delete falló: rehabilitar la nota y RE-GUARDAR su snapshot actual,
      //    porque al borrar cancelamos su autosave pendiente. Así no se pierden
      //    los últimos cambios que vivían sólo en memoria.
      setState(() {
        _deleting.remove(id);
        _invalidated.remove(id);
      });
      _showSnackBar('No se pudo borrar: la nota se conserva.');
      // Pasa por la cola existente; deja SaveStatus.saved/error según resultado.
      await _flush(id);
      return;
    }

    // Borrado confirmado: limpiar estado y UI. `_invalidated` se mantiene para
    // bloquear cualquier flush residual de ese id.
    setState(() {
      _notes.removeWhere((n) => n.id == id);
      _revisions.remove(id);
      _saveStatus.remove(id);
      _deleting.remove(id);
      _writeChains.remove(id);
      if (_selectedId == id) {
        _selectedId = _notes.isNotEmpty ? _notes.first.id : null;
      }
    });
    _showSnackBar('Nota borrada');
  }

  // ------------------------------------------------------------------ UTILS
  void _selectNote(String id) {
    setState(() => _selectedId = id);
  }

  void _showSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
      );
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width >= _wideBreakpoint;
    final isDark = widget.themeMode == ThemeMode.dark;
    final selected = _selectedNote;
    final isDeleting = selected != null && _deleting.contains(selected.id);

    final sidebar = NotesSidebar(
      notes: _notes,
      selectedId: _selectedId,
      onCreate: _createNote,
      onSelect: _selectNote,
      onDelete: _confirmDelete,
    );

    final Widget editor;
    if (selected == null) {
      editor = const EmptyNoteState();
    } else if (isDeleting) {
      // Editor bloqueado mientras el delete está pendiente: no se ignora
      // silenciosamente texto escrito sobre una nota que está por borrarse.
      editor = const _DeletingNoteState();
    } else {
      editor = NoteEditorPanel(
        // Key por id: recrea controllers/documento al cambiar de nota,
        // evitando mezclar contenido entre notas.
        key: ValueKey(selected.id),
        note: selected,
        saveStatus: _saveStatus[selected.id] ?? SaveStatus.idle,
        onChanged: _onEditorChanged,
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Tinta'),
        centerTitle: false,
        actions: [
          IconButton(
            tooltip: isDark ? 'Tema claro' : 'Tema oscuro',
            icon: Icon(isDark ? Icons.light_mode : Icons.dark_mode),
            onPressed: widget.onToggleTheme,
          ),
        ],
      ),
      body: Column(
        children: [
          if (_storageError != null)
            MaterialBanner(
              content: Text(_storageError!),
              leading: const Icon(Icons.warning_amber),
              actions: [
                TextButton(
                  onPressed: () => setState(() => _storageError = null),
                  child: const Text('Ocultar'),
                ),
              ],
            ),
          Expanded(
            child: isWide
                ? _WideLayout(sidebar: sidebar, editor: editor)
                : _NarrowLayout(
                    showEditor: selected != null,
                    sidebar: sidebar,
                    editor: editor,
                    onBack: () => setState(() => _selectedId = null),
                  ),
          ),
        ],
      ),
    );
  }
}

/// Resultado de un intento de guardado.
enum SaveOutcome { persisted, memoryOnly, failed }

/// Estado mostrado mientras una nota está siendo borrada (editor bloqueado).
class _DeletingNoteState extends StatelessWidget {
  const _DeletingNoteState();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(strokeWidth: 3),
          ),
          const SizedBox(height: 16),
          Text(
            'Borrando nota…',
            style: theme.textTheme.titleMedium,
          ),
        ],
      ),
    );
  }
}

/// Layout amplio: sidebar fijo a la izquierda + editor a la derecha.
class _WideLayout extends StatelessWidget {
  const _WideLayout({required this.sidebar, required this.editor});

  final Widget sidebar;
  final Widget editor;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(width: 300, child: sidebar),
        const VerticalDivider(width: 1),
        Expanded(child: editor),
      ],
    );
  }
}

/// Layout estrecho: una sola columna; evita overflow mostrando lista o editor.
class _NarrowLayout extends StatelessWidget {
  const _NarrowLayout({
    required this.showEditor,
    required this.sidebar,
    required this.editor,
    required this.onBack,
  });

  final bool showEditor;
  final Widget sidebar;
  final Widget editor;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    if (!showEditor) return sidebar;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: onBack,
            icon: const Icon(Icons.arrow_back),
            label: const Text('Notas'),
          ),
        ),
        const Divider(height: 1),
        Expanded(child: editor),
      ],
    );
  }
}
