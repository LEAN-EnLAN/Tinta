# PROJECT_CONTEXT.md — Tinta

## Qué es
App escolar de notas **local, sin backend**, Web y Android (estilo Apple Notes /
Notion simple). Flutter + Material 3. **Validado ejecutablemente para Web;
Android pendiente de SDK/build.**

## Spec del MVP (lo único en alcance)
- Pantalla única: sidebar + editor.
- Rich text con flutter_quill: bold, italic, headings, listas.
- Bloques de código con selector de lenguaje + syntax highlighting.
- CRUD, autosave, tema dark/light.
- Sin backend, auth, cloud, login ni colaboración.
- Modularización models/screens/widgets/services; clase tipada;
  StatefulWidget/setState; ListView.builder; feedback visual.

## Estado actual (validado ejecutablemente para Web; Android pendiente de SDK/build)
```
lib/
├── main.dart                         # init Hive + MaterialApp (light/dark, delegates Quill)
├── models/
│   ├── note.dart                     # Note: delta + plainText + codeSnippets + toMap/fromMap
│   └── code_snippet.dart             # CodeSnippet tipado (id, language, code, toMap/fromMap)
├── services/
│   └── note_storage_service.dart     # Hive (init/load/upsert/delete) por Map JSON
├── screens/
│   └── notes_screen.dart             # Estado dueño: CRUD honesto + autosave + tema
└── widgets/
    ├── notes_sidebar.dart            # ListView.builder + crear + borrar
    ├── note_editor_panel.dart        # Quill + snippets + autosave honesto (debounce)
    ├── code_snippet_editor_card.dart # selector lenguaje + editor + preview resaltada
    └── empty_note_state.dart         # estado vacío
```

### Scaffold / plataforma presente
- `web/` y `android/` generados con `flutter create . --platforms=web,android`.
- `test/` presente con smoke test ajustado a `TintaApp`.
- `.metadata` y `pubspec.lock` presentes tras la generación del scaffold.

### Dependencias
`flutter_quill ^11.0.0`, `hive ^2.2.3`, `hive_flutter ^1.1.0`,
`flutter_localizations` (sdk), `flutter_highlight ^0.7.0`.
**Sin** `build_runner`/`hive_generator`. **Sin** `flutter_quill_extensions`.

### Verificación real ejecutada
- `flutter --version` → Flutter 3.44.0
- `dart --version` → Dart 3.12.0
- `flutter create . --platforms=web,android` → OK
- `flutter pub get` → OK
- `dart format lib` → OK
- `flutter analyze` → OK, después de corregir `test/widget_test.dart`
- `flutter test` → OK
- `flutter build web` → OK
- `flutter build apk --debug` → no ejecutado: falta Android SDK

## Formato EXACTO de persistencia
- Motor: **Hive** vía `hive_flutter` (`Hive.initFlutter()` + `openBox('notes')`).
- Box: `notes`. Clave: `Note.id` (String). Valor: `Map<String, dynamic>`:
  ```json
  {
    "id": "note_<seq>_<microseconds>",
    "title": "string",
    "quillDeltaJson": "[{...ops Quill Delta...}]",
    "plainTextContent": "string (caché para preview)",
    "codeSnippets": [
      { "id": "snip_...", "language": "dart", "code": "string" }
    ],
    "createdAt": "ISO-8601",
    "updatedAt": "ISO-8601"
  }
  ```
- Delta vacío canónico: `Note.emptyDelta` = `[{"insert":"\n"}]`.
- `Note.fromMap` tolera notas antiguas: sin `codeSnippets` → lista vacía.
- Lenguajes soportados (selector): `dart`, `javascript`, `python`, `html`,
  `css`, `json`, `plaintext` (label humano "texto plano"). Datos antiguos con
  `plain` se migran a `plaintext` en `CodeSnippet.fromMap`.

