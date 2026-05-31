# Guía COMPLETA para tu prueba de Flutter — Tinta

> Esta guía está hecha para que entiendas y defiendas el proyecto **Tinta** en una
> prueba oral, aunque nunca hayas programado en serio. Todos los ejemplos de
> código salen **del código real de este proyecto** (te indico siempre el
> archivo). Cuando algo está "hecho en código" pero **no se probó corriendo la
> app**, te lo aclaro explícitamente: no te quiero hacer afirmar en el examen algo
> que no se verificó.

---

## 0. Aclaración de honestidad (leé esto antes que nada)

- Esta guía primero se armó por inspección estática, pero **ahora también fue
  validada ejecutablemente para Web** en un entorno Flutter real.
- Flutter 3.44.0 y Dart 3.12.0 están operativos en esta máquina.
- Se generó el scaffold de plataformas con `flutter create . --platforms=web,android`.
- Web quedó verificada con `flutter analyze`, `flutter test` y `flutter build web`.
- Android sigue pendiente de SDK/build real.
- Por eso, en toda la guía distingo:
  - **Implementado en código** = está escrito en los archivos.
  - **Verificado al correr** = se probó ejecutando. Web ya está en este estado;
    Android sigue pendiente.

Si en el examen te preguntan "¿compila?", la respuesta honesta es:
*"Está implementado y revisado por código; falta la prueba de compilación real en
un entorno con Flutter, que está pendiente."*

---

## 1. Qué es Tinta

**Tinta** es una app de **notas** para **Web y Android**, estilo Apple Notes o un
Notion simple. Sirve para escribir notas con formato y, además, guardar **bloques
de código** con resaltado de colores.

Funciones del MVP (lo que la app hace):

1. **Una sola pantalla**: a la izquierda la lista de notas (sidebar), a la derecha
   el editor.
2. **Texto enriquecido (rich text)**: negrita, itálica, títulos (headings) y
   listas, usando la librería `flutter_quill`.
3. **Bloques de código**: cada nota puede tener varios snippets, con **selector
   de lenguaje** y **resaltado de sintaxis**.
4. **CRUD**: Crear, leer (ver), actualizar (editar) y borrar notas.
5. **Autosave**: guarda solo, sin botón "Guardar", con un pequeño retraso
   (debounce).
6. **Tema claro/oscuro** (light/dark).

**Todo es local.** Importante para el examen:

- **No hay backend** (no hay servidor propio).
- **No hay login / usuarios / nube / colaboración.**
- Los datos se guardan en el propio dispositivo o navegador con **Hive**.

---

## 2. Qué está verificado y qué falta probar

**Qué está hecho y revisado (en código y/o validado al correr para Web):**

- Autosave que manda el snapshot al instante e identifica cada guardado por
  `noteId`.
- Una cola que serializa los guardados/borrados (`_writeChains` / `_enqueue`).
- Limpieza asíncrona sin un `whenComplete()` que dejara errores sueltos.
- `_persistNow()` y `_flush()` que **no** dicen "Guardado" si vos seguiste
  escribiendo, y que **no** muestran un "Error" viejo sobre una edición nueva
  pendiente (corregido en Fase 4.1).
- Borrado encolado y editor bloqueado mientras se borra; si el borrado falla, la
  nota se conserva y se **re-guarda** su último snapshot (corregido en Fase 4.1).
- Migración del lenguaje viejo `plain` al nuevo `plaintext`.
- Toolbar reducida a lo que pide la consigna.
- Snippets con selector (`DropdownButton`) y resaltado (`HighlightView`).
- El test generado por Flutter fue corregido para arrancar `TintaApp` en lugar
  del `MyApp` genérico.
- `flutter pub get`, `dart format lib`, `flutter analyze`, `flutter test` y
  `flutter build web` se ejecutaron con éxito.

> Nota Fase 4.1: una auditoría posterior a la guía encontró y corrigió dos bugs en
> `notes_screen.dart` (`_flush` y `_deleteNote`); esta documentación ya está
> sincronizada con el código corregido. La validación ejecutable real de Web
> quedó hecha después, con el scaffold de plataformas ya creado.

**Qué falta probar todavía:**

- `flutter build apk --debug`.
- Verificación Android real con Android SDK instalado.
- Si querés ir más allá, también conviene correr la app en un dispositivo
  Android físico o emulador cuando el SDK esté listo.

**Limitación conocida (muy importante):** si el almacenamiento **no** está listo
(Hive no inicializó), la app **conserva las ediciones en memoria** pero **no
ejecuta un borrado persistente**: cuando querés borrar sin storage, te avisa con
un mensaje y **no** finge que borró. Esto es a propósito, para ser honesta.

---

## 3. Árbol real del proyecto

```
lib/
├── main.dart                          # arranque de la app + tema + Hive
├── models/
│   ├── note.dart                      # clase Note (la nota)
│   └── code_snippet.dart              # clase CodeSnippet (un bloque de código)
├── services/
│   └── note_storage_service.dart      # guardar/leer/borrar en Hive
├── screens/
│   └── notes_screen.dart              # la pantalla principal y TODO el estado
└── widgets/
    ├── notes_sidebar.dart             # lista de notas (ListView.builder)
    ├── note_editor_panel.dart         # editor: título + rich text + snippets
    ├── code_snippet_editor_card.dart  # tarjeta de un bloque de código
    └── empty_note_state.dart          # cartel "ninguna nota seleccionada"
```

Qué hace cada archivo, en una línea:

- **`main.dart`**: enciende la app, inicia Hive, define tema claro/oscuro y
  muestra `NotesScreen`.
- **`models/note.dart`**: define qué es una nota (sus datos y cómo se guarda/lee).
- **`models/code_snippet.dart`**: define qué es un bloque de código.
- **`services/note_storage_service.dart`**: habla con Hive (la base local).
- **`screens/notes_screen.dart`**: es el "cerebro": guarda la lista de notas, cuál
  está seleccionada, el autosave, el borrado, etc.
- **`widgets/notes_sidebar.dart`**: dibuja la lista de notas a la izquierda.
- **`widgets/note_editor_panel.dart`**: dibuja el editor de la nota.
- **`widgets/code_snippet_editor_card.dart`**: dibuja una tarjeta de código.
- **`widgets/empty_note_state.dart`**: el cartel cuando no elegiste ninguna nota.

