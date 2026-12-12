# CastaSoft — Guion completo de Cruces 2.0 (Fases 1, 2 y 3)

Rama: `feature/cruces-2` · Pruebas: 157 en verde · `flutter analyze`: sin avisos

---

## 1. Qué problema resolvía Cruces 2.0

Antes, un cruce solo podía registrarse **cuando la camada ya había nacido**: un único campo "Fecha del Cruce / Nacimiento" y "Pollitos Nacidos" obligatorio. No se podía anotar una pisada y esperar la eclosión. Además, elegir padre y madre desde un desplegable era incómodo con 30–80 ejemplares, y la ficha de un gallo no mostraba su descendencia.

Cruces 2.0 introduce el **ciclo completo**: pisada → incubación (≈21 días) → nacimiento, y la **trazabilidad** de cada ejemplar, sin duplicar datos.

---

## 2. Fase 1 — Selector modal de Padre y Madre

- Los dos desplegables se reemplazaron por un campo que abre un **modal con buscador instantáneo** (en RAM, sin red).
- Búsqueda sin tildes y por varios términos (`rayo a7` encuentra `Rayo (#A7)`): por nombre, placa, etapa, línea genética y color.
- **Filtros** por etapa y por estado, colapsables. Por defecto: Padrotes (padre) y Madrillas/Postura (madre), solo activos. Un toque amplía a cualquier etapa o estado (un gallo en `Cría` o un reproductor `Vendido` siguen siendo elegibles).
- Al editar cruces antiguos (progenitor vendido, en Cría o eliminado) el valor guardado **nunca se pierde**; si ya no existe se muestra "(eliminado)".
- No toca los filtros globales de la lista de gallos ni el modelo de Firestore.
- Responsive (probado a 320 px) y con limpieza de selección.

## 3. Fase 2 — Ciclo de postura / incubación

**Modelo (`CruceModelo`, `ciclo_postura.dart`)**
- `estado`: `enPostura` o `completada`. **Si el campo falta, se lee como `completada`**: todos los cruces históricos siguen funcionando sin migración.
- Campos nuevos, todos opcionales: `huevosIncubados`, `fechaNacimiento`, `etapaPreviaMadre`. `fechaCruce` pasa a significar siempre "fecha de pisada".
- Cálculos derivados (no se guardan): eclosión estimada = pisada + 21 días, días restantes, "eclosión vencida" (orientativo, nunca es un error).

**Reglas de negocio**
- En postura solo se exigen padre y madre. En camada completada se mantienen las reglas de siempre (muertos ≤ nacidos, sexados ≤ vivos) y, si hay huevos, nacidos ≤ huevos.
- La fecha de nacimiento solo se exige al **registrar un nacimiento**, nunca al editar un cruce histórico, y no puede ser anterior a la pisada.

**Etapa de la madre (automática y segura)**
- Al iniciar una postura, la madre pasa a `Postura` y se guarda su etapa previa. Al terminar, eliminar el cruce o cambiar de madre, se restaura (o `Madrilla` si no hay dato).
- No toca a la madre si ya no está en `Postura`, está vendida/retirada/baja, fue eliminada, o tiene otra postura activa. La re-pisada se permite con aviso.
- Cruce y cambio de etapa se escriben en **un solo lote atómico** de Firestore, con una actualización de un único campo (no reescribe el documento del gallo).

**Tiempo real**
- `CrucesProveedor` ahora escucha un *stream* de Firestore, con `datosCargados`, limpieza al cerrar sesión (otro usuario nunca ve datos del anterior) y fusión incremental de snapshots para no reconstruir toda la UI.

**Pantallas**
- Formulario con modo "En postura" y acción "Registrar nacimiento".
- Lista con filtro Todas / En postura / Completadas, totales separados y contador "Faltan N días".
- Detalle con chip de estado, tarjeta de incubación con barra de progreso y botón "Registrar nacimiento".

