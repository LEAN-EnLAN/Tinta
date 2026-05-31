import 'package:flutter/material.dart';
import 'package:flutter_highlight/flutter_highlight.dart';
import 'package:flutter_highlight/themes/github.dart';
import 'package:flutter_highlight/themes/monokai-sublime.dart';

import '../models/code_snippet.dart';

/// Tarjeta editora de un bloque de código (Fase 3).
///
/// Contiene: selector de lenguaje, TextField multilínea para el código,
/// acción de borrar y preview con syntax highlighting cuando hay contenido.
///
/// Es StatefulWidget porque posee el TextEditingController del código y debe
/// liberarlo en dispose(). Notifica cambios hacia el editor padre mediante
/// callbacks; el padre dispara el autosave con debounce.
class CodeSnippetEditorCard extends StatefulWidget {
  const CodeSnippetEditorCard({
    super.key,
    required this.snippet,
    required this.index,
    required this.onLanguageChanged,
    required this.onCodeChanged,
    required this.onDelete,
  });

  final CodeSnippet snippet;
  final int index;
  final ValueChanged<String> onLanguageChanged;
  final ValueChanged<String> onCodeChanged;
  final VoidCallback onDelete;

  @override
  State<CodeSnippetEditorCard> createState() => _CodeSnippetEditorCardState();
}

class _CodeSnippetEditorCardState extends State<CodeSnippetEditorCard> {
  late final TextEditingController _codeController;

  @override
  void initState() {
    super.initState();
    _codeController = TextEditingController(text: widget.snippet.code);
    _codeController.addListener(_onCodeChanged);
  }

  void _onCodeChanged() {
    widget.onCodeChanged(_codeController.text);
    // Reconstruir para refrescar la preview resaltada.
    setState(() {});
  }

  @override
  void dispose() {
    _codeController.removeListener(_onCodeChanged);
    _codeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final hasCode = _codeController.text.trim().isNotEmpty;

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.code, size: 18, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Text(
                  'Bloque ${widget.index + 1}',
                  style: theme.textTheme.labelLarge,
                ),
                const Spacer(),
                // Selector de lenguaje limitado y entendible.
                DropdownButton<String>(
                  value: widget.snippet.language,
                  underline: const SizedBox.shrink(),
                  items: [
                    for (final lang in CodeSnippet.supportedLanguages)
                      DropdownMenuItem<String>(
                        value: lang,
                        child: Text(CodeSnippet.labelFor(lang)),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) widget.onLanguageChanged(value);
                  },
                ),
                IconButton(
                  tooltip: 'Borrar bloque',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: widget.onDelete,
                ),
              ],
            ),
            const SizedBox(height: 8),
            // Campo de edición del código (texto plano, multilínea).
            TextField(
              controller: _codeController,
              maxLines: null,
              minLines: 3,
              keyboardType: TextInputType.multiline,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 14),
              decoration: InputDecoration(
                hintText: 'Escribí o pegá tu código aquí…',
                border: const OutlineInputBorder(),
                filled: true,
                fillColor: theme.colorScheme.surfaceContainerHighest
                    .withValues(alpha: 0.3),
              ),
            ),
            if (hasCode) ...[
              const SizedBox(height: 8),
              Text(
                'Vista previa',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.outline,
                ),
              ),
              const SizedBox(height: 4),
              // Preview con syntax highlighting según el lenguaje elegido.
              Container(
                width: double.infinity,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: theme.dividerColor),
                ),
                clipBehavior: Clip.antiAlias,
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: HighlightView(
                    _codeController.text,
                    language: widget.snippet.language,
                    theme: isDark ? monokaiSublimeTheme : githubTheme,
                    padding: const EdgeInsets.all(12),
                    textStyle: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