---

## 4. Cómo arranca la app: `main()`, `runApp`, Hive y `MaterialApp`

Toda app Flutter empieza en la función `main()`. En Tinta (archivo `lib/main.dart`):

```dart
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Inicialización de la persistencia local (Hive).
  final storage = NoteStorageService();
  Object? initError;
  try {
    await storage.init();
  } catch (e) {
    initError = e;
  }

  runApp(TintaApp(storage: storage, initError: initError));
}
```

Qué pasa, paso a paso:

1. `main()` es `Future<void> ... async`: es **asíncrona** porque necesita
   **esperar** (`await`) a que Hive arranque.
2. `WidgetsFlutterBinding.ensureInitialized()`: le avisa a Flutter "voy a hacer
   cosas (como abrir Hive) antes de dibujar; preparate". Es obligatorio cuando
   usás `await` antes de `runApp`.
3. `await storage.init()`: inicia la base local. Si **falla**, no rompemos la app:
   guardamos el error en `initError` y seguimos. (Honestidad: la app igual abre,
   pero avisa que no hay storage.)
4. `runApp(TintaApp(...))`: muestra la app en pantalla.

La raíz visual es `TintaApp`, que arma el `MaterialApp` (también en `lib/main.dart`):

```dart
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
```

- `useMaterial3: true`: usa el diseño moderno **Material 3**.
- `theme` y `darkTheme`: definen el modo claro y el oscuro.
- `themeMode: _themeMode`: decide cuál se usa (lo controla el botón de tema).
- `localizationsDelegates`: el último, `FlutterQuillLocalizations.delegate`, es
  **obligatorio** porque lo pide la librería del editor `flutter_quill`.
- `home: NotesScreen(...)`: la pantalla principal.

---

## 5. Qué es un Widget y cómo se arma la pantalla

En Flutter **todo es un Widget**: un texto, un botón, una fila, hasta la pantalla
entera. Un widget es una pieza visual que describe **cómo se ve** algo.

Hay dos tipos clave:

- **`StatelessWidget`**: no cambia solo. Se dibuja una vez con los datos que
  recibe. Ejemplo real (`lib/widgets/empty_note_state.dart`):

```dart
class EmptyNoteState extends StatelessWidget {
  const EmptyNoteState({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.edit_note_outlined, size: 72, color: theme.colorScheme.outline),
            const SizedBox(height: 16),
            Text('Ninguna nota seleccionada', style: theme.textTheme.titleMedium),
            // ...
          ],
        ),
      ),
    );
  }
}
```

- **`StatefulWidget`**: tiene un **estado** que puede cambiar mientras la app
  corre (por ejemplo, la lista de notas). En Tinta, `NotesScreen`,
  `NoteEditorPanel`, `CodeSnippetEditorCard` y `TintaApp` son `StatefulWidget`.

**Widgets de armado (layout)** que se usan en la pantalla principal
(`lib/screens/notes_screen.dart`):

- `Scaffold`: la estructura base de una pantalla (barra superior + cuerpo).
- `Row`: pone widgets en **fila** (uno al lado del otro).
- `Column`: pone widgets en **columna** (uno debajo del otro).
- `Expanded`: hace que un widget ocupe el espacio sobrante.

Tinta es **adaptable**: decide el layout según el ancho de la pantalla
(`lib/screens/notes_screen.dart`):

```dart
final isWide = MediaQuery.sizeOf(context).width >= _wideBreakpoint; // 720
// ...
child: isWide
    ? _WideLayout(sidebar: sidebar, editor: editor)
    : _NarrowLayout(
        showEditor: selected != null,
        sidebar: sidebar,
        editor: editor,
        onBack: () => setState(() => _selectedId = null),
      ),
```

- **Pantalla ancha** (≥ 720 px): sidebar **y** editor lado a lado (`_WideLayout`,
  que usa un `Row`).
- **Pantalla angosta** (< 720 px): muestra **o** la lista **o** el editor, con un
  botón "Notas" para volver (`_NarrowLayout`). Así no se desborda (overflow).

`_WideLayout` real:

```dart
return Row(
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    SizedBox(width: 300, child: sidebar),
    const VerticalDivider(width: 1),
    Expanded(child: editor),
  ],
);
```

---

## 6. Programación Orientada a Objetos: clase `Note`

La **POO** (Programación Orientada a Objetos) consiste en modelar las cosas del
problema como **objetos** con **atributos** (datos) y **métodos** (acciones). La
nota se modela con la clase `Note` (`lib/models/note.dart`).

**Atributos reales** (qué guarda cada nota):

```dart
final String id;               // identificador único
String title;                  // título
String quillDeltaJson;         // el texto con formato, guardado como JSON (Quill Delta)
String plainTextContent;       // copia en texto plano (para la vista previa)
List<CodeSnippet> codeSnippets;// los bloques de código de la nota
final DateTime createdAt;      // cuándo se creó (no cambia)
DateTime updatedAt;            // última modificación
```

- `id` y `createdAt` son `final`: **no cambian** una vez creada la nota.
- `title`, `quillDeltaJson`, etc. **sí** cambian al editar.

**Constructor** (cómo se crea una nota). Fijate el detalle de `codeSnippets`:

```dart
Note({
  required this.id,
  required this.title,
  required this.quillDeltaJson,
  required this.plainTextContent,
  required this.createdAt,
  required this.updatedAt,
  List<CodeSnippet>? codeSnippets,
}) : codeSnippets = codeSnippets ?? <CodeSnippet>[];
```

Si no te pasan `codeSnippets`, arranca con una **lista vacía** (`?? <CodeSnippet>[]`).

**`displayTitle`** (getter): un título "seguro" para mostrar:

```dart
String get displayTitle =>
    title.trim().isEmpty ? 'Sin título' : title.trim();
```

Si el título está vacío, muestra "Sin título".

**`preview`** (getter): primera línea recortada, para el sidebar:

```dart
String get preview {
  final firstLine = plainTextContent.trim().split('\n').first.trim();
  if (firstLine.isEmpty) return 'Nota vacía';
  return firstLine.length > 60 ? '${firstLine.substring(0, 60)}…' : firstLine;
}
```

**`copyWith`**: crea una **copia** de la nota cambiando solo lo que quieras. Esto
es clave para el autosave (se usa para sacar una "foto" inmutable):

