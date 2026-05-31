import 'package:flutter/material.dart';

import '../models/note.dart';

/// Lista lateral de notas. Usa ListView.builder para renderizar la colección,
/// expone botón de crear y acción de borrar por elemento.
class NotesSidebar extends StatelessWidget {
  const NotesSidebar({
    super.key,
    required this.notes,
    required this.selectedId,
    required this.onCreate,
    required this.onSelect,
    required this.onDelete,
  });

  final List<Note> notes;
  final String? selectedId;
  final VoidCallback onCreate;
  final ValueChanged<String> onSelect;
  final ValueChanged<Note> onDelete;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: FilledButton.icon(
            onPressed: onCreate,
            icon: const Icon(Icons.add),
            label: const Text('Nueva nota'),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: notes.isEmpty
              ? const _EmptyList()
              : ListView.builder(
                  itemCount: notes.length,
                  itemBuilder: (context, index) {
                    final note = notes[index];
                    final selected = note.id == selectedId;
                    return ListTile(
                      selected: selected,
                      title: Text(
                        note.displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        note.preview,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => onSelect(note.id),
                      trailing: IconButton(
                        tooltip: 'Borrar',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => onDelete(note),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _EmptyList extends StatelessWidget {
  const _EmptyList();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          'No hay notas todavía.\nCreá la primera con "Nueva nota".',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ),
    );
  }
}
