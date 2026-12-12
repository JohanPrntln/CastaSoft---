import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:castasoft/modelos/ciclo_postura.dart';
import 'package:castasoft/modelos/cruce_modelo.dart';
import 'package:castasoft/modelos/historial_reproductivo.dart';
import 'package:castasoft/proveedores/fusion_snapshot.dart';
import 'package:castasoft/servicios/servicio_firestore.dart';

/// Resultado de una escritura de cruce.
class ResultadoCruce {
  /// `true` si el servidor confirmó; `false` si quedó en la cola offline.
  final bool confirmado;

  /// Mensajes informativos (cambios de etapa de la madre, re-pisadas...).
  final List<String> mensajes;

  /// Cambios de etapa aplicados en el mismo lote atómico.
  final List<CambioEtapaMadre> cambiosEtapa;

  const ResultadoCruce({required this.confirmado, this.mensajes = const [], this.cambiosEtapa = const []});
}

class CrucesProveedor with ChangeNotifier {
  List<CruceModelo> _cruces = [];
  bool _cargando = false;
  // true cuando ya llegó al menos un snapshot (servidor o caché local)
  bool _datosCargados = false;
  Object? _errorCarga;
  // true en el constructor de pruebas: las escrituras solo tocan la RAM
  bool _enMemoria = false;
  String? _uidEscuchado;

  late final ServicioFirestore _servicio = ServicioFirestore();
  StreamSubscription? _crucesSubscription;
  StreamSubscription? _authSubscription;

  CrucesProveedor() {
    _authSubscription = _servicio.auth.authStateChanges().listen((usuario) {
      if (usuario == null) {
        _limpiar();
      } else if (usuario.uid != _uidEscuchado) {
        _limpiar(notificar: false); // otro perfil: nunca mostrar datos del anterior
        _uidEscuchado = usuario.uid;
        _iniciarEscucha();
      }
    });
  }

  /// Proveedor sin Firebase con una lista fija, para pruebas automatizadas.
  /// Con [datosCargados] en `false` simula el arranque antes del primer
  /// snapshot (ver [simularSnapshotEnMemoria]).
  @visibleForTesting
  CrucesProveedor.enMemoria(List<CruceModelo> cruces, {bool datosCargados = true}) {
    _cruces = _ordenados(cruces);
    _datosCargados = datosCargados;
    _enMemoria = true;
  }

  /// Pruebas: simula la llegada de un snapshot (o de un error de lectura).
  @visibleForTesting
  void simularSnapshotEnMemoria(List<CruceModelo> cruces, {Object? error}) {
    assert(_enMemoria, 'Solo para el proveedor en memoria');
    if (error != null) {
      _errorCarga = error;
    } else {
      _cruces = _ordenados(cruces);
      _datosCargados = true;
      _errorCarga = null;
    }
    notifyListeners();
  }

  // ==================== GETTERS ====================
  /// Cruces del perfil activo, más recientes primero (orden en RAM).
  List<CruceModelo> get cruces => List<CruceModelo>.unmodifiable(_cruces);

  /// Spinner: lectura manual en curso o aún sin el primer snapshot.
  bool get cargando => _cargando || (!_datosCargados && _errorCarga == null && _uidEscuchado != null);

  /// true cuando la lista ya refleja el perfil activo (distingue "vacío" de "cargando").
  bool get datosCargados => _datosCargados;

  Object? get errorCarga => _errorCarga;

  List<CruceModelo> get crucesEnPostura => _cruces.where((c) => c.estaEnPostura).toList();
  List<CruceModelo> get crucesCompletados => _cruces.where((c) => c.esCamadaCompleta).toList();