```dart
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
```

**`toMap()`**: convierte la nota a un mapa simple (para guardarla en Hive):

```dart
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
```

**`fromMap()`**: hace lo inverso, arma una `Note` desde el mapa guardado. Es
**tolerante**: si una nota vieja no tenía `codeSnippets`, la lee como lista vacía:

```dart
factory Note.fromMap(Map<String, dynamic> map) {
  // ...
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
    id: (map['id'] as String?) ?? 'note_${DateTime.now().microsecondsSinceEpoch}',
    title: (map['title'] as String?) ?? '',
    quillDeltaJson: (map['quillDeltaJson'] as String?) ?? emptyDelta,
    plainTextContent: (map['plainTextContent'] as String?) ?? '',
    codeSnippets: snippets,
    createdAt: parseDate(map['createdAt']),
    updatedAt: parseDate(map['updatedAt']),
  );
}
```

---

## 7. Clase `CodeSnippet`

Un bloque de código es **un objeto** porque tiene datos propios (qué lenguaje es y
qué código contiene) y necesita guardarse/leerse. Por eso existe la clase
`CodeSnippet` (`lib/models/code_snippet.dart`).

**Atributos**:

```dart
final String id;     // id del snippet dentro de la nota
String language;     // lenguaje (uno de los soportados)
String code;         // el código en texto
```

**Lenguajes soportados** (selector) y el lenguaje por defecto:

```dart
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
```

**`plaintext`** es el valor para "texto sin lenguaje". Ojo: el valor que se
**guarda** es `plaintext`, pero en la pantalla se muestra el texto humano
"texto plano" gracias a:

```dart
static String labelFor(String language) =>
    language == 'plaintext' ? 'texto plano' : language;
```

**Migración histórica `plain` → `plaintext`** (en `fromMap`): en una versión vieja
se guardaba `plain`, que **no** es válido para el resaltador. Por eso, al leer, se
convierte de verdad a `plaintext` **antes** de validar:

```dart
factory CodeSnippet.fromMap(Map<String, dynamic> map) {
  final rawLang = (map['language'] as String?) ?? defaultLanguage;
  // 1) Normalización/migración explícita de datos antiguos.
  final normalized = rawLang == 'plain' ? 'plaintext' : rawLang;
  // 2) Validar el valor ya normalizado; default sólo si es desconocido.
  final lang = supportedLanguages.contains(normalized)
      ? normalized
      : defaultLanguage;
  return CodeSnippet(
    id: (map['id'] as String?) ?? 'snip_${DateTime.now().microsecondsSinceEpoch}',
    language: lang,
    code: (map['code'] as String?) ?? '',
  );
}
```

Detalle fino para el examen: la migración pasa **antes** de validar. Si validáramos
primero, `plain` (que ya no está en la lista) caería al default `dart` y se
perdería la intención del usuario. Así, `plain` → `plaintext` de verdad.

**`copyWith` y `toMap`** completan la clase (mismas ideas que en `Note`).

---

## 8. Gestión de estado: `StatefulWidget` y `setState()`

El "estado" son los datos que cambian mientras la app corre. En Tinta, el dueño
del estado es `NotesScreen` (`lib/screens/notes_screen.dart`). Algunas variables
de estado reales:

```dart
final List<Note> _notes = <Note>[];   // todas las notas en memoria
String? _selectedId;                   // id de la nota seleccionada (o null)
```

**La regla de oro:** si cambiás una variable y querés que la pantalla se
**redibuje**, tenés que hacerlo dentro de `setState(() { ... })`. Si cambiás la
variable **sin** `setState`, el dato cambia por dentro pero la interfaz **no se
entera** y no se actualiza.

Ejemplo de creación (`_createNote`):

```dart
setState(() {
  _notes.insert(0, note);
  _selectedId = note.id;
});
```

Ejemplo al recibir un cambio del editor (`_onEditorChanged`): vuelca el cambio a
memoria **ya mismo** dentro de `setState`:

```dart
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
```

Ejemplo de selección (`_selectNote`):

```dart
void _selectNote(String id) {
  setState(() => _selectedId = id);
}
```

**Por qué importa:** sin `setState`, por ejemplo, escribirías el título nuevo en
memoria pero el sidebar seguiría mostrando el viejo. `setState` le dice a Flutter
"redibujá con los datos nuevos".

---

## 9. `ListView.builder`

Cuando tenés una lista de cosas (las notas), no escribís una por una a mano:
usás `ListView.builder`, que las construye **bajo demanda**. Ejemplo real del
sidebar (`lib/widgets/notes_sidebar.dart`):

```dart
ListView.builder(
  itemCount: notes.length,
  itemBuilder: (context, index) {
    final note = notes[index];
    final selected = note.id == selectedId;
    return ListTile(
      selected: selected,
      title: Text(note.displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(note.preview, maxLines: 1, overflow: TextOverflow.ellipsis),
      onTap: () => onSelect(note.id),
      trailing: IconButton(
        tooltip: 'Borrar',
        icon: const Icon(Icons.delete_outline),
        onPressed: () => onDelete(note),
      ),
    );
  },
);
```

- `itemCount`: cuántos elementos hay (acá, `notes.length`).
- `itemBuilder`: función que arma **un** elemento; recibe el `index`.
- `index`: la posición; con `notes[index]` sacás la nota de esa fila.
- **Por qué conviene:** si hay 200 notas, solo construye las visibles, y no tenés
  que escribir 200 `ListTile` a mano.

También hay un **segundo** `ListView.builder` para los snippets dentro del editor
(`lib/widgets/note_editor_panel.dart`):

```dart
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
      onLanguageChanged: (lang) => _changeSnippetLanguage(index, lang),
      onCodeChanged: (code) => _changeSnippetCode(index, code),
      onDelete: () => _deleteSnippet(index),
    );
  },
);
```

- `shrinkWrap: true` + `physics: NeverScrollableScrollPhysics()`: este ListView
  **no** scrollea solo; el scroll lo maneja el `ListView` de afuera. Así se evita
  el error de "dos listas peleando por el scroll" y el overflow.

---

## 10. CRUD completo de notas

**CRUD** = Crear, Read (leer/ver), Update (editar), Delete (borrar). Todo está en
`lib/screens/notes_screen.dart`.

