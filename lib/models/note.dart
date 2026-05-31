import 'code_snippet.dart';

/// Modelo de dominio principal de Tinta.
///
/// Contenido rich text serializado como Quill Delta (JSON en `quillDeltaJson`)
/// y, desde Fase 3, una lista de bloques de código (`codeSnippets`).
/// `plainTextContent` se conserva como caché de texto plano para la vista
/// previa del sidebar.
class Note {
  Note({
    required this.id,
    required this.title,
    required this.quillDeltaJson,
    required this.plainTextContent,
    required this.createdAt,
    required this.updatedAt,
    List<CodeSnippet>? codeSnippets,
  }) : codeSnippets = codeSnippets ?? <CodeSnippet>[];

  /// Delta vacío válido de Quill (un documento con sólo el salto de línea final).
  static const String emptyDelta = r'[{"insert":"\n"}]';

  /// Identificador único de la nota.
  final String id;

  /// Título mostrado en el sidebar y en el editor.
  String title;

  /// Contenido rich text serializado como Quill Delta (JSON string).
  String quillDeltaJson;

  /// Caché de texto plano derivada del Delta (para preview).
  String plainTextContent;

  /// Bloques de código asociados a la nota (Fase 3).
  List<CodeSnippet> codeSnippets;

  /// Momento de creación (inmutable).
  final DateTime createdAt;

  /// Última modificación; se actualiza en cada edición.
  DateTime updatedAt;

  /// Devuelve un título "seguro" para mostrar cuando está vacío.
  String get displayTitle => title.trim().isEmpty ? 'Sin título' : title.trim();

  /// Texto reducido para la vista previa del sidebar.
  String get preview {
    final firstLine = plainTextContent.trim().split('\n').first.trim();
    if (firstLine.isEmpty) return 'Nota vacía';
    return firstLine.length > 60 ? '${firstLine.substring(0, 60)}…' : firstLine;
  }

  /// Crea una copia con campos opcionalmente modificados.
  Note copyWith({
    String? title,
    String? quillDeltaJson,
    String? plainTextContent,
    List<CodeSnippet>? codeSnippets,
    DateTime? updatedAt,
  }) {
    return Note(
      id: id,
      title: title ?? this.title,
      quillDeltaJson: quillDeltaJson ?? this.quillDeltaJson,
      plainTextContent: plainTextContent ?? this.plainTextContent,
      codeSnippets: codeSnippets ?? this.codeSnippets,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// Serializa a un Map JSON simple (sin adapters de Hive ni codegen).
  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'id': id,
      'title': title,
      'quillDeltaJson': quillDeltaJson,
      'plainTextContent': plainTextContent,
      'codeSnippets': codeSnippets.map((s) => s.toMap()).toList(),
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
    };
  }

  /// Reconstruye una Note desde un Map JSON. Tolerante a campos faltantes:
  /// las notas antiguas sin `codeSnippets` se leen como lista vacía.
  factory Note.fromMap(Map<String, dynamic> map) {
    DateTime parseDate(Object? value) {
      if (value is String) {
        return DateTime.tryParse(value) ?? DateTime.now();
      }
      return DateTime.now();
    }

    final rawSnippets = map['codeSnippets'];
    final snippets = <CodeSnippet>[];
    if (rawSnippets is List) {
      for (final item in rawSnippets) {
        if (item is Map) {
          snippets.add(CodeSnippet.fromMap(Map<String, dynamic>.from(item)));
        }
      }
    }

    return Note(
      id: (map['id'] as String?) ??
          'note_${DateTime.now().microsecondsSinceEpoch}',
      title: (map['title'] as String?) ?? '',
      quillDeltaJson: (map['quillDeltaJson'] as String?) ?? emptyDelta,
      plainTextContent: (map['plainTextContent'] as String?) ?? '',
      codeSnippets: snippets,
      createdAt: parseDate(map['createdAt']),
      updatedAt: parseDate(map['updatedAt']),
    );
  }
}
