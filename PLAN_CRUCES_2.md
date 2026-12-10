# PLAN — Cruces 2.0 (CastaSoft)

> Documento de análisis y diseño. **No se ha modificado ningún `.dart`.**
> Archivos revisados: `cruce_modelo`, `gallo_modelo`, `cruces_proveedor`, `gallos_proveedor`,
> `pantalla_lista_cruces`, `pantalla_formulario_cruce`, `pantalla_detalle_cruce`, `pantalla_detalle_gallo`.
> Para validar riesgos también se consultaron (solo lectura) `servicio_firestore.dart`, `deduplicacion.dart`,
> los usos de `cargarCruces` y las pruebas en `test/reglas_negocio_test.dart`.

---

## 1. Opinión sobre la arquitectura propuesta

**En general, es sólida y encaja con el código real.** Puntos concretos:

| Propuesta | Veredicto | Comentario |
|---|---|---|
| Selector modal con búsqueda en RAM | ✅ Correcto | Con 30-80 ejemplares no hace falta red ni paginación. `GallosProveedor` ya tiene todo en RAM (`gallos`, `obtenerGalloPorId` O(1)). |
| Cruce con dos momentos (postura → camada completada) | ✅ Correcto | Hoy el formulario mezcla ambos: un solo campo "Fecha del Cruce / Nacimiento" y "Pollitos Nacidos *" obligatorio. Es imposible registrar un encaste sin camada. |
| Historial reproductivo calculado, sin campos en `Gallo` | ✅ Muy buena decisión | Los cruces ya guardan `padreId`/`madreId`; duplicarlo en `Gallo` crearía dos fuentes de verdad (y `Deduplicacion` ya re-vincula ids en ambos lados: más duplicación = más superficie de bug). |
| Cambio automático de etapa Postura ↔ Madrilla | ⚠️ Correcto en idea, riesgoso en detalle | Es una **escritura sobre otra colección** (`gallos`). Ver sección 2.B. |

**Decisión de diseño clave (la más importante):** el estado del cruce debe ser un campo **opcional con valor por defecto
"completada"** al leer. Así todo cruce histórico (sin el campo) se interpreta automáticamente como camada completada,
sin migración y sin errores.

```dart
enum EstadoCruce { enPostura, completada }
// fromMap: estado ausente / desconocido  ->  EstadoCruce.completada   (retrocompatible)
// toMap:   'estado': 'en_postura' | 'completada'
```