**Crear** (`_createNote`): arma una `Note` nueva, la mete en la lista, la
selecciona, e intenta guardarla. El mensaje (SnackBar) depende del resultado real:

```dart
final outcome = await _persistNow(note.id);
switch (outcome) {
  case SaveOutcome.persisted:
    _showSnackBar('Nota creada');
  case SaveOutcome.memoryOnly:
    _showSnackBar('Nota creada (sólo en memoria, sin almacenamiento)');
  case SaveOutcome.failed:
    _showSnackBar('Nota creada pero no se pudo guardar en disco');
}
```

**Leer/seleccionar**: al tocar una nota del sidebar se llama `_selectNote(id)`, que
cambia `_selectedId` con `setState`. El editor de la derecha muestra esa nota.

**Editar**: cuando escribís en el editor, este avisa con `onChanged` y
`NotesScreen._onEditorChanged` actualiza la nota en memoria (sección 8) y agenda el
guardado (sección 14).

**Borrar** (`_confirmDelete`): primero pide **confirmación** con un `AlertDialog`:

```dart
final confirmed = await showDialog<bool>(
  context: context,
  builder: (context) {
    return AlertDialog(
      title: const Text('Borrar nota'),
      content: Text('¿Querés borrar "${note.displayTitle}"? '
          'Esta acción no se puede deshacer.'),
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
```

**Feedback visual**: los avisos cortos salen con `SnackBar` (`_showSnackBar`).

**Memoria vs Hive (clave para el examen):**
- Tus ediciones se guardan **primero en memoria** (en `_notes`), instantáneo.
- Después se escriben en **Hive** (disco) mediante el autosave.
- El cartelito de estado ("Guardando…", "Guardado", "Sólo en memoria", "Error")
  refleja qué pasó con la escritura en Hive, no solo con la memoria.

---

## 11. Editor rich text con `flutter_quill`

El editor de texto con formato usa la librería **`flutter_quill`**
(`lib/widgets/note_editor_panel.dart`). El "cerebro" del editor es un
**`QuillController`**.

Se arma a partir del texto guardado de la nota, que está en formato **Quill Delta**
(un JSON que describe el texto con su formato):

```dart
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
```

- `jsonDecode(...)`: convierte el texto JSON en una lista de "operaciones".
- `Document.fromJson(decoded)`: arma el documento de Quill desde esa lista.
- Si algo está roto o vacío, cae a `Document()` (documento vacío). No explota.

Para **guardar**, hace el camino inverso (en `_emitChange`):

```dart
deltaJson = jsonEncode(_quillController.document.toDelta().toJson());
plainText = _quillController.document.toPlainText();
```

- `toDelta().toJson()` → el formato; `jsonEncode` → a texto para Hive.
- `toPlainText()` → texto plano (para la vista previa del sidebar).

La **barra de herramientas** es `QuillSimpleToolbar`, configurada para mostrar
**solo** lo que pide la consigna y apagar el resto explícitamente:

```dart
QuillSimpleToolbar(
  controller: _quillController,
  config: const QuillSimpleToolbarConfig(
    // Activos:
    showBoldButton: true,
    showItalicButton: true,
    showHeaderStyle: true,
    showListBullets: true,
    showListNumbers: true,
    showUndo: true,
    showRedo: true,
    showClearFormat: true,
    // Apagados (fuera de alcance):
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
)
```

**Muy importante:** fijate `showCodeBlock: false`. Los bloques de código de Tinta
**NO** son el "code block" nativo de Quill. Son **objetos `CodeSnippet` separados**,
con su propio editor y resaltado. El code block de Quill se deja apagado para no
confundir.

---

## 12. Bloques de código y syntax highlighting

Cada bloque de código se dibuja con `CodeSnippetEditorCard`
(`lib/widgets/code_snippet_editor_card.dart`). Tiene tres partes.

**1) Selector de lenguaje** (`DropdownButton`):

```dart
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
)
```

Muestra el nombre humano con `labelFor` (por eso ves "texto plano" aunque el valor
sea `plaintext`).

**2) Campo para escribir el código** (`TextField` multilínea):

```dart
TextField(
  controller: _codeController,
  maxLines: null,
  minLines: 3,
  keyboardType: TextInputType.multiline,
  style: const TextStyle(fontFamily: 'monospace', fontSize: 14),
  // ...
)
```

**3) Vista previa con resaltado** (`HighlightView`), solo si hay código:

```dart
HighlightView(
  _codeController.text,
  language: widget.snippet.language,
  theme: isDark ? monokaiSublimeTheme : githubTheme,
  padding: const EdgeInsets.all(12),
  textStyle: const TextStyle(fontFamily: 'monospace', fontSize: 13),
)
```

- `language:` le dice al resaltador qué colores usar.
- `theme:` cambia según el modo: `monokaiSublimeTheme` (oscuro) o `githubTheme`
  (claro). Esos temas vienen de `flutter_highlight`.

**Flujo de un snippet** (lógica en `note_editor_panel.dart`):
- **Agregar**: el botón "Agregar bloque" llama `_addSnippet()`, que mete un
  `CodeSnippet` nuevo (lenguaje `dart`, código vacío) y avisa el cambio.
- **Cambiar lenguaje**: `_changeSnippetLanguage(index, lang)`.
- **Escribir código**: `_changeSnippetCode(index, code)`.
- **Borrar**: `_deleteSnippet(index)`.
- Cualquiera de estas acciones termina llamando `_emitChange()`, que manda el
  snapshot a `NotesScreen` (y eso dispara el autosave).

---

## 13. Persistencia local con Hive

La base local es **Hive**, encapsulada en `NoteStorageService`
(`lib/services/note_storage_service.dart`). Hive guarda datos como
**clave → valor**; acá la clave es el `id` de la nota y el valor es su mapa JSON.

Iniciar y abrir la "caja" (box):

```dart
Future<void> init() async {
  await Hive.initFlutter();
  _box = await Hive.openBox<dynamic>(_boxName); // _boxName = 'notes'
}
```

Guardar (insertar o actualizar = **upsert**):

```dart
Future<void> upsertNote(Note note) async {
  final box = _requireBox();
  await box.put(note.id, note.toMap());
}
```

Borrar:

```dart
Future<void> deleteNote(String id) async {
  final box = _requireBox();
  await box.delete(id);
}
```