## Convenciones a respetar
- `main.dart` mínimo: solo init + MaterialApp + ThemeMode.
- CRUD dentro de `setState()` de `NotesScreen` + persistencia por el servicio.
- **Autosave sin pérdida:** el debounce vive en `NotesScreen`, no en
  el editor. El panel emite `onChanged(noteId, title, delta, plainText,
  snippets)` y la pantalla vuelca el snapshot a `_notes` INMEDIATAMENTE
  (setState); el debounce sólo difiere el write a Hive. Por eso navegar/destruir
  el panel no pierde datos.
- **Identidad por `noteId`:** todo guardado se localiza por id, nunca por la
  selección actual. Timers (`_saveTimers`), estado (`_saveStatus`) y revisión
  (`_revisions`) son mapas por `noteId`.
- **Anti-carrera (Fase 4.1):** cada edición incrementa `_revisions[noteId]`. Tanto
  `_flush()` como `_persistNow()` sólo marcan "Guardado" si su revisión sigue
  vigente. Importante: un **error** de una revisión vieja **no** tapa una edición
  nueva pendiente — en ese caso el estado queda en "Guardando", no en "Error".
- **Serialización por `noteId` (cola):** `_writeChains` + `_enqueue` encolan
  upserts/delete del mismo id; nunca corren en paralelo ni fuera de orden. La
  cadena se recupera de errores (un delete corre aunque un save previo falle). La
  limpieza de la cadena maneja éxito y error sin dejar un future auxiliar con
  error sin manejar; el error original se propaga por el future retornado.
- **Delete anti-resurrección + sin pérdida (Fase 4.1):** primero se chequea
  `storage.isReady` **antes** de cancelar el timer de autosave; sin storage se
  avisa y se retorna sin cancelar (el autosave puede cerrar en `memoryOnly`). Con
  storage listo: se cancela el timer, se marca `deleting` (bloquea el editor con
  `_DeletingNoteState`) e `invalidated` (bloquea flushes), y el `deleteNote` se
  ENCOLA detrás de upserts en vuelo; sólo tras éxito se remueve de la UI. Si el
  delete **falla**, la nota se rehabilita y se vuelve a persistir su snapshot
  actual con `await _flush(id)` (no se pierden los últimos cambios que estaban en
  memoria).
- **`_persistNow` (create) honesto:** captura `revisionAtSend`; tras el upsert
  inicial sólo marca `saved` si la revisión sigue vigente; si el usuario ya
  escribió, queda `saving` (nunca `saved` sobre contenido aún no persistido).
- Estado de guardado honesto: `persisted→Guardado`, `memoryOnly→Sólo en memoria`,
  `failed→Error`. Nunca "Guardado" sin persistencia confirmada.
- `ValueKey(note.id)` en el editor; `ValueKey(snippet.id)` en cada tarjeta.
- Rich text serializado como Quill Delta JSON; snippets aparte en `codeSnippets`.
- Toolbar Quill reducida al spec: SÓLO bold, italic, headers, listas (bullet/
  number), undo, redo, clear format. Todo lo demás apagado explícitamente.
- Code block nativo de Quill APAGADO: los bloques de código son `CodeSnippet`.
- Texto plano: valor persistido `plaintext` (no `plain`); label humano "texto
  plano"; `fromMap` migra `plain`→`plaintext`.

## Estado de verificación
- **Web verificada ejecutablemente** con `flutter analyze`, `flutter test` y
  `flutter build web`.
- **Android pendiente** de SDK/build real (`flutter build apk --debug` no
  ejecutado por falta de Android SDK).
- El scaffold de plataforma ya existe (`web/`, `android/`, `test/`, `.metadata`,
  `pubspec.lock`).

## Fuera de alcance (NO implementar — retirado del plan)
- ❌ Custom embeds / imágenes / checklists avanzadas.
- ❌ Búsqueda.
- ❌ `flutter_quill_extensions`.
- ❌ Persistencia del tema u otros settings.
- ❌ Backend / auth / cloud / colaboración.

## Único pendiente posterior al MVP
- Android sigue pendiente de SDK/build real.
- Antes de cualquier extensión: mantener el alcance del MVP y no agregar
  backend/auth/cloud/features extra.