**No inferir el estado a partir de los datos** (p. ej. "si `cantidadPollitos == 0` es postura): un cruce viejo con 0 nacidos
(camada perdida) quedaría mal clasificado. El default explícito es más seguro.

### Modelo propuesto (solo campos nuevos, todos opcionales / con default)

| Campo | Tipo | Default al leer | Nota |
|---|---|---|---|
| `estado` | `EstadoCruce` | `completada` | Clave de retrocompatibilidad |
| `huevosIncubados` | `int?` | `null` | Opcional en postura; informativo en completada |
| `fechaNacimiento` | `DateTime?` | `null` | Solo se llena al completar. `fechaCruce` pasa a significar siempre "pisada/encaste" |
| `etapaPreviaMadre` | `String?` | `null` | Para restaurar la etapa real (ver 2.B-4). Si es `null` se usa `Madrilla`, como pediste |

Getters derivados (no persistidos): `fechaEclosionEstimada = fechaCruce + 21 días` (si `enPostura`),
`diasRestantes`, `esCamadaCompleta`. `pollitosVivos` hoy se persiste pero es derivable (`cantidadPollitos - pollitosMuertos`):
se mantiene persistido por compatibilidad, pero en la UI se calcula.

---

## 2. Bugs, conflictos de estado y riesgos de retrocompatibilidad detectados

### A. Bugs / deuda en el código actual (independientes del plan, pero lo afectan)

1. **`pantalla_detalle_cruce.dart:169` — texto duplicado:** `'Pata ${cruce.pataMarca}'`. Las opciones actuales ya incluyen
   la palabra ("Pata Derecha", "Ambas Patas", "Ala Derecha"…), así que se muestra *"Pata Pata Derecha"*, *"Pata Ala Izquierda"*,
   *"Pata Placa / Cuello"*. Solo los datos muy viejos ("Izquierda") se ven bien. Corregir mostrando `pataMarca` tal cual
   (y normalizar `'Izquierda'`/`'Derecha'` como ya hace el formulario).
2. **`showDatePicker` con `firstDate: DateTime(2020)`** (`pantalla_formulario_cruce.dart:380`): si se edita un cruce con
   `fechaCruce` anterior a 2020, `initialDate < firstDate` lanza un assert/crash al tocar el campo. Y `lastDate: DateTime.now()`
   impide programar nada futuro (correcto para pisada, pero no para "eclosión estimada"). Hay que calcular `firstDate = min(2020, fecha actual del cruce)`.
3. **`cargarCruces` usa `orderBy('fechaCruce')` en la consulta de Firestore:** Firestore **excluye silenciosamente** los documentos
   que no tienen ese campo. Un cruce antiguo sin `fechaCruce` nunca aparecería (y `fromMap` lo reemplazaría por `DateTime.now()`,
   lo cual también es engañoso: un cruce sin fecha "ocurre hoy"). La lista ya reordena en RAM
   (`pantalla_lista_cruces.dart:106`), así que se puede quitar el `orderBy` (además elimina la necesidad del índice compuesto
   `userId + fechaCruce`).
4. **`CruceModelo.fromMap` — ids vacíos:** `padreId`/`madreId` ausentes → `''`. `validar()` (llamado en **toda** escritura vía
   `_prepararParaEscritura`) rechaza ids vacíos con "Selecciona Padre y Madre". Hoy el usuario puede corregirlo en el formulario,
   pero con Cruces 2.0 una operación automática (p. ej. completar camada desde el detalle) **no debe fallar** por un dato histórico
   que no tocó. Ver regla en la sección 4.
5. **`Gallo.fromMap` — `sexo` por defecto `'Macho'`:** un ejemplar legado sin sexo aparece como macho y nunca como madre posible en
   el selector. Hoy es un problema silencioso; con el nuevo selector conviene permitir (colapsado) "incluir ejemplares de otro sexo"
   o al menos avisarlo. (Prioridad baja.)
6. **Nombres de parámetro engañosos:** `validarReglasNegocio(cantidadHuevos: ...)` recibe en realidad `cantidadPollitos`
   (= **nacidos**), y la UI lo llama "Pollitos Nacidos". Al introducir `huevosIncubados` habrá dos conceptos distintos.
   Hay que renombrar de forma controlada (ver Fase 2) para no confundir RN-02.
7. **`PantallaDetalleCruce` recibe el cruce por valor** y tras editar hace `cargarCruces()` + `pop`. Si más adelante se navega
   desde el historial del gallo, hay que pasar **el id** y resolver el cruce desde el proveedor (o el detalle se verá obsoleto).
   Además hace `pop` aunque el usuario haya cancelado la edición.
8. **`pantalla_lista_cruces`:** "Total Cruces Realizados" cuenta la lista **filtrada**, no el total; y con postura mezclará
   "en incubación" con "realizados". La tarjeta de cada cruce muestra "0 Vivos" para cualquier camada sin datos.

### B. Conflictos de estado `CrucesProveedor` ↔ `GallosProveedor`

1. **Dos modelos de sincronización distintos.** `GallosProveedor` escucha un *stream* en tiempo real (y se reinicia en
   `authStateChanges`); `CrucesProveedor` hace un `get()` manual **solo** cuando alguien llama `cargarCruces()`
   (lista de cruces, detalle, centro de seguridad). Consecuencias:
   - **Problema 3 (historial en el detalle del gallo):** si el usuario abre un gallo *sin haber entrado nunca a Cruces*,
     `_cruces` está vacío y el historial dirá "sin camadas" **aunque existan**. Es el bug más probable del plan.
   - No se limpia `_cruces` al cerrar sesión (otro usuario en el mismo dispositivo vería datos en RAM del anterior hasta recargar).
   - No hay flag `datosCargados` (sí existe en Gallos) para distinguir "vacío" de "aún no cargó".
   **Recomendación:** convertir `CrucesProveedor` en *stream* (`snapshots()` filtrado por `userId`), con `datosCargados`, limpieza
   en logout, y mantener `cargarCruces()` como alias compatible (las llamadas del centro de seguridad usan `lanzarErrores`;
   hay que conservar esa semántica). Es la Fase 2/3, no la Fase 1.
2. **Escritura en dos colecciones sin atomicidad.** Guardar cruce + cambiar etapa de la madre serían dos `await` separados;
   si falla/corta la red entre ambos, queda una gallina en `Postura` sin cruce (o al revés).
   `ServicioFirestore` ya usa `WriteBatch` para la limpieza de duplicados, así que el patrón existe.
   **Recomendación:** un método `ServicioFirestore.guardarCruceYEtapaMadre(...)` con **un solo `WriteBatch`** y **un solo `confirmarEscritura`**
   (respeta el comportamiento offline de 2.5 s).
3. **No usar `GallosProveedor.actualizarGallo` para cambiar la etapa.** Reescribe el documento entero con `toMap()` (puede pisar
   ediciones concurrentes/offline) y además corre `_placaEnUso`. Debe ser un **update de un solo campo** (`{'etapaVida': ...}`),
   preferiblemente dentro del batch anterior.
4. **Revertir a Madrilla no siempre es correcto.** Casos a cubrir:
   - La gallina ya no está en `Postura` (el usuario la pasó a Muda, la vendió o dio de baja) → **no tocarla**.
   - Hay **otro** cruce `enPostura` con la misma madre → no revertir hasta que termine el último.
   - Se **elimina** un cruce `enPostura` → revertir (misma regla).
   - Se **edita** un cruce `enPostura` cambiando de madre → revertir la anterior y poner `Postura` a la nueva.
   - La madre tenía etapa distinta a Madrilla antes (p. ej. `Cría` o `Pollonas` en una pollona precoz) → por eso `etapaPreviaMadre`.
   - La madre está `Vendido/Retirado/Baja` o fue **eliminada** (`obtenerGalloPorId == null`) → no cambiar etapa, avisar sin bloquear.
   - Padre/madre desde un backup restaurado: `Deduplicacion`/restauración re-mapean ids; las reglas de etapa **no** deben ejecutarse
     al importar (solo al guardar desde el formulario).
5. **`Deduplicacion.firmaCruce`** no incluye los campos nuevos: dos camadas distintas con igual fecha/pareja podrían tratarse
   como duplicadas si solo difieren en `estado`/`fechaNacimiento`. Incluir `estado` y `fechaNacimiento` en la firma (los
   registros viejos generan firma equivalente con los defaults, por lo que no se rompen respaldos antiguos).

### C. Retrocompatibilidad: reglas obligatorias

- `fromMap`: **todo campo nuevo opcional**; `estado` ausente ⇒ `completada`.
- `validar()` / `validarReglasNegocio` **solo se endurecen para cruces `enPostura` nuevos o para campos nuevos**. Un cruce `completada`
  heredado se valida como hoy (RN-02) y **nunca** se marca como error por no tener `huevosIncubados`, `fechaNacimiento` o `etapaPreviaMadre`.
- Nueva regla `nacidos <= huevosIncubados` **solo si `huevosIncubados != null`**.
- La UI **no** muestra badge "pendiente de corregir" ni contador de 21 días para cruces `completada` sin `fechaNacimiento`.
- Tests: ya existen en `test/reglas_negocio_test.dart` (líneas ~580, 775, 807, 1162) que instancian `PantallaFormularioCruce` y buscan los
  desplegables de padre/madre; **se romperán con el Paso 1 y hay que actualizarlos** (no borrarlos).

---

## 3. Fases

### Fase 1 — Selector modal de Padre y Madre (detallado en la sección 4)
Solo UI + un componente nuevo. **Cero cambios de modelo ni de Firestore.** Riesgo bajo.

### Fase 2 — Ciclo de Postura / Incubación (modelo + proveedor + formulario)
1. `CruceModelo`: `EstadoCruce`, `huevosIncubados`, `fechaNacimiento`, `etapaPreviaMadre`; `fromMap` tolerante; getters derivados; tests de retrocompatibilidad
   (mapa viejo sin campos ⇒ `completada`, sin excepciones).
2. `validarReglasNegocio` con rama por estado (postura: solo RN-04; completada: RN-02 + `nacidos <= huevos` si hay huevos).
3. `ServicioFirestore`: batch atómico cruce + etapa de la madre; `CrucesProveedor`: coordinar reglas de etapa (sección 2.B-4) con `GallosProveedor` por inyección
   de la función/obtención de gallo (sin acoplar los dos `ChangeNotifier` entre sí).
4. `CrucesProveedor` → stream en tiempo real + `datosCargados` + limpieza al cerrar sesión (corrige 2.B-1).
5. Formulario: modo "En postura" (padre, madre, fecha de pisada, huevos opcionales, notas) y acción "Registrar nacimiento" (camada completa). Editar un
   cruce histórico abre el formulario de camada completada exactamente como hoy.
6. Lista/detalle: chip de estado, contador orientativo de ~21 días ("Faltan N días ≈ dd MMM"; pasados los 21 → "Eclosión estimada vencida", **orientativo, no error**),
   filtro Todas / En postura / Completadas, totales separados. Corregir bugs 2.A-1, 2.A-2, 2.A-8.
7. Actualizar `Deduplicacion.firmaCruce` (2.B-5) y backups (los `toMap/fromMap` ya viajan por JSON).

### Fase 3 — Trazabilidad en el detalle del gallo (sin duplicar datos)
1. Helper puro en memoria (ej. `CrucesProveedor.cruzesDeGallo(String galloId)` o función estática testeable): filtra `padreId == id || madreId == id`, ordena por fecha desc,
   y calcula resumen (nº de camadas, nacidos/vivos totales, en postura actual).
2. `pantalla_detalle_gallo.dart`: nueva sección "Historial reproductivo" (rol Padre/Madre, fecha, estado, resultado), con `context.watch<CrucesProveedor>()` para que se
   actualice, y estado "Cargando…" mientras `!datosCargados` (nunca "sin camadas" falso).
3. Tap → `PantallaDetalleCruce` pasando el **id** (resolver desde el proveedor, ver 2.A-7).
4. Mostrar solo si hay cruces o si el gallo es Padrote/Madrilla/Postura (evita ruido en pollos). **No tocar `Gallo` ni su formulario.**

---

## 4. PASO 1 — Plan detallado: Selector modal de Padre y Madre

### 4.1 Objetivo y alcance
Reemplazar los dos `DropdownButtonFormField` de `pantalla_formulario_cruce.dart` (líneas ~343-369) por un campo que abre un
`showModalBottomSheet` con buscador instantáneo y chips de filtro. **No** cambia `CruceModelo`, proveedores ni Firestore.
El valor sigue siendo el `String id` (`_padreId` / `_madreId`), por lo que `_guardar()` y RN-03/RN-04 quedan intactos.

### 4.2 Archivos
| Archivo | Acción |
|---|---|
| `lib/componentes/selector_progenitor.dart` | **Nuevo.** Contiene `CampoProgenitor` (FormField) + `mostrarSelectorProgenitor(...)` (modal). |
| `lib/pantallas/pantalla_formulario_cruce.dart` | Sustituir ambos dropdowns por `CampoProgenitor`; eliminar `itemsProgenitor`/`seleccionados` ya sin uso. |
| `lib/modelos/gallo_modelo.dart` | Opcional: helper puro `bool coincideBusqueda(String consultaNormalizada)` y `String get textoBusqueda`. Sin campos nuevos. |
| `test/selector_progenitor_test.dart` | **Nuevo.** Pruebas del filtrado (lógica pura) y del widget. |
| `test/reglas_negocio_test.dart` | Ajustar las pruebas que buscan los desplegables de padre/madre. |

### 4.3 Componente `CampoProgenitor`
- `FormField<String>` (conserva `validator` y `AutovalidateMode.onUserInteraction` como hoy) que se ve como un campo de texto de solo lectura
  con el mismo `InputDecoration` (`_inputDeco`) y flecha. Muestra `etiquetaSelector` del gallo elegido (hasta 2 líneas) y un botón "limpiar" opcional.
- Props: `rol` (padre/madre), `sexoRequerido` (`'Macho'`/`'Hembra'`), `gallos`, `valorId`, `nombreGuardado` (para cruces antiguos), `onChanged`, `validator`.
- Si `valorId != null` y el gallo **no existe** (borrado): se muestra `"<nombreGuardado> (eliminado)"`, igual que hoy, y el cruce sigue siendo editable sin perder el vínculo (RN-03/04).
- Mantiene las `Key` existentes en lo posible (`ValueKey('padre')`, `ValueKey('madre')`) para facilitar pruebas.

### 4.4 Modal (`mostrarSelectorProgenitor`) — `Future<String?>`
- `showModalBottomSheet<String>(isScrollControlled: true, useSafeArea: true)` con `DraggableScrollableSheet` (≈ 0.9 alto) → buen manejo del teclado en celulares.
- **Sin tocar `GallosProveedor.setFiltro*`:** esos filtros son estado global de la pantalla de Gallos y cambiarlos aquí alteraría esa lista. El modal recibe la lista
  ya filtrada por sexo (una copia) y filtra **localmente** con `StatefulWidget` + `ValueNotifier`/`setState`.
- Búsqueda instantánea en RAM (sin debounce; son ≤ ~100 elementos):
  - Se precalcula **una vez al abrir** un índice `Map<String, String>` id → texto normalizado (`nombre placa etapaVida lineaGenetica colorPluma`), en minúsculas y **sin tildes**
    (para que "cria" encuentre "Cría" y "gíro" encuentre "Giro").
  - Búsqueda por **todos los términos** (separados por espacio, AND): `"rayo a7"` encuentra `Rayo (#A7)`.
- **Chips de filtro** (`Wrap`/scroll horizontal, `FilterChip`/`ChoiceChip`):
  - **Etapa:** `⭐ Recomendadas` (por defecto) · una por etapa válida del sexo (`Gallo.etapasParaSexo(sexo)`) · `Otras` (cualquier etapa fuera de esa lista: legadas
    `Levante/Descanso`, etapas de otro sexo por error de captura) · `Todas`.
    - Padre ⇒ recomendadas = `Padrote`. Madre ⇒ recomendadas = `Madrilla` y `Postura`.
    - **`Cría` está siempre disponible como chip propio** (hay gallos de 1-3 años catalogados así).
  - **Estado:** `Activos` (por defecto) · `Vendido` · `Retirado` · `Baja` · `Todos` (usa `Gallo.estadosValidos`; no se hardcodean textos).
- **Orden de resultados:** primero etapas recomendadas, luego el resto; dentro de cada grupo, estado `Activo` antes que los demás y luego alfabético por `nombreMostrar`.
- **Tarjeta/ítem:** `etiquetaSelector` + subtítulo (`etapaVida · lineaGenetica`) + badge de estado cuando ≠ `Activo` (color reutilizando la paleta de `_colorEstado` del detalle,
  idealmente extraída a un helper común) + miniatura/ícono (`fotoBytes` memoizado, `gaplessPlayback`, sin decodificar en `build`).
  Un reproductor `Vendido/Retirado/Baja` **se puede elegir** (solo se marca visualmente; no se bloquea ni se pide confirmación, es un dato histórico).
- **Estados vacíos útiles:** si con los filtros por defecto hay 0 resultados pero con `Todas/Todos` habría N → banner *"N ejemplares en otras etapas/estados · Ver todos"*
  (un toque ensancha los filtros). Si realmente no hay ejemplares del sexo requerido: mensaje "Registra primero un macho/hembra".
- **Edición de cruces antiguos (no romper nada):**
  - Si ya hay valor seleccionado y **no** cumple los filtros por defecto (p. ej. padre hoy `Vendido` o en `Cría`), el modal se abre con `Todas/Todos` y desplaza/destaca el ítem actual.
  - Si el valor guardado ya no existe, el modal muestra arriba una fila fija *"Actual: <nombre> (eliminado)"* y devolver sin elegir **conserva** el valor.
  - Cerrar el modal (tocar fuera / "atrás") **no** modifica el valor (`null` = sin cambios; la limpieza es una acción explícita).
- **Accesibilidad / responsive:** `Semantics` en chips e ítems, textos con `maxLines: 2`, soporta 320 px (la app ya tiene pruebas de overflow a 320 px).

### 4.5 Integración en el formulario
```dart
CampoProgenitor(
  key: const ValueKey('campo-padre'),
  rol: RolProgenitor.padre,           // Macho; recomendadas: Padrote
  gallos: gallos,                     // context.watch<GallosProveedor>().gallos (una sola vez)
  valorId: _padreId,
  nombreGuardado: widget.cruceEditar?.nombrePadre,
  onChanged: (id) => setState(() => _padreId = id),
  validator: (v) => (v == null || v.isEmpty) ? 'Selecciona el padre' : null,
),
```
- `_guardar()` no cambia: sigue leyendo `_padreId/_madreId` y resolviendo nombres con `obtenerGalloPorId` (RN-03).
- El filtro por sexo (`Macho`/`Hembra`) se mantiene como hoy; (opcional, baja prioridad) un enlace "incluir otros sexos" para ejemplares legados con sexo por defecto (2.A-5).

### 4.6 Pruebas (obligatorias antes de dar el Paso 1 por terminado)
1. **Lógica pura** (sin widgets): normalización de tildes, búsqueda por placa / apodo / etapa / múltiples términos, orden, y que `Cría`, `Vendido`, `Retirado`, `Baja` sean alcanzables.
2. **Widget:** abrir modal, escribir, aplicar chips, seleccionar → el campo muestra la etiqueta y valida; con 80 gallos no hay overflow; en 320 px sin overflow.
3. **Edición retrocompatible:** cruce con padre `Vendido`, madre `Cría`, y otro con padre eliminado → el formulario abre, muestra el valor y permite guardar sin tocar nada.
4. **Regresión:** adaptar las pruebas existentes de `PantallaFormularioCruce` (sección 2.C) y correr `flutter analyze` + `flutter test`.

### 4.7 Criterios de aceptación
- [ ] Con 80 ejemplares se encuentra uno por placa, apodo o etapa en ≤ 2 toques, sin lag perceptible.
- [ ] Por defecto se ven solo Padrotes (padre) / Madrillas+Postura (madre) **activos**; un toque muestra cualquier etapa/estado.
- [ ] Un gallo `Cría` de 2 años y un reproductor `Vendido` son seleccionables.
- [ ] Editar cruces antiguos (progenitor vendido, en `Cría` o eliminado) nunca pierde ni invalida el valor.
- [ ] `GallosProveedor` no cambia; no se modifican `CruceModelo`, Firestore ni `Gallo`.
- [ ] `flutter analyze` sin nuevas advertencias y suite de pruebas en verde.

### 4.8 Riesgos del Paso 1
| Riesgo | Mitigación |
|---|---|
| Se rompen pruebas que buscan `DropdownButtonFormField` de padre/madre | Actualizarlas en el mismo cambio; conservar textos/Keys |
| Filtros por defecto ocultan al progenitor guardado | Abrir con `Todas/Todos` si el valor actual no cumple (4.4) |
| Contaminar filtros globales de la lista de gallos | Filtrado 100 % local en el modal (4.4) |
| `FontAwesomeIcons` dentro de `Icon()` (zona prohibida de `CLAUDE.MD`) | Usar `IconoAdaptativo`/`FaIcon` como el resto de la app |
| Contexto asíncrono tras cerrar el modal | Usar el valor devuelto por `await` solo si `mounted`; capturar `messenger` antes |

---

## 5. Decisiones que necesito de ti antes de la Fase 2 (no bloquean el Paso 1)
1. ¿Guardamos `etapaPreviaMadre` (más exacto) o siempre se vuelve a `Madrilla` (más simple)?
2. ¿Una misma madre puede tener **dos** cruces `enPostura` a la vez (re-pisada)? Propongo permitirlo con aviso.
3. ¿Se quita el `orderBy` de Firestore y se ordena solo en RAM (2.A-3)?
4. Convertir `CrucesProveedor` a stream en tiempo real (recomendado, 2.B-1) ¿o prefieres mantener carga manual y forzar `cargarCruces()` al abrir el detalle del gallo?
