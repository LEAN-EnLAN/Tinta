# PHASE_REPORT.md — Tinta · Fase 3.3 (parche async de honestidad)

> Parche mínimo sobre Fase 3.2: corrige dos fallas asíncronas remanentes
> (`_enqueue` con error auxiliar no manejado; `_persistNow` marcando "Guardado"
> ante edición posterior). **No** es un "MVP ejecutable": nada fue compilado ni
> analizado (sin SDK). No se creó `ExplicadoParaTontos.md`.

## 0. Fase 3.3 — qué cambió respecto de 3.2

La Fase 3.2 **sí** resolvió la migración `plain→plaintext`, la cola serial
(`_writeChains`/`_enqueue`) y el delete encolado/bloqueante. Pero dejó dos
ajustes asíncronos:

### BUG A — `whenComplete()` ignorado podía soltar un error auxiliar (`_enqueue`)
- **Antes:** `next.whenComplete(cleanup)` devolvía un future que, si `next`
  fallaba, reenviaba ese error; al estar ignorado quedaba como error asíncrono
  no manejado (aunque el caller capturara el error de `await _enqueue`).
- **Ahora:** se eliminó `whenComplete`. La limpieza usa
  `next.then<void>((_) => cleanup(), onError: (_, __) => cleanup())`: cubre éxito
  y error, **no relanza**, por lo que el future auxiliar siempre completa OK. El
  error original sigue propagándose por `next` (lo retornado), que el caller
  captura con su `try/await` para mostrar "Error al guardar". El fallo de storage
  **no** se oculta; sólo se evita el error duplicado/no manejado.

### BUG B — `_persistNow()` marcaba `saved` sobre una edición pendiente
- **Antes:** tras el upsert inicial de una nota recién creada, marcaba
  `SaveStatus.saved` sin verificar si el usuario ya había escrito (dejando un
  save más nuevo en debounce).
- **Ahora:** captura `revisionAtSend` antes de encolar y aplica la misma
  honestidad que `_flush`:
  - `saved` sólo si `revisionAtSend == _revisions[noteId]` actual y el id no está
    `invalidated`/`deleting`;
  - si hubo edición posterior → `saving` (nunca `saved`);
  - en fallo → `error` sólo si la revisión sigue vigente; si ya hay edición
    posterior pendiente, se mantiene `saving` para no afirmar engañosamente que
    el contenido nuevo está a salvo. (Decisión documentada: priorizar la señal
    "aún no guardado" sobre un "error" de una revisión ya superada.)

---

> (Histórico) **Fase 3.2 (corrección final)** — Cierra dos inconsistencias reales.

## 1. Entorno (preflight)

| Ítem | Resultado |
|---|---|
| Proyecto fuente (`pubspec.yaml` + `lib/`) | ✅ presente |
| `flutter` / `dart` | ❌ no instalados (`command not found`) |
| `git` | ✅ 2.47.3 |

**Clasificación:** fuentes presentes, **sin Flutter SDK** → se editó; toda
compilación/análisis/build queda **NOT_VERIFIED_NO_SDK**. No se instaló nada ni
se generó scaffold de plataforma (`web/` sigue ausente → `MISSING_PLATFORM_SCAFFOLD`).

## 2. Admisiones de honestidad sobre Fase 3.1
- **Migración `plain→plaintext` documentada pero AUSENTE en código.** En 3.1,
  `CodeSnippet.fromMap` leía `rawLang` y validaba contra `supportedLanguages`
  (que ya no contenía `plain`), de modo que un snippet persistido con `plain`
  **caía al fallback `dart`**, no a `plaintext`. La migración era ilusoria.
- **La invalidación NO serializaba writes en vuelo.** En 3.1, `_invalidated`
  bloqueaba *flushes nuevos*, pero un `upsertNote` ya iniciado y el
  `deleteNote` posterior podían solaparse: no había orden garantizado entre la
  escritura en vuelo y el borrado del mismo id.

