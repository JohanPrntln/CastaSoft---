# Contexto y Reglas de Arquitectura — CastaSoft (Criadero Gallo Alegre)

## 1. Entorno y Stack Tecnológico
- **SDK:** Flutter 3.47.5 (Canal stable) en Pop!_OS 24.04 LTS (Linux x86_64).
- **Ejecución en Linux Dev:** Se corre en Web (`flutter run -d chrome` o `web-server`) porque `firebase_core`/`cloud_firestore` no tienen soporte C++ oficial en Linux Desktop. Targets de producción: Android, Web y Windows Desktop.
- **Estado y Arquitectura:** Arquitectura por Capas en Español (3-Tier MVC/MVVM Reactivo) usando `provider` (`ChangeNotifier`, `Consumer`, `MultiProvider`).
  - `lib/modelos/`: DTOs y dominio (`gallo_modelo.dart`, `cruce_modelo.dart`, `usuario_modelo.dart`).
  - `lib/proveedores/`: Estado en RAM y lógica de negocio (`gallos_proveedor.dart`, `cruces_proveedor.dart`, `usuario_proveedor.dart`).
  - `lib/servicios/`: Infraestructura externa (`servicio_firestore.dart`, `servicio_backup.dart`).
  - `lib/datos/`: `ayudante_db.dart` (Singleton SQLite legado/local).
  - `lib/pantallas/` y `lib/componentes/`: UI pasiva en Material Design.

## 2. ZONAS PROHIBIDAS (Parches aplicados que NO debes romper ni revertir)
1. **IconData vs FaIconData (`font_awesome_flutter: ^11.0.0`):** En Flutter 3.47.5 `IconData` es `final class`. NUNCA pases `FontAwesomeIcons.*` dentro de un widget `Icon()` ni tipes parámetros de íconos mixtos como `IconData?`. Usa siempre `FaIcon()` o tipado `dynamic icon` con renderizado condicional: `icon is IconData ? Icon(icon, ...) : FaIcon(icon as FaIconData, ...)`.
2. **Compatibilidad Flutter Web (`kIsWeb`):** NUNCA uses `dart:io` (`Platform.*`, `File`, `Directory`) ni `getTemporaryDirectory()` sin protegerlos con `if (!kIsWeb)`. Para imágenes seleccionadas usa `XFile` (`kIsWeb ? NetworkImage(xfile.path) : FileImage(File(xfile.path))`) y para descargas en Web usa `XFile.fromData(...).saveTo(...)`.
3. **Contextos asíncronos (`SnackBar`):** Captura siempre `final messenger = ScaffoldMessenger.of(context);` antes de cualquier `await` o transición de pantalla para evitar errores de `unmounted context`.

## 3. Reglas de Negocio Inquebrantables (Tesis de Grado)
- **RN-01 (Unicidad de Placa):** Ningún ejemplar del mismo `userId` puede repetir `placa` (validación excluyendo el propio `id` en edición).
- **RN-02 (Coherencia Biológica en Cruces):** `pollitosMuertos <= cantidadHuevos` (o total inicial) y `(pollitosMachos + pollitosHembras) <= pollitosVivos`.
- **RN-03 (Genealogía en Cascada):** Al seleccionar `padreId` o `madreId`, se autocompletan en cascada los nombres de padres y abuelos en texto plano (desnormalizados) para conservar el pedigrí aunque se borre el ancestro.
- **RN-04 (Progenitores Obligatorios):** Todo cruce exige `padreId` (Macho) y `madreId` (Hembra) válidos.
- **RN-05 (Multi-Tenant por UID):** Toda consulta/escritura en Firestore debe filtrar e inyectar el `userId` autenticado.
- **RN-06 (Integridad en Backups JSON):** `ServicioBackup.restaurarBackupJSON` debe usar `WriteBatch`, reasignar `userId` al usuario activo y mapear en un diccionario `Map<String, String>` los `id` antiguos a los nuevos para re-vincular `padreId` y `madreId` en gallos y cruces sin romper el árbol genealógico.
- **RN-07 (Tipado y Finanzas):** `costoAdquisicion` y `precioVenta` usan formato moneda en UI y se guardan como `double`. `Gallo.fromMap` debe parsear tipos de forma segura. Prohibido insertar strings vacíos en `vacunas` o `peleas`.