Leer todas (ordenadas por fecha de modificación, más nueva primero):

```dart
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
```

**Por qué Map JSON y no adapters/codegen:** Hive permite guardar objetos complejos
generando "adapters" con `build_runner` (generación de código). Tinta **evita** eso
a propósito: guarda un **mapa simple** con `toMap()` y lo lee con `fromMap()`. Es
más fácil de entender, no necesita generadores y alcanza para el MVP.

**Formato real de una nota guardada** (incluye `codeSnippets`):

```json
{
  "id": "note_0_1717000000000000",
  "title": "Mi nota",
  "quillDeltaJson": "[{\"insert\":\"Hola\\n\"}]",
  "plainTextContent": "Hola",
  "codeSnippets": [
    { "id": "snip_0_...", "language": "dart", "code": "void main() {}" }
  ],
  "createdAt": "2026-05-30T08:00:00.000",
  "updatedAt": "2026-05-30T08:05:00.000"
}
```

---

## 14. Autosave y debounce — explicación especial

Esta es la parte más difícil; va despacio. Todo está en
`lib/screens/notes_screen.dart` (el dueño del estado) y el editor solo **avisa**.

### Idea 1: el panel avisa al instante (no espera)
El editor (`note_editor_panel.dart`) **no** tiene timer ni guarda él mismo. En cada
cambio manda el snapshot completo, **incluyendo `noteId`**:

```dart
void _emitChange() {
  // ...arma deltaJson y plainText...
  widget.onChanged(
    noteId: widget.note.id,
    title: _titleController.text,
    quillDeltaJson: deltaJson,
    plainText: plainText,
    codeSnippets: _snippets,
  );
}
```

Como el dato viaja **ya** a `NotesScreen` y se guarda en memoria al toque, si te
vas a otra nota antes de que termine el guardado, **no se pierde nada**.

### Idea 2: el timer de 800 ms vive en `NotesScreen`
El "debounce" es esperar un ratito antes de guardar en disco, para no escribir en
cada tecla. Ese timer está en la pantalla, **uno por `noteId`**:

```dart
final Map<String, Timer> _saveTimers = <String, Timer>{};
static const Duration _debounceDelay = Duration(milliseconds: 800);

// dentro de _onEditorChanged:
_saveTimers[noteId]?.cancel();
_saveTimers[noteId] = Timer(_debounceDelay, () {
  _flush(noteId);
});
```

Si seguís escribiendo, se **cancela** el timer anterior y se arma uno nuevo. Recién
cuando parás 800 ms, se ejecuta `_flush(noteId)`.

### Idea 3: `noteId` para no mezclar notas
Todo se identifica por `noteId`: el timer, el estado y la revisión. Así, un
guardado que tarda **nunca** escribe en otra nota aunque vos cambies de selección.

### Idea 4: `_revisions` evita "carreras"
Cada edición sube un contador de revisión:

```dart
_revisions[noteId] = (_revisions[noteId] ?? 0) + 1;
```

Cuando un guardado termina, solo dice "Guardado" si la revisión que mandó **sigue
siendo la actual**. Y muy importante (corregido en Fase 4.1): si el guardado
**falla** pero esa revisión ya era **vieja** (vos seguiste escribiendo), **no**
mostramos "Error", porque taparía tu edición nueva que todavía está pendiente; en
ese caso queda "Guardando":

```dart
final stillCurrent = revisionAtSend == (_revisions[noteId] ?? 0);
setState(() {
  if (outcome == SaveOutcome.failed) {
    // error sólo si es la revisión vigente; si no, la nueva edición sigue pendiente
    _saveStatus[noteId] = stillCurrent ? SaveStatus.error : SaveStatus.saving;
  } else if (stillCurrent) {
    _saveStatus[noteId] = SaveStatus.saved;
  } else {
    _saveStatus[noteId] = SaveStatus.saving; // hubo edición más nueva
  }
});
```

En criollo: un error **viejo** no debe tapar el estado de una edición **nueva**.
Esta misma regla la usan tanto `_flush()` como `_persistNow()`.

### Idea 5: `SaveStatus` (lo que ves arriba a la derecha)
Es un `enum` (`note_editor_panel.dart`):

```dart
enum SaveStatus { idle, saving, saved, error, memoryOnly }
```

- `saving`: "Guardando…"; `saved`: "Guardado"; `error`: "Error al guardar";
  `memoryOnly`: "Sólo en memoria" (no había storage); `idle`: "Sin cambios".

### Idea 6: snapshot inmutable
Antes de guardar, se saca una **foto** (copia) de la nota, así si seguís escribiendo
no se "ensucia" lo que se está guardando:

```dart
final snapshot = note.copyWith(
  codeSnippets:
      note.codeSnippets.map((s) => s.copyWith()).toList(growable: false),
);
```

### Idea 7: la cola `_writeChains` / `_enqueue`
Para que dos operaciones de la **misma** nota no choquen, se **encolan** una detrás
de otra:

```dart
Future<void> _enqueue(String noteId, Future<void> Function() op) {
  final previous = _writeChains[noteId] ?? Future<void>.value();
  final next = previous.then<void>(
    (_) => op(),
    onError: (Object _, StackTrace __) => op(),
  );
  _writeChains[noteId] = next;
  // limpieza que cubre éxito Y error (sin dejar errores sueltos):
  next.then<void>(
    (_) => cleanup(),
    onError: (Object _, StackTrace __) => cleanup(),
  );
  return next;
}
```

- `previous.then(... )`: la nueva operación corre **después** de la anterior.
- `onError: (_, __) => op()`: aunque la anterior haya fallado, la siguiente igual
  corre (la cola **se recupera** de errores; por ejemplo, un borrado debe poder
  ejecutarse aunque un guardado anterior haya fallado).
- La limpieza usa `then` con dos ramas en vez de `whenComplete()`, justamente para
  no dejar un "error asíncrono sin manejar".

### Idea 8: el delete espera a los guardados (y no pierde cambios)
Al borrar, el `deleteNote` se **encola** detrás de cualquier guardado en curso de
esa nota, y solo se ejecuta cuando llega su turno:

```dart
await _enqueue(id, () => widget.storage.deleteNote(id));
```

Antes de borrar se marca la nota como `deleting` (se bloquea el editor) e
`invalidated` (se bloquean guardados nuevos), para que ningún guardado tardío la
"resucite".