  CruceModelo? obtenerCrucePorId(String id) {
    for (final c in _cruces) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// Trazabilidad reproductiva (Fase 3): cruces donde [galloId] es padre o
  /// madre, más recientes primero, con su resumen. Se calcula en RAM sobre la
  /// lista en tiempo real: nada se duplica en `Gallo` ni en Firestore.
  /// Antes del primer snapshot devuelve vacío: compruebe [datosCargados] para
  /// no confundir "cargando" con "sin camadas".
  HistorialReproductivo historialDeGallo(String galloId) => HistorialReproductivo.calcular(galloId, _cruces);

  // ==================== LECTURA ====================
  void _limpiar({bool notificar = true}) {
    _crucesSubscription?.cancel();
    _crucesSubscription = null;
    _uidEscuchado = null;
    _cruces = [];
    _datosCargados = false;
    _errorCarga = null;
    if (notificar) notifyListeners();
  }

  void _iniciarEscucha() {
    _crucesSubscription?.cancel();
    _crucesSubscription = _servicio.crucesEnTiempoReal().listen(
      (snapshot) {
        final cronometro = Stopwatch()..start();
        final cambiados = {for (final c in snapshot.docChanges) c.doc.id};
        // Sin cambios reales (p. ej. caché -> servidor idénticos): no se reconstruye la UI
        if (_datosCargados && cambiados.isEmpty) return;
        final datos = {for (final d in snapshot.docs) d.id: d};
        _cruces = _ordenados(fusionarSnapshot<CruceModelo>(
          idsEnOrden: datos.keys.toList(),
          idsCambiados: cambiados,
          previos: {for (final c in _cruces) c.id: c},
          parsear: (id) => _desdeDocumento(id, datos[id]!.data()),
        ));
        _datosCargados = true;
        _errorCarga = null;
        notifyListeners();
        if (kDebugMode) {
          debugPrint('⏱️ Cruces: ${cambiados.length} cambio(s) de ${datos.length} procesados en ${cronometro.elapsedMilliseconds} ms');
        }
      },
      onError: (Object error) {
        debugPrint('⚠️ Error escuchando cruces: $error');
        _errorCarga = error;
        notifyListeners();
      },
    );
  }

  CruceModelo? _desdeDocumento(String id, Map<String, dynamic> data) {
    try {
      // Se inyecta el ID del documento: los registros viejos no lo traían.
      data['id'] = id;
      return CruceModelo.fromMap(data);
    } catch (e) {
      debugPrint('🔴 ERROR leyendo cruce $id: $e');
      return null;
    }
  }

  static List<CruceModelo> _ordenados(Iterable<CruceModelo> cruces) =>
      List.of(cruces)..sort((a, b) => b.fechaCruce.compareTo(a.fechaCruce));

  /// Compatibilidad: lectura puntual completa (la lista ya se mantiene sola
  /// con el stream). Con [lanzarErrores] el fallo se propaga: lo usan la
  /// restauración y la limpieza de duplicados, que no deben operar con una
  /// lista incompleta.
  Future<void> cargarCruces({bool lanzarErrores = false}) async {
    if (_enMemoria || !_servicio.estaAutenticado) return;

    _cargando = true;
    notifyListeners();
    try {
      final snapshot = await _servicio.obtenerCruces();
      _cruces = _ordenados(snapshot.docs.map((d) => _desdeDocumento(d.id, d.data())).whereType<CruceModelo>());
      _datosCargados = true;
      _errorCarga = null;
    } catch (e) {
      debugPrint('Error cargando cruces: $e');
      if (lanzarErrores) rethrow;
    } finally {
      _cargando = false;
      notifyListeners();
    }
  }

  // ==================== ESCRITURA ====================
  // [obtenerGallo] (p. ej. `GallosProveedor.obtenerGalloPorId`) activa las
  // reglas de etapa de la madre. Sin él no se toca ningún gallo.

  /// RN-02 / RN-04 / RN-05: valida el cruce y fuerza el `userId` autenticado.
  /// La fecha de nacimiento solo se exige al completar una camada (cruce nuevo
  /// registrado como nacido o paso de postura a completada): nunca al editar
  /// un cruce histórico.
  Map<String, dynamic> _prepararParaEscritura(CruceModelo cruce, {required bool completandoCamada}) {
    final uid = _enMemoria ? cruce.userId : _servicio.auth.currentUser?.uid;
    if (uid == null) throw Exception('Debes iniciar sesión');
    final error = cruce.validar(exigirFechaNacimiento: completandoCamada && cruce.esCamadaCompleta);
    if (error != null) throw Exception(error);
    return cruce.toMap()..['userId'] = uid;
  }

  PlanEtapaMadre _planificar({CruceModelo? anterior, CruceModelo? nuevo, ObtenerGallo? obtenerGallo}) {
    if (obtenerGallo == null) return PlanEtapaMadre(cruce: nuevo);
    return ReglasEtapaMadre.planificar(
      anterior: anterior,
      nuevo: nuevo,
      cruces: _cruces,
      obtenerGallo: obtenerGallo,
    );
  }

  /// Con el listener activo, Firestore ya emitió el cambio local (latencia
  /// compensada) ANTES de que la escritura termine: aplicarlo otra vez a mano
  /// crearía otra instancia y otra reconstrucción completa de la UI.
  bool get _reflejarEnRam => _enMemoria || _crucesSubscription == null || !_datosCargados;

  Future<bool> _escribir(String id, Map<String, dynamic>? datos, PlanEtapaMadre plan, {bool crear = false}) {
    if (_enMemoria) return Future.value(true);
    return _servicio.escribirCruceConEtapas(
      cruceId: id,
      datosCruce: datos,
      crear: crear,
      cambiosEtapa: plan.cambios,
    );
  }

  // 1. CREAR CRUCE
  Future<ResultadoCruce> agregarCruce(CruceModelo cruce, {ObtenerGallo? obtenerGallo}) async {
    // Un cruce nuevo registrado directamente como nacido completa una camada
    _prepararParaEscritura(cruce, completandoCamada: true); // valida antes de planificar
    final plan = _planificar(nuevo: cruce, obtenerGallo: obtenerGallo);
    final datos = _prepararParaEscritura(plan.cruce!, completandoCamada: true);
    final confirmado = await _escribir(cruce.id, datos, plan, crear: true);
    if (_reflejarEnRam) {
      _cruces = _ordenados([CruceModelo.fromMap(datos), ..._cruces.where((c) => c.id != cruce.id)]);
      notifyListeners();
    }
    return ResultadoCruce(confirmado: confirmado, mensajes: plan.mensajes, cambiosEtapa: plan.cambios);
  }

  // 2. ELIMINAR CRUCE (si estaba en postura, restaura la etapa de la madre)
  Future<ResultadoCruce> eliminarCruce(String id, {ObtenerGallo? obtenerGallo}) async {
    final anterior = obtenerCrucePorId(id);
    final plan = anterior == null
        ? const PlanEtapaMadre(cruce: null)
        : _planificar(anterior: anterior, obtenerGallo: obtenerGallo);
    final confirmado = await _escribir(id, null, plan);
    if (_reflejarEnRam) {
      _cruces = _cruces.where((c) => c.id != id).toList();
      notifyListeners();
    }
    return ResultadoCruce(confirmado: confirmado, mensajes: plan.mensajes, cambiosEtapa: plan.cambios);
  }

  // 3. ACTUALIZAR CRUCE (incluye "Registrar nacimiento": postura -> completada)
  Future<ResultadoCruce> actualizarCruce(CruceModelo cruce, {ObtenerGallo? obtenerGallo}) async {
    final anterior = obtenerCrucePorId(cruce.id);
    // Solo el paso postura -> completada exige fecha de nacimiento; editar un
    // cruce histórico (o uno que no esté en RAM) se valida como siempre.
    final completando = anterior?.estaEnPostura ?? false;
    _prepararParaEscritura(cruce, completandoCamada: completando);
    final plan = _planificar(anterior: anterior, nuevo: cruce, obtenerGallo: obtenerGallo);
    final datos = _prepararParaEscritura(plan.cruce!, completandoCamada: completando);
    final confirmado = await _escribir(cruce.id, datos, plan);
    final index = _reflejarEnRam ? _cruces.indexWhere((c) => c.id == cruce.id) : -1;
    if (index != -1) {
      _cruces[index] = CruceModelo.fromMap(datos);
      _cruces = _ordenados(_cruces);
      notifyListeners();
    }
    return ResultadoCruce(confirmado: confirmado, mensajes: plan.mensajes, cambiosEtapa: plan.cambios);
  }

  @override
  void dispose() {
    _crucesSubscription?.cancel();
    _authSubscription?.cancel();
    super.dispose();
  }
}
