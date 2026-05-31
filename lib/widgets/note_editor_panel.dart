import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';

import '../models/code_snippet.dart';
import '../models/note.dart';
import 'code_snippet_editor_card.dart';

/// Estado visible del autosave, mostrado de forma discreta en el editor.
///
/// `memoryOnly` = el cambio está en memoria pero NO se persistió (sin storage).
/// Nunca mostramos "Guardado" sin persistencia confirmada (autosave honesto).
enum SaveStatus { idle, saving, saved, error, memoryOnly }

/// Panel de edición de la nota seleccionada (Fase 3.3).
///
/// ARQUITECTURA DE AUTOSAVE (sin pérdida por navegación):
/// - El panel NO posee timer de debounce ni persiste por sí mismo.
/// - En cada edición (título, Delta Quill o snippets) emite INMEDIATAMENTE el
///   snapshot completo vía [onChanged], incluyendo `noteId`. `NotesScreen`
///   actualiza la nota en memoria al instante y aplica el debounce de Hive.
/// - Como el modelo en memoria siempre está al día, destruir el panel al
///   navegar NO pierde datos.
/// - El indicador de guardado se controla desde afuera ([saveStatus]).
/// - Libera controllers/listeners en dispose().
class NoteEditorPanel extends StatefulWidget {
  const NoteEditorPanel({
    super.key,
    required this.note,
    required this.onChanged,
    required this.saveStatus,
  });

  final Note note;

  /// Estado de guardado de ESTA nota, calculado por NotesScreen.
  final SaveStatus saveStatus;

  /// Notifica un cambio del editor. Incluye `noteId` explícito para que la
  /// pantalla actualice/persista la nota correcta, nunca por selección actual.
  final void Function({
    required String noteId,
    required String title,
    required String quillDeltaJson,
    required String plainText,
    required List<CodeSnippet> codeSnippets,
  }) onChanged;

  @override
  State<NoteEditorPanel> createState() => _NoteEditorPanelState();
}

class _NoteEditorPanelState extends State<NoteEditorPanel> {
  late final TextEditingController _titleController;
  late final QuillController _quillController;
  final FocusNode _editorFocusNode = FocusNode();
  final ScrollController _editorScrollController = ScrollController();