**Dos detalles importantes corregidos en Fase 4.1:**

1. **Primero se chequea si hay storage, después se cancela el autosave.** Si no hay
   almacenamiento, se avisa y se sale **sin** cancelar el timer pendiente, así el
   autosave puede terminar honestamente en "Sólo en memoria". (Antes se cancelaba
   el timer demasiado pronto.)

2. **Si el borrado falla, no se pierden tus últimos cambios.** Como al borrar se
   canceló el autosave pendiente, si Hive falla al borrar, la nota se rehabilita y
   se vuelve a guardar su snapshot actual pasando por la misma cola:

```dart
if (!ok) {
  setState(() {
    _deleting.remove(id);
    _invalidated.remove(id);
  });
  _showSnackBar('No se pudo borrar: la nota se conserva.');
  await _flush(id);   // re-guarda el último snapshot (no se pierde nada)
  return;
}
```

Si ese re-guardado también fallara, quedaría visible "Error al guardar" (honesto).

### Idea 9: `_persistNow()` no miente
Cuando creás una nota, se guarda enseguida con `_persistNow`. Pero si empezaste a
escribir mientras se guardaba, **no** puede decir "Guardado", porque tu texto nuevo
todavía no está en disco:

```dart
final revisionAtSend = _revisions[noteId] ?? 0;
// ...await _enqueue(...)...
final stillCurrent = revisionAtSend == (_revisions[noteId] ?? 0);
setState(() {
  if (outcome == SaveOutcome.failed) {
    _saveStatus[noteId] = stillCurrent ? SaveStatus.error : SaveStatus.saving;
  } else if (stillCurrent) {
    _saveStatus[noteId] = SaveStatus.saved;
  } else {
    _saveStatus[noteId] = SaveStatus.saving; // seguís escribiendo: aún no guardado
  }
});
```

---

## 15. `async`, `await`, `Future` y `Timer`

La **asincronía** sirve para tareas que tardan (abrir base, escribir en disco) sin
congelar la pantalla.

- **`Future<T>`**: una "promesa" de un valor que llegará **después**. Ejemplo:
  `Future<void> init()` en el servicio: promete terminar de iniciar Hive.
- **`async`**: marca una función que usa asincronía. Ej.: `Future<void> main() async`.
- **`await`**: "esperá acá a que esto termine, sin trabar la app". Ej.:
  `await storage.init();` en `main`.
- **`try/catch`**: maneja errores de cosas que pueden fallar:

```dart
try {
  await storage.init();
} catch (e) {
  initError = e;   // si falla, lo recordamos y seguimos
}
```

- **`Timer`**: ejecuta algo **dentro de un rato**. Es el corazón del debounce:

```dart
_saveTimers[noteId] = Timer(_debounceDelay, () {  // 800 ms
  _flush(noteId);
});
```

- **`_enqueue` devuelve un `Future<void>`** y los que lo usan hacen `await` para
  saber si salió bien o mal:

```dart
try {
  await _enqueue(noteId, () => widget.storage.upsertNote(snapshot));
  outcome = SaveOutcome.persisted;
} catch (_) {
  outcome = SaveOutcome.failed;
}
```

En criollo: `Future` = "te aviso cuando esté"; `await` = "espero sin trabar";
`async` = "esta función espera cosas"; `Timer` = "hacelo en X tiempo".

---

## 16. Controllers y `dispose()`

Algunos widgets usan **controllers** para manejar texto, scroll o foco. Esos
objetos hay que **liberarlos** cuando el widget desaparece, o quedan ocupando
memoria (memory leak). Eso se hace en `dispose()`.

En el editor (`note_editor_panel.dart`):

```dart
late final TextEditingController _titleController;   // el título
late final QuillController _quillController;          // el texto con formato
final FocusNode _editorFocusNode = FocusNode();       // el foco del editor
final ScrollController _editorScrollController = ScrollController(); // scroll
```

Se crean en `initState` y se les agregan **listeners** (para avisar cambios):

```dart
_titleController.addListener(_emitChange);
_quillController.addListener(_emitChange);
```

Y se liberan en `dispose()` (sacando primero los listeners):

```dart
@override
void dispose() {
  _titleController.removeListener(_emitChange);
  _quillController.removeListener(_emitChange);
  _titleController.dispose();
  _quillController.dispose();
  _editorFocusNode.dispose();
  _editorScrollController.dispose();
  super.dispose();
}
```

La tarjeta de snippet (`code_snippet_editor_card.dart`) hace lo mismo con su
`_codeController`:

```dart
@override
void dispose() {
  _codeController.removeListener(_onCodeChanged);
  _codeController.dispose();
  super.dispose();
}
```

**Los timers** del autosave se cancelan desde `NotesScreen.dispose()` (porque ahí
viven):

```dart
@override
void dispose() {
  for (final timer in _saveTimers.values) {
    timer.cancel();
  }
  _saveTimers.clear();
  super.dispose();
}
```

---

## 17. Tema dark/light

El modo claro/oscuro lo controla `TintaApp` (`lib/main.dart`) con un `ThemeMode`:

```dart
ThemeMode _themeMode = ThemeMode.system;

void _toggleTheme() {
  setState(() {
    _themeMode =
        _themeMode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;
  });
}
```

- Arranca en `ThemeMode.system` (sigue al sistema).
- El botón de la barra (en `NotesScreen`) llama `onToggleTheme` y cambia entre
  claro y oscuro **con `setState`** (por eso se actualiza la pantalla).

Los dos temas se definen con Material 3:

```dart
theme: ThemeData(useMaterial3: true, colorSchemeSeed: seed, brightness: Brightness.light),
darkTheme: ThemeData(useMaterial3: true, colorSchemeSeed: seed, brightness: Brightness.dark),
```

**El resaltado de código** también respeta el modo: en
`code_snippet_editor_card.dart` se elige el tema del `HighlightView` según si la
app está oscura:

```dart
final isDark = theme.brightness == Brightness.dark;
// ...
theme: isDark ? monokaiSublimeTheme : githubTheme,
```

Así el código se ve bien tanto en claro como en oscuro.

---

## 18. Cómo cumple la rúbrica

