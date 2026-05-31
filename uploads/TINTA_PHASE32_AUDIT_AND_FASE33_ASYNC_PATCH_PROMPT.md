# Tinta — Auditoría Fase 3.2 y Prompt mínimo Fase 3.3

**Entrada auditada:** `workspace-019e7815-29b5-7c94-bb48-1c242d1117b7.zip`  
**Dictamen:** la implementación está muy cerca, pero **todavía no pasar a `ExplicadoParaTontos.md`**. La migración y la cola principal sí existen; quedan dos fallas asíncronas pequeñas que afectan la honestidad del autosave y el manejo de error.

---

## 1. Qué sí quedó probado por inspección estática

| Control pedido en Fase 3.2 | Evidencia observada en código | Estado |
|---|---|---|
| `plain → plaintext` real | `lib/models/code_snippet.dart`: normaliza `rawLang == 'plain' ? 'plaintext' : rawLang` antes de validar | `STATIC_CHECKED` |
| Docs de lenguajes | `PROJECT_CONTEXT.md` enumera `plaintext` y explica la migración | `STATIC_CHECKED` |
| Autosave por `noteId` | `NotesScreen._onEditorChanged(...)` recibe `noteId`, actualiza `_notes` inmediatamente y agenda timer por id | `STATIC_CHECKED` |
| Snapshot inmutable | `_flush()` y `_persistNow()` usan `note.copyWith(codeSnippets: ...copyWith())` | `STATIC_CHECKED` |
| Cola serial | `_writeChains` + `_enqueue(noteId, op)` serializan operaciones por id | `STATIC_CHECKED` |
| Delete en cola | `_deleteNote()` cancela timer, bloquea editor y hace `_enqueue(id, () => storage.deleteNote(id))` | `STATIC_CHECKED` |
| Toolbar mínima | En `note_editor_panel.dart` los controles extra están en `false` | `STATIC_CHECKED` |
| Build/analyze | El ZIP sigue sin SDK ni scaffold de plataforma | `NOT_VERIFIED_NO_SDK` / `MISSING_PLATFORM_SCAFFOLD` |

---

## 2. Fallos restantes

## HIGH — La limpieza de `_writeChains` crea un Future de error no manejado

### Código actual

En `lib/screens/notes_screen.dart`, `_enqueue()` hace:

```dart
final next = prev.then((_) => op(), onError: (_) => op());
_writeChains[noteId] = next;
next.whenComplete(() {
  if (identical(_writeChains[noteId], next)) {
    _writeChains.remove(noteId);
  }
});
return next;
```

### Problema

`whenComplete()` crea y devuelve otro `Future`. Si `next` termina con error, el future devuelto por `whenComplete()` también termina con ese error. Como ese future se ignora, puede aparecer un error asíncrono no manejado aunque el caller capture correctamente el error del `await _enqueue(...)`.

El camino de error es parte del diseño de la app: Hive puede fallar y la UI intenta mostrar `Error al guardar`. No corresponde dejar un segundo error suelto.

### Arreglo mínimo esperado

Reemplazar la limpieza por una rama que maneje éxito y error sin relanzar el error en el future auxiliar:

```dart
Future<void> _enqueue(String noteId, Future<void> Function() op) {
  final previous = _writeChains[noteId] ?? Future<void>.value();
  final next = previous.then<void>(
    (_) => op(),
    onError: (Object _, StackTrace __) => op(),
  );
  _writeChains[noteId] = next;

  next.then<void>(
    (_) {
      if (identical(_writeChains[noteId], next)) {
        _writeChains.remove(noteId);
      }
    },
    onError: (Object _, StackTrace __) {
      if (identical(_writeChains[noteId], next)) {
        _writeChains.remove(noteId);
      }
      // El caller de `_enqueue` recibe/captura el error original.
      // Esta rama sólo evita crear un Future auxiliar con error sin manejar.
    },
  );

  return next;
}
```

El agente puede aplicar una forma equivalente, pero debe demostrar que no deja un `whenComplete()` ignorado propagando error.

---

## HIGH — Crear nota puede mostrar “Guardado” sobre una edición todavía pendiente

### Código actual

`_createNote()` inserta y selecciona la nota, luego espera:

```dart
final outcome = await _persistNow(note.id);
```

Mientras ese primer write está en curso, el editor ya está visible. El usuario puede escribir; `_onEditorChanged()` incrementa `_revisions[noteId]` y deja un save más nuevo en debounce.

Pero `_persistNow()` actualmente, al completar el snapshot inicial, hace:

```dart
setState(() => _saveStatus[noteId] = SaveStatus.saved);
```

sin verificar si hubo una edición posterior.

### Fallo posible

1. Crear nota.
2. Empezar a escribir inmediatamente.
3. Termina el `upsert` inicial de la nota vacía.
4. La UI muestra **Guardado**, aunque el texto nuevo aún no fue persistido.

### Arreglo mínimo esperado

`_persistNow()` debe capturar la revisión del snapshot enviado y aplicar la misma honestidad de `_flush()`:

```dart
final revisionAtSend = _revisions[noteId] ?? 0;
// capturar snapshot y await _enqueue(...)

if (mounted &&
    !_invalidated.contains(noteId) &&
    !_deleting.contains(noteId)) {
  final stillCurrent = revisionAtSend == (_revisions[noteId] ?? 0);
  setState(() {
    _saveStatus[noteId] =
        stillCurrent ? SaveStatus.saved : SaveStatus.saving;
  });
}
```

Si el write falla, mostrar `error` sólo de forma coherente con la revisión actual; si ya hay una edición posterior pendiente, conservar al menos la señal de que el contenido actual aún no está guardado.