  /// Copia de trabajo de los snippets (mutable local). Se emite en cada cambio.
  late List<CodeSnippet> _snippets;
  int _snippetSeq = 0;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: widget.note.title);
    _quillController = _buildControllerFromNote(widget.note);
    _snippets = widget.note.codeSnippets
        .map((s) => s.copyWith())
        .toList(growable: true);

    // Cualquier cambio se emite inmediatamente hacia NotesScreen.
    _titleController.addListener(_emitChange);
    _quillController.addListener(_emitChange);
  }

  /// Construye un QuillController a partir del Delta guardado en la nota.
  QuillController _buildControllerFromNote(Note note) {
    Document doc;
    try {
      final decoded = jsonDecode(note.quillDeltaJson);
      if (decoded is List && decoded.isNotEmpty) {
        doc = Document.fromJson(decoded);
      } else {
        doc = Document();
      }
    } catch (_) {
      doc = Document();
    }
    return QuillController(
      document: doc,
      selection: const TextSelection.collapsed(offset: 0),
    );
  }

  /// Emite el snapshot actual completo a NotesScreen (captura inmediata).
  void _emitChange() {
    String deltaJson;
    String plainText;
    try {
      deltaJson = jsonEncode(_quillController.document.toDelta().toJson());
      plainText = _quillController.document.toPlainText();
    } catch (_) {
      // Si la serialización falla, no emitimos un snapshot corrupto.
      return;
    }
    widget.onChanged(
      noteId: widget.note.id,
      title: _titleController.text,
      quillDeltaJson: deltaJson,
      plainText: plainText,
      codeSnippets: _snippets,
    );
  }

  // ----------------------------------------------------- Snippets CRUD local
  void _addSnippet() {
    setState(() {
      _snippets.add(
        CodeSnippet(
          id: 'snip_${_snippetSeq++}_${DateTime.now().microsecondsSinceEpoch}',
          language: CodeSnippet.defaultLanguage,
          code: '',
        ),
      );
    });
    _emitChange();
  }

  void _deleteSnippet(int index) {
    setState(() => _snippets.removeAt(index));
    _emitChange();
  }

  void _changeSnippetLanguage(int index, String language) {
    setState(() => _snippets[index].language = language);
    _emitChange();
  }

  void _changeSnippetCode(int index, String code) {
    _snippets[index].code = code;
    _emitChange();
  }

  @override
  void dispose() {
    // No hay timer en el panel: el snapshot ya vive en memoria de NotesScreen.
    _titleController.removeListener(_emitChange);
    _quillController.removeListener(_emitChange);
    _titleController.dispose();
    _quillController.dispose();
    _editorFocusNode.dispose();
    _editorScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _titleController,
                  style: theme.textTheme.headlineSmall,
                  decoration: const InputDecoration(
                    hintText: 'Título',
                    border: InputBorder.none,
                  ),
                  textInputAction: TextInputAction.next,
                ),
              ),
              _SaveIndicator(status: widget.saveStatus),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Actualizada: ${_formatDate(widget.note.updatedAt)}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.outline,
            ),
          ),
          const SizedBox(height: 8),
          // Toolbar rich text: SÓLO los controles dentro del spec.
          QuillSimpleToolbar(
            controller: _quillController,
            config: const QuillSimpleToolbarConfig(
              // Requeridos / instrumentales.
              showBoldButton: true,
              showItalicButton: true,
              showHeaderStyle: true,
              showListBullets: true,
              showListNumbers: true,
              showUndo: true,
              showRedo: true,
              showClearFormat: true,
              // Apagados explícitamente (fuera de alcance).
              showUnderLineButton: false,
              showStrikeThrough: false,
              showInlineCode: false,
              showColorButton: false,
              showBackgroundColorButton: false,
              showFontFamily: false,
              showFontSize: false,
              showSubscript: false,
              showSuperscript: false,
              showAlignmentButtons: false,
              showListCheck: false,
              showCodeBlock: false,
              showQuote: false,
              showIndent: false,
              showLink: false,
              showSearchButton: false,
            ),
          ),
          const Divider(height: 16),
          Expanded(
            child: ListView(
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 200),
                  child: QuillEditor.basic(
                    controller: _quillController,
                    focusNode: _editorFocusNode,
                    scrollController: _editorScrollController,
                    config: const QuillEditorConfig(
                      placeholder: 'Escribí tu nota…',
                      padding: EdgeInsets.symmetric(vertical: 8),
                      expands: false,
                      scrollable: false,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Text(
                      'Bloques de código',
                      style: theme.textTheme.titleMedium,
                    ),
                    const Spacer(),
                    FilledButton.tonalIcon(
                      onPressed: _addSnippet,
                      icon: const Icon(Icons.add),
                      label: const Text('Agregar bloque'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_snippets.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      'Sin bloques de código. Agregá uno para incluir snippets '
                      'con resaltado de sintaxis.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.outline,
                      ),
                    ),
                  )
                else
                  ListView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: _snippets.length,
                    itemBuilder: (context, index) {
                      final snippet = _snippets[index];
                      return CodeSnippetEditorCard(
                        key: ValueKey(snippet.id),
                        snippet: snippet,
                        index: index,
                        onLanguageChanged: (lang) =>
                            _changeSnippetLanguage(index, lang),
                        onCodeChanged: (code) =>
                            _changeSnippetCode(index, code),
                        onDelete: () => _deleteSnippet(index),
                      );
                    },
                  ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _formatDate(DateTime d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
  }
}

/// Indicador discreto del estado de guardado (honesto).
class _SaveIndicator extends StatelessWidget {
  const _SaveIndicator({required this.status});

  final SaveStatus status;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    late final IconData icon;
    late final String label;
    late final Color color;

    switch (status) {
      case SaveStatus.idle:
        icon = Icons.cloud_outlined;
        label = 'Sin cambios';
        color = theme.colorScheme.outline;
      case SaveStatus.saving:
        icon = Icons.sync;
        label = 'Guardando…';
        color = theme.colorScheme.primary;
      case SaveStatus.saved:
        icon = Icons.cloud_done;
        label = 'Guardado';
        color = theme.colorScheme.primary;
      case SaveStatus.memoryOnly:
        icon = Icons.memory;
        label = 'Sólo en memoria';
        color = theme.colorScheme.tertiary;
      case SaveStatus.error:
        icon = Icons.error_outline;
        label = 'Error al guardar';
        color = theme.colorScheme.error;
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 4),
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(color: color),
        ),
      ],
    );
  }
}