| Requisito escolar | Archivo real | Clase/método | Explicación simple | Estado |
|---|---|---|---|---|
| Modularización (carpetas) | `lib/models`, `lib/screens`, `lib/widgets`, `lib/services` | — | Código separado por responsabilidad | Implementado en código |
| POO (clase tipada) | `lib/models/note.dart`, `lib/models/code_snippet.dart` | `Note`, `CodeSnippet` | Objetos con atributos y métodos | Implementado en código |
| `StatefulWidget` + `setState` | `lib/screens/notes_screen.dart` | `_NotesScreenState` | Estado que cambia y redibuja | Implementado en código |
| `ListView.builder` | `lib/widgets/notes_sidebar.dart` (y snippets en el editor) | `build` | Lista construida bajo demanda | Implementado en código |
| CRUD + feedback | `lib/screens/notes_screen.dart` | `_createNote`, `_onEditorChanged`, `_deleteNote`, `_confirmDelete`, `_showSnackBar` | Crear/editar/borrar con SnackBar y AlertDialog | Implementado en código |
| Rich text | `lib/widgets/note_editor_panel.dart` | `QuillController`, `QuillSimpleToolbar`, `QuillEditor.basic` | Negrita, itálica, títulos, listas | Implementado en código |
| Bloques de código + resaltado | `lib/widgets/code_snippet_editor_card.dart` | `DropdownButton`, `HighlightView` | Selector de lenguaje + colores | Implementado en código |
| Autosave (debounce) | `lib/screens/notes_screen.dart` | `_onEditorChanged`, `_flush`, `_saveTimers` | Guarda solo, con retraso de 800 ms | Implementado en código |
| Tema dark/light | `lib/main.dart` | `_themeMode`, `_toggleTheme` | Cambio de tema con botón | Implementado en código |
| Persistencia local | `lib/services/note_storage_service.dart` | `init`, `upsertNote`, `deleteNote`, `loadNotes` | Hive con Map JSON, sin backend | Implementado en código |
| Compilar / analizar / build | — | — | `pub get` / `analyze` / `build web` | **Pendiente (sin SDK)** |

---

## 19. Errores típicos que podrían tomarte

Errores ligados a **este** código:

1. **Olvidar `setState`**: si cambiás `_selectedId` o el título de la nota sin
   `setState`, la pantalla **no se actualiza**. (Ver sección 8.)
2. **Confundir `child` y `children`**: `child` es **un** widget; `children` es una
   **lista** (como en `Column`/`Row`). Poner uno donde va el otro da error.
3. **Olvidar `dispose`**: si no liberás `TextEditingController`/`QuillController`,
   se filtra memoria. (Ver sección 16.)
4. **Guardar la nota sin serializar el Delta**: hay que pasar el documento a JSON
   con `toDelta().toJson()` + `jsonEncode`; si guardás el objeto vivo de Quill, no
   sirve para Hive.
5. **Borrar antes de esperar la persistencia**: si borrás de la UI antes de que el
   `await storage.deleteNote` termine, podés tener inconsistencias. Tinta **encola**
   el borrado detrás de los guardados y recién saca de la lista si salió bien.
   Además (Fase 4.1): si el borrado **falla**, la nota se conserva y se **vuelve a
   guardar** su último snapshot con `await _flush(id)`, así no se pierden los
   cambios que estaban en memoria. Y si no hay storage, no se cancela el autosave
   pendiente (puede cerrar en "Sólo en memoria").
6. **Decir "Guardado" antes del `await`**: marcar `SaveStatus.saved` sin esperar el
   resultado real sería mentir. Tinta solo marca `saved` después del `await` y si
   la revisión sigue vigente. Cuidado también con el caso simétrico (Fase 4.1): un
   **error de una revisión vieja** no debe mostrar "Error" si ya hay una edición
   nueva pendiente; en ese caso el estado correcto es "Guardando".
7. **Usar `plain` en vez de `plaintext`**: `plain` no es válido para
   `HighlightView`; por eso se migra a `plaintext` en `CodeSnippet.fromMap`.
8. **No diferenciar memoria de Hive**: tus cambios viven primero en `_notes`
   (memoria) y luego en Hive (disco). Si no hay storage, quedan **solo en memoria**.

---

## 20. Flujo completo real de la app

1. **Abrís la app** → corre `main()` (`lib/main.dart`).
2. **Inicia Hive** → `await storage.init()` (si falla, guarda `initError`).
3. **Se dibuja `NotesScreen`** y en `initState` llama `_loadNotes()`.
4. **Carga notas** desde Hive con `loadNotes()` (ordenadas por fecha) → `setState`.
5. **Creás una nota** → botón "Nueva nota" → `_createNote()` → se inserta, se
   selecciona y se intenta guardar con `_persistNow`.
6. **Editás** título / texto / snippets → el editor llama `onChanged` →
   `_onEditorChanged` vuelca a memoria al instante (`setState`).
7. **Debounce** → se arma un `Timer` de 800 ms por `noteId`.
8. **Se encola el guardado** → al dispararse el timer, `_flush` saca un snapshot y
   hace `await _enqueue(... upsertNote ...)`.
9. **Muestra el estado** → "Guardando…", luego "Guardado" (o "Sólo en memoria" /
   "Error" según corresponda).
10. **Agregás un snippet** → "Agregar bloque" → elegís lenguaje, escribís código,
    ves la vista previa resaltada; cada cambio reusa el mismo autosave.
11. **Borrás una nota** → confirmás en el `AlertDialog`. Si hay storage, se cancela
    su autosave pendiente, se bloquea el editor y se encola `deleteNote`. Si sale
    bien, se saca de la lista y aparece "Nota borrada". Si **falla**, la nota se
    conserva y se vuelve a guardar su snapshot actual (`await _flush(id)`) para no
    perder cambios. Si no hay storage, se avisa y no se finge el borrado.

---

## 21. Preguntas probables de examen (con respuestas)

1. **¿Qué es un Widget?** Una pieza visual de la interfaz; en Flutter casi todo es
   un widget (texto, botón, fila, pantalla).
2. **¿Diferencia entre `StatelessWidget` y `StatefulWidget`?** El primero no cambia
   solo; el segundo tiene estado que puede cambiar y redibujar. Ej. stateless:
   `EmptyNoteState`; stateful: `NotesScreen`.