## 3. BUG 1 — migración real de texto plano (`lib/models/code_snippet.dart`)
`fromMap` ahora normaliza **antes** de validar:
```
final rawLang = (map['language'] as String?) ?? defaultLanguage;
final normalized = rawLang == 'plain' ? 'plaintext' : rawLang;   // migración real
final lang = supportedLanguages.contains(normalized) ? normalized : defaultLanguage;
```
- `plain` → `plaintext` (no usa el fallback `dart`).
- `defaultLanguage` queda sólo para valores desconocidos distintos de la migración.
- UI: sigue mostrando "texto plano" (`labelFor`) y persiste `plaintext`.
- `PROJECT_CONTEXT.md`: la lista de lenguajes ahora dice `plaintext` (no `plain`).

## 4. BUG 2 — writes y delete serializados por `noteId` (`lib/screens/notes_screen.dart`)

Solución mínima: **cola de operaciones de storage por `noteId`**.

- `Map<String, Future<void>> _writeChains` — una cadena por id.
- `_enqueue(noteId, op)`: encola `op` detrás de la operación previa del mismo id
  (`prev.then((_) => op(), onError: (_) => op())`). La cadena **se recupera de
  errores**: si un save previo falló, igual corre la siguiente operación (p. ej.
  un delete posterior todavía se ejecuta). Devuelve el future de `op` para que el
  llamador lo await-ee y conozca su resultado real.
- **Save (`_flush`/`_persistNow`):**
  1. captura un **snapshot inmutable** con `note.copyWith(codeSnippets: copia profunda)`;
  2. encola `storage.upsertNote(snapshot)` por `noteId`;
  3. marca `SaveStatus.saved` sólo si la revisión guardada sigue vigente y el id
     no está `deleting`/`invalidated` (sin "Guardado" antes del storage real).
- **Delete (`_deleteNote`):**
  1. cancela el timer pendiente del id;
  2. marca el id `deleting` (bloquea el editor) e `invalidated` (bloquea flushes)
     **antes** de aceptar más cambios;
  3. encola `storage.deleteNote(id)` **detrás** de cualquier upsert en vuelo del
     mismo id (serialización vía `_enqueue`);
  4. sólo tras delete exitoso remueve la nota de la UI;
  5. si falla, quita `deleting`/`invalidated`, conserva la nota y muestra SnackBar.
- **Editor protegido:** mientras el id está `deleting`, `build` muestra
  `_DeletingNoteState` ("Borrando nota…") en lugar del panel, de modo que no se
  ignora silenciosamente texto escrito sobre una nota que está por borrarse.
- `_onEditorChanged` y `_flush` abortan si el id está `invalidated` o `deleting`.

## 5. Lo que NO se rompió (preservado)
- Snapshot inmediato con `noteId` al editar; cambiar de nota no pierde datos.
- Toolbar recortada al spec (bold, italic, headers, listas, undo/redo/clear).
- `CodeSnippet`, dropdown y preview con highlighting intactos.
- Sin imágenes, embeds, búsqueda, auth, cloud ni `flutter_quill_extensions`.

## 6. Verificación estática (ejecutada, sin SDK)
| Evidencia | Resultado |
|---|---|
| Línea que normaliza `rawLang == 'plain'` → `plaintext` | `code_snippet.dart:62` ✅ |
| `PROJECT_CONTEXT.md` ya no enumera `plain` como soportado | usa `plaintext` ✅ |
| Cola/chain por `noteId` | `_writeChains` + `_enqueue` ✅ |
| Snapshot copiado antes del upsert | `note.copyWith(... copia snippets)` en `_flush`/`_persistNow` ✅ |
| Delete encolado detrás de writes previos | `_enqueue(id, () => deleteNote(id))` ✅ |
| Editor bloqueado durante delete pendiente | `_deleting` + `_DeletingNoteState` ✅ |
| Ningún control toolbar fuera de spec en `true` | grep → 0 ✅ |
| Features prohibidas | grep → 0 ✅ |