**Errores corregidos en el camino**
- "Pata Pata Derecha" duplicado en el detalle.
- `showDatePicker` fallaba con cruces anteriores a 2020.
- La consulta con `orderBy('fechaCruce')` ocultaba en silencio los documentos sin ese campo.
- El detalle hacía `pop` aunque se cancelara la edición.
- Los totales de la lista contaban solo la lista filtrada.
- Nombre engañoso `cantidadHuevos` (en realidad eran los nacidos).
- La firma de deduplicación incluye ahora `estado` y `fechaNacimiento`.

## 4. Fase 3 — Trazabilidad reproductiva en la ficha del ejemplar

- **Sección "Historial reproductivo"** en la ficha del gallo/gallina, calculada en memoria desde los cruces (`padreId`/`madreId`). **No se añadió ningún campo a `Gallo` ni a Firestore**: una sola fuente de verdad.
- Resumen: cruces, camadas, pollitos nacidos y vivos, y cuántos cruces están en postura.
- Cada cruce muestra: rol (Padre/Madre), pareja (nombre y placa), fecha de pisada y de nacimiento, estado (días orientativos o nacidos/vivos) y notas resumidas. Ordenado del más reciente al más antiguo.
- Estados honestos: "Cargando historial…" mientras no hay datos (nunca un falso "sin camadas"), aviso de error de lectura y "Sin cruces registrados todavía".
- La sección se oculta en pollos jóvenes sin historial; aparece si hay cruces o la etapa es Padrote, Madrilla o Postura.
- Tocar un cruce abre `PantallaDetalleCruce.porId(id)`, que **siempre resuelve el cruce vigente desde el proveedor**: tras editar, jamás muestra datos viejos. Si el cruce fue eliminado, lo dice.
- **Cruces antiguos sin `fechaCruce`:** antes se les ponía "hoy" (aparecían como recientes y su firma cambiaba en cada lectura, duplicando backups). Ahora tienen una fecha fija "sin registrar", se muestran como "Fecha no registrada" y el formulario no inventa una al guardar.
- Corregido un desborde a 320 px en los títulos de la ficha.

## 5. Pruebas

157 pruebas pasando: reglas de negocio, retrocompatibilidad con cruces históricos, selector, ciclo de postura, fusión de snapshots y las 22 de la Fase 3 (cálculo del historial, cargando vs. vacío vs. error, navegación por id con datos actualizados, cruces sin fecha, 320 px).

---

## 6. Cómo obtener el APK

### Opción A — Compilar por consola (recomendada, evita el crash del editor)

Desde la carpeta del proyecto:

```bash
cd ~/Descargas/castasoft
git checkout feature/cruces-2        # o main, cuando la fusiones
git pull
flutter pub get
flutter build apk --release --target-platform android-arm64
```

El archivo queda en:

```
build/app/outputs/flutter-apk/app-release.apk
```

Para pasarlo al celular: por cable USB, por Drive/Telegram/WhatsApp, o con `adb install -r build/app/outputs/flutter-apk/app-release.apk` (con depuración USB activada). En el celular hay que permitir "Instalar apps de origen desconocido".

Si el PC se queda corto de memoria, cierra el editor antes y compila con `flutter build apk --release --target-platform android-arm64 --no-tree-shake-icons` o libera RAM; también ayuda ejecutar `flutter clean` una vez.

### Opción B — GitHub Actions (el PC no hace el trabajo)

El flujo actual (`windows_build.yml`) **solo compila Windows** y solo corre en `main`. Para APK en la nube habría que añadir un workflow de Android; puedo prepararlo si quieres.

> Nota: la versión instalada usa tu proyecto de Firebase, así que el APK necesita el `google-services.json` ya presente en el proyecto.

---

## 7. Pendientes sugeridos

- Probar en un celular real: registrar una postura, esperar/ajustar fechas, registrar el nacimiento y revisar el historial de padre y madre.
- Fusionar `feature/cruces-2` a `main` mediante Pull Request.
- Decidir si se añade un workflow de GitHub Actions para APK.
- Ejemplares legados sin sexo se leen como "Macho" (prioridad baja, señalado en el plan).
