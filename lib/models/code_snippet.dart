/// Bloque de código dentro de una nota (Fase 3).
///
/// Clase tipada y serializable (Map JSON, sin adapters de Hive ni codegen).
/// El resaltado se aplica en la UI según [language].
class CodeSnippet {
  CodeSnippet({
    required this.id,
    required this.language,
    required this.code,
  });

  /// Lenguajes soportados por el selector (limitado y entendible).
  /// El valor persistido para texto plano es `plaintext` (compatible con
  /// HighlightView). En la UI se muestra el label humano "texto plano".
  static const List<String> supportedLanguages = <String>[
    'dart',
    'javascript',
    'python',
    'html',
    'css',
    'json',
    'plaintext',
  ];

  static const String defaultLanguage = 'dart';

  /// Label humano para mostrar en el selector.
  static String labelFor(String language) =>
      language == 'plaintext' ? 'texto plano' : language;

  /// Identificador único del snippet dentro de la nota.
  final String id;

  /// Lenguaje seleccionado (uno de [supportedLanguages]).
  String language;

  /// Código fuente en texto plano.
  String code;

  CodeSnippet copyWith({String? language, String? code}) {
    return CodeSnippet(
      id: id,
      language: language ?? this.language,
      code: code ?? this.code,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'id': id,
      'language': language,
      'code': code,
    };
  }

  /// Reconstruye desde Map JSON. Migra datos previos `plain` → `plaintext`
  /// (migración REAL: no usa el fallback para ese caso) y conserva
  /// `defaultLanguage` sólo para valores desconocidos distintos de la migración.
  factory CodeSnippet.fromMap(Map<String, dynamic> map) {
    final rawLang = (map['language'] as String?) ?? defaultLanguage;
    // 1) Normalización/migración explícita de datos antiguos.
    final normalized = rawLang == 'plain' ? 'plaintext' : rawLang;
    // 2) Validar el valor ya normalizado; default sólo si es desconocido.
    final lang =
        supportedLanguages.contains(normalized) ? normalized : defaultLanguage;
    return CodeSnippet(
      id: (map['id'] as String?) ??
          'snip_${DateTime.now().microsecondsSinceEpoch}',
      language: lang,
      code: (map['code'] as String?) ?? '',
    );
  }
}