## 7. Verificación ejecutable
| Comando | Estado |
|---|---|
| `flutter pub get` | **NOT_VERIFIED_NO_SDK** |
| `dart format lib` | **NOT_VERIFIED_NO_SDK** (código pre-formateado) |
| `flutter analyze` | **NOT_VERIFIED_NO_SDK** |
| `flutter test` | **NOT_VERIFIED_NO_SDK** |
| `flutter build web` | **NOT_VERIFIED_NO_SDK** + **MISSING_PLATFORM_SCAFFOLD** |

## 8. Archivos modificados
| Archivo | Cambio |
|---|---|
| `lib/models/code_snippet.dart` | `fromMap` migra realmente `plain`→`plaintext` antes de validar |
| `lib/screens/notes_screen.dart` | Cola `_writeChains`/`_enqueue` por id; snapshot inmutable; delete encolado; `_deleting` + editor bloqueado (`_DeletingNoteState`) |
| `PROJECT_CONTEXT.md` | Lenguajes soportados con `plaintext`; convención de cola serializada |

## 9. Afirmaciones NO verificadas (explícito)
- Compilación, `flutter analyze`, `flutter build web`: **no ejecutados** (sin SDK).
- Resolución real de `flutter_quill ^11.0.0`, `flutter_highlight ^0.7.0`,
  `hive`/`hive_flutter`: **no verificada**.
- Comportamiento runtime de la cola/anti-carrera/editor bloqueado: razonado por
  inspección, **no** ejercitado en ejecución.

## 10. Fuera de alcance (respetado)
Sin imágenes, embeds, checklists, búsqueda, cloud, auth, colaboración, export ni
persistencia de settings. **No** se creó `ExplicadoParaTontos.md`.

---

## 11. Verificación estática Fase 3.3 (ejecutada, sin SDK)

| Evidencia | Resultado |
|---|---|
| No queda `.whenComplete(` ignorado en `_enqueue()` | sólo aparece en un comentario explicativo; 0 en código ✅ |
| `_enqueue()` limpia la cadena en éxito Y error y retorna `next` | `next.then((_)=>cleanup(), onError:(_,__)=>cleanup())` + `return next` ✅ |
| `_persistNow()` captura revisión y no muestra `saved` si hay revisión posterior | `revisionAtSend` + `stillCurrent ? saved : saving` ✅ |
| `plain → plaintext` real | `code_snippet.dart:62` ✅ |
| Cola por `noteId` | `_writeChains` + `_enqueue` ✅ |
| Delete encolado | `_enqueue(id, () => storage.deleteNote(id))` ✅ |
| Toolbar mínima | grep de controles extra en `true` → 0 ✅ |
| Sin scope extra | grep features prohibidas → 0 ✅ |

### Verificación ejecutable (sin cambios)
`flutter pub get` / `dart format` / `flutter analyze` / `flutter test` /
`flutter build web` → **NOT_VERIFIED_NO_SDK** (+ `flutter build web`
**MISSING_PLATFORM_SCAFFOLD**: no existe `web/`).

### Afirmaciones NO verificadas (explícito)
- Compilación / análisis / build: **no ejecutados** (sin SDK).
- Resolución de dependencias: **no verificada**.
- Comportamiento runtime de `_enqueue`/`_persistNow`: razonado por inspección,
  **no** ejercitado en ejecución.

> **Fase 3.3 completada. Detenido aquí. No se creó `ExplicadoParaTontos.md`.**

---

## 12. Fase 4.1 — bugs detectados durante auditoría documental y corregidos

> Tras crear la documentación (Fase 4), una auditoría posterior encontró **dos
> bugs reales** en `lib/screens/notes_screen.dart`. Se corrigieron sin agregar
> features ni reescribir la app. Sigue **sin compilar**: **NOT_VERIFIED_NO_SDK** y
> **MISSING_PLATFORM_SCAFFOLD** (no existe `web/`).

### BUG 1 — `_flush()` no era tan honesto como `_persistNow()`
- **Archivo/método:** `lib/screens/notes_screen.dart` → `_flush()`.
- **Problema:** ante un upsert fallido, ponía `SaveStatus.error` aunque la revisión
  persistida ya no fuera la actual (había una edición posterior pendiente). La UI
  mostraba "Error al guardar" tapando una edición B que todavía no había intentado
  su propia persistencia.