---

# PROMPT PARA PEGAR EN ARENA — Fase 3.3, parche mínimo de honestidad async

```text
MISIÓN
Corregí solamente dos fallas asíncronas remanentes en Tinta Fase 3.2. No agregues funcionalidades, no cambies la arquitectura ya lograda y NO crees `ExplicadoParaTontos.md` todavía.

ENTORNO
- Ejecutá preflight.
- Si no hay Flutter SDK, editá sólo fuentes/reportes y mantené `NOT_VERIFIED_NO_SDK`.
- No instales toolchains, SDKs ni generes plataformas.

PRE-FLIGHT
pwd
ls -la
find . -maxdepth 5 -type f | sed 's#^./##' | sort | head -400
sed -n '1,260p' pubspec.yaml 2>/dev/null || true
find lib -maxdepth 6 -type f -print 2>/dev/null | sort || true
sed -n '1,420p' PHASE_REPORT.md 2>/dev/null || true
sed -n '1,360p' PROJECT_CONTEXT.md 2>/dev/null || true
flutter --version || true
dart --version || true
git --version || true

PRESERVAR — YA ESTÁ BIEN
- `CodeSnippet.fromMap()` migra realmente `plain` a `plaintext`.
- `NotesScreen` recibe snapshots inmediatos por `noteId`.
- `_writeChains`/`_enqueue` serializan upserts/delete por id.
- El editor se bloquea durante delete.
- Toolbar reducida al spec.
- Sin features extra.

BUG A — `whenComplete()` ignorado puede duplicar/soltar el error
Archivo: `lib/screens/notes_screen.dart`, método `_enqueue()`.

Problema:
- `next.whenComplete(...)` devuelve un Future.
- Si `next` falla, ese Future auxiliar también puede fallar y está ignorado.
- La UI pretende capturar el fallo en `_flush()`/`_deleteNote()`, pero queda una ruta de error asíncrono no manejado.

Corrección obligatoria:
- Eliminar el `whenComplete()` ignorado.
- Limpiar `_writeChains[noteId]` con un handler que cubra éxito y error sin relanzar en un future auxiliar sin manejar.
- El Future que retorna `_enqueue()` debe seguir propagando el error original al caller para que la UI muestre error.
- No escondas el fallo de storage: sólo evitá el error duplicado/no manejado de la limpieza.

Ejemplo aceptable:
  final next = previous.then<void>(
    (_) => op(),
    onError: (Object _, StackTrace __) => op(),
  );
  _writeChains[noteId] = next;
  next.then<void>(
    (_) {
      if (identical(_writeChains[noteId], next)) {
        _writeChains.remove(noteId);
      }
    },
    onError: (Object _, StackTrace __) {
      if (identical(_writeChains[noteId], next)) {
        _writeChains.remove(noteId);
      }
    },
  );
  return next;

BUG B — `_persistNow()` marca `saved` aunque exista una edición más nueva pendiente
Archivo: `lib/screens/notes_screen.dart`, método `_persistNow()` usado por `_createNote()`.

Escenario a impedir:
- Crear nota inicia persistencia del snapshot inicial.
- Usuario escribe antes de que termine ese write.
- El write inicial termina y hoy marca `SaveStatus.saved`, aunque el texto nuevo espera el debounce.

Corrección obligatoria:
- Capturar `revisionAtSend` antes de encolar el snapshot inicial.
- Tras éxito, marcar `saved` sólo si la revisión sigue siendo la misma y la nota no está invalidated/deleting.
- Si hubo cambios posteriores, mantener `saving`, nunca `saved`.
- En fallo, no sobrescribir engañosamente el estado de una edición posterior; documentá la decisión adoptada.

REPORTES
Actualizar `PHASE_REPORT.md` y `PROJECT_CONTEXT.md`:
- registrar que Fase 3.2 sí resolvió migración/cola/delete, pero dejó estos dos ajustes asíncronos;
- describir la corrección real de `_enqueue()` y `_persistNow()`;
- corregir encabezados que todavía dicen “Fase 3.1” cuando ya se está en Fase 3.3;
- mantener `NOT_VERIFIED_NO_SDK` / `MISSING_PLATFORM_SCAFFOLD`;
- no declarar funcionamiento ejecutable.

VERIFICACIÓN ESTÁTICA SIN SDK
Reportar evidencia de:
- no queda `.whenComplete(` ignorado en `_enqueue()`;
- `_enqueue()` limpia la cadena tanto en éxito como en error y retorna `next`;
- `_persistNow()` captura una revisión y no muestra `saved` si existe una revisión posterior;
- siguen presentes `plain -> plaintext`, cola por `noteId`, delete encolado y toolbar mínima;
- no hay scope extra.

VERIFICACIÓN EJECUTABLE SÓLO SI YA EXISTE SDK Y SCAFFOLD
flutter pub get
dart format lib
flutter analyze
flutter test 2>/dev/null || true
flutter build web

SALIDAS
- Código corregido.
- `PHASE_REPORT.md` actualizado.
- `PROJECT_CONTEXT.md` actualizado.
- NO crear `ExplicadoParaTontos.md`.

DETENETE al terminar.
```

---

## Condición final para autorizar Fase 4

Tras este parche, basta auditar que:

1. `_enqueue()` no genera un future de error auxiliar abandonado.
2. `_persistNow()` no afirma “Guardado” ante edición posterior.
3. No se rompió la migración, serialización de cola, delete bloqueado ni toolbar.
4. El reporte sigue admitiendo que build/analyze no se ejecutaron sin SDK.

Recién ahí corresponde redactar `ExplicadoParaTontos.md` basándose en el código real.