## 4. Estado actual (actualizar al cerrar cada etapa)
- **Rama activa:** `feature/cruces-2` (principal: `main`). Aún **no fusionada** a `main`; pendiente Pull Request.
- **Cruces 2.0:** Fases 1 (selector modal de padre/madre), 2 (ciclo postura → incubación 21 días → nacimiento) y 3 (historial reproductivo en la ficha del ejemplar) **terminadas**. Ver `docs/GUION_CRUCES_2.md`.
- **Última mejora de UX (commit `d3dac7f`):** lista de cruces con 3 indicadores, 3 filtros de estado visibles, un solo botón de orden, contenido acotado a 720 px; en el selector de progenitor la etapa recomendada lleva `⭐` y "Otras" solo aparece si hay ejemplares de etapas legadas (Levante, Descanso…).
- **Calidad:** `flutter analyze` sin avisos y 166 pruebas en verde (en el último chequeo local).
- **Pendiente:** probar en celular real con datos reales el flujo de postura/nacimiento/historial; publicar la APK como *Release* (los artefactos de Actions expiran a ~90 días); ejemplares legados sin sexo se leen como "Macho" (prioridad baja).

## 5. Reglas de trabajo con el código
- **CRLF:** la mayoría de `.dart` usan CRLF. No convertir a LF (diffs gigantes). Al editar con scripts, respetar `\r\n`.
- **Historial reproductivo:** se **deriva en RAM** (`HistorialReproductivo.calcular`); NO añadir campos de cruces a `Gallo` ni a Firestore.
- **Cruces antiguos sin `fechaCruce`:** `fechaCruceRegistrada=false`, fecha sentinela `CruceModelo.fechaSinRegistrar` (1970), `toMap` guarda `null`, `Deduplicacion.firmaCruce` usa `'sin-fecha'`. Mostrar "Fecha no registrada".
- **Cruce sin `estado`:** se lee como `completada` (retrocompatible).
- **Navegación al detalle de cruce por id** (`PantallaDetalleCruce.porId`), no pasando el objeto.
- **Responsive:** diseñar para 280–1200 px; evitar scroll horizontal oculto; `FittedBox(scaleDown)`, `Expanded` y `ConstrainedBox(maxWidth: 720)` centrado.
- **Pruebas antes de cerrar:** `flutter analyze` y `flutter test`.
- **Commits:** terminar con `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`. Idioma del proyecto y de la conversación: español.

## 6. CI y compilación
- Workflows en `.github/workflows/`: `android_build.yml` (APK arm64 release, artefacto `CastaSoft_Android_APK`) y `windows_build.yml` (artefacto `CastaSoft_Windows`, ZIP con la carpeta completa; se ejecuta `castasoft.exe` desde dentro de ella). Se disparan en push a `main` y `feature/cruces-2`, y manualmente.
- **Flutter fijado en 3.47.5** en CI (el "stable" de GitHub era más nuevo y rompía `analyze`). Android exige Gradle 8.14.3 y AGP 8.11.1. Windows silencia el aviso C4238 de `firebase_auth` con `/wd4238` (MSVC usa `/WX`).
- La APK va firmada con la clave *debug*: sirve para instalar, no para Play Store.

## 7. Documentación (carpeta `docs/`)
- `docs/GUION_CRUCES_2.md` — guion completo de Cruces 2.0: funcionalidades, bugs corregidos, cómo obtener la APK, pendientes.
- `docs/PLAN_CRUCES_2.md` — plan técnico original por fases y decisiones de diseño.
- `docs/plan_migracion_firestore.md` — plan de migración a Firestore.
- `README.md` (raíz) — presentación general del proyecto.