- **Corrección:** el bloque final respeta `stillCurrent`, igual que `_persistNow()`:
  ```dart
  if (outcome == SaveOutcome.failed) {
    _saveStatus[noteId] = stillCurrent ? SaveStatus.error : SaveStatus.saving;
  } else if (stillCurrent) {
    _saveStatus[noteId] = SaveStatus.saved;
  } else {
    _saveStatus[noteId] = SaveStatus.saving;
  }
  ```
  - Error de la revisión actual → `error`.
  - Error de una revisión vieja con edición nueva pendiente → `saving`.
  - Éxito de la revisión actual → `saved`; éxito de una vieja → `saving`.

### BUG 2 — un delete fallido cancelaba para siempre el autosave pendiente
- **Archivo/método:** `lib/screens/notes_screen.dart` → `_deleteNote()`.
- **Problema:** (a) cancelaba `_saveTimers[id]` **antes** de chequear si el storage
  estaba listo; (b) si el delete fallaba, rehabilitaba la nota pero **no** volvía a
  guardar el snapshot pendiente, por lo que los últimos cambios quedaban sólo en
  memoria y podían perderse al recargar.
- **Corrección:**
  1. El check `if (!widget.storage.isReady)` ocurre **antes** de cancelar el timer;
     sin storage, muestra el SnackBar y retorna **sin** cancelar (el autosave puede
     completar honestamente en `memoryOnly`).
  2. Con storage listo: cancela el timer, marca `deleting`/`invalidated` y encola el
     delete detrás de operaciones previas (serialización intacta).
  3. Si el delete **falla**: retira `deleting`/`invalidated`, conserva la nota,
     muestra mensaje claro y ejecuta `await _flush(id)` (re-save por la cola
     existente). Si el re-save también falla, queda visible `SaveStatus.error`.

### Verificación estática Fase 4.1 (sin SDK)
| Evidencia | Resultado |
|---|---|
| `_flush()` usa `stillCurrent ? SaveStatus.error : SaveStatus.saving` | ✅ |
| `!widget.storage.isReady` se evalúa **antes** de `_saveTimers.remove(id)?.cancel()` | ✅ |
| Delete fallido rehabilita la nota y hace `await _flush(id)` | ✅ |
| `plain → plaintext`, `_writeChains`, `_enqueue` sin `whenComplete` operativo, `_persistNow` honesto, toolbar mínima, snippets+highlighting | intactos ✅ |
| Sin scope extra | ✅ |

### Verificación ejecutable (sin cambios)
`flutter pub get` / `dart format` / `flutter analyze` / `flutter test` /
`flutter build web` → **NOT_VERIFIED_NO_SDK** (+ `flutter build web`
**MISSING_PLATFORM_SCAFFOLD**).

> **Fase 4.1 completada. Detenido aquí.**

## 13. Validación ejecutable en entorno Flutter real

> Esta sección registra la validación ejecutable real obtenida después de crear
> el scaffold de plataformas y corregir el test generado por Flutter.

| Comando | Resultado |
|---|---|
| `flutter --version` | PASSED — Flutter 3.44.0 |
| `dart --version` | PASSED — Dart 3.12.0 |
| `flutter create . --platforms=web,android` | PASSED |
| `flutter pub get` | PASSED |
| `dart format lib` | PASSED |
| `flutter analyze` | PASSED después de corregir `test/widget_test.dart` |
| `flutter test` | PASSED |
| `flutter build web` | PASSED |
| `flutter build apk --debug` | NOT RUN — Android SDK ausente |

### Nota de corrección puntual
- El primer fallo real de análisis vino del test generado por Flutter:
  `test/widget_test.dart` intentaba instanciar `MyApp`, pero el proyecto expone
  `TintaApp`.
- Se corrigió el smoke test para bootear `TintaApp` con `NoteStorageService()`.
- Después de ese ajuste, `flutter analyze`, `flutter test` y `flutter build web`
  pasaron sin errores.

### Estado final
- **Web:** verificada ejecutablemente.
- **Android:** scaffold generado, pero pendiente de SDK y build real.