3. **¿Qué hace `setState`?** Avisa a Flutter que el estado cambió para que redibuje.
   Sin él, el dato cambia pero la UI no se actualiza.
4. **¿Para qué `ListView.builder`?** Para construir listas largas bajo demanda,
   usando `itemCount` e `itemBuilder`. Se usa en el sidebar y en los snippets.
5. **¿Qué guarda la clase `Note`?** `id`, `title`, `quillDeltaJson`,
   `plainTextContent`, `codeSnippets`, `createdAt`, `updatedAt`.
6. **¿Qué es `copyWith` y para qué se usa?** Crea una copia cambiando algunos
   campos; en el autosave se usa para sacar un snapshot inmutable.
7. **¿Qué es Hive y cómo guarda los datos?** Una base local clave→valor; Tinta
   guarda cada nota como Map JSON con `box.put(id, note.toMap())`.
8. **¿Por qué Map JSON y no adapters?** Para evitar `build_runner`/codegen; es más
   simple y alcanza para el MVP.
9. **¿Qué es Quill Delta?** Un formato JSON que describe el texto con su formato;
   se guarda en `quillDeltaJson` y se lee con `Document.fromJson`.
10. **¿Por qué `showCodeBlock: false`?** Porque los bloques de código de Tinta son
    objetos `CodeSnippet` aparte, no el code block nativo de Quill.
11. **¿Qué es un controller y por qué `dispose`?** Maneja texto/scroll/foco; hay que
    liberarlo en `dispose()` para no filtrar memoria.
12. **¿Qué es `async`/`await`/`Future`?** Herramientas para tareas que tardan sin
    trabar la app: `Future` es la promesa, `await` espera, `async` marca la función.
13. **¿Qué es el debounce y por qué 800 ms?** Esperar un ratito antes de guardar en
    disco para no escribir en cada tecla; acá son 800 ms con un `Timer`.
14. **¿Por qué el timer vive en `NotesScreen` y no en el editor?** Para que cambiar
    de nota o destruir el editor no pierda el guardado pendiente; el dato ya está en
    memoria de la pantalla.
15. **¿Qué es `_revisions` y para qué sirve?** Un contador por nota; evita que un
    guardado viejo marque "Guardado" si después editaste algo nuevo.
16. **¿Qué hace `_writeChains`/`_enqueue`?** Encolan las operaciones de la misma
    nota para que no choquen; un borrado espera a un guardado en curso.
17. **¿Qué es `CodeSnippet`?** Un objeto con `id`, `language` y `code` que representa
    un bloque de código de la nota.
18. **¿Cómo funciona el syntax highlighting?** Con `HighlightView`, pasándole el
    código, el `language` y un `theme` (claro u oscuro).
19. **¿Cómo cambia el tema claro/oscuro?** Con `ThemeMode` en `TintaApp` y el botón
    que llama `_toggleTheme()` (con `setState`).
20. **¿Por qué no hay backend?** Es una app local; los datos se guardan en el
    dispositivo con Hive. No hay servidor, login ni nube.
21. **¿Qué pasa si Hive no inicia?** La app abre igual, avisa el error, conserva las
    ediciones en memoria y **no** finge borrados persistentes.
22. **¿Qué significan los estados de guardado?** `saving` (guardando), `saved`
    (guardado), `memoryOnly` (solo en memoria), `error` (falló), `idle` (sin cambios).

---

## 22. Machete final (una página)

- **Tinta** = notas locales (Web/Android), rich text + bloques de código.
  **Sin backend/login/nube.** Datos en **Hive**.
- **Arranque**: `main()` → `ensureInitialized()` → `await storage.init()` →
  `runApp(TintaApp)`.
- **Widgets**: todo es widget. `Stateless` (no cambia) vs `Stateful` (cambia con
  `setState`). Layout: `Scaffold`, `Row`, `Column`, `Expanded`.
- **Modelo**: `Note` (id, title, quillDeltaJson, plainTextContent, codeSnippets,
  createdAt, updatedAt) con `toMap`/`fromMap`/`copyWith`. `CodeSnippet` (id,
  language, code).
- **Estado**: `NotesScreen` guarda `_notes` y `_selectedId`. Cambios → `setState`.
- **Lista**: `ListView.builder` (`itemCount`, `itemBuilder`, `index`).
- **CRUD**: crear (`_createNote`), editar (`_onEditorChanged`), borrar
  (`_confirmDelete` → `AlertDialog` → `_deleteNote`), avisos con `SnackBar`.
- **Rich text**: `QuillController` + `QuillSimpleToolbar` (solo bold, italic,
  headers, listas, undo/redo, clear). Texto = Quill Delta JSON.
- **Código**: `CodeSnippet` + `DropdownButton` + `HighlightView`
  (github claro / monokai oscuro). `plaintext` (no `plain`).
- **Autosave**: el editor avisa al toque (`onChanged` con `noteId`); el debounce
  (`Timer` 800 ms) vive en `NotesScreen`; `_revisions` evita carreras; snapshot con
  `copyWith`; `_writeChains`/`_enqueue` serializan; delete encolado; nunca
  "Guardado" sin `await`.
- **Async**: `Future`/`await`/`async`/`Timer`/`try-catch`.
- **dispose()**: liberar `TextEditingController`, `QuillController`, `FocusNode`,
  `ScrollController`; cancelar timers.
- **Tema**: `ThemeMode` + `_toggleTheme()` con Material 3.
- **Honestidad**: implementado en código; **NO** compilado (sin SDK, faltan
  `web/`/`android/`).

---

## 23. Validación ejecutable real y comandos finales

> Esta es la verificación real que ya quedó hecha en esta máquina.

```bash
flutter --version
# PASSED — Flutter 3.44.0

dart --version
# PASSED — Dart 3.12.0

flutter doctor -v
# PASSED con advertencia: Android SDK ausente

flutter create . --platforms=web,android
# PASSED — generó web/, android/, test/, .metadata y pubspec.lock

flutter pub get
# PASSED

dart format lib
# PASSED

flutter analyze
# PASSED después de corregir test/widget_test.dart

flutter test
# PASSED

flutter build web
# PASSED

flutter build apk --debug
# NOT RUN — Android SDK ausente
```

Con esto, podés afirmar honestamente que **Web fue verificada ejecutablemente**.
**Android** quedó scaffolded, pero sigue pendiente de SDK/build real.
