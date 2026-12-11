import 'package:castasoft/modelos/cruce_modelo.dart';
import 'package:castasoft/modelos/gallo_modelo.dart';

/// Resuelve un ejemplar por id (p. ej. `GallosProveedor.obtenerGalloPorId`).
/// Se inyecta como función para no acoplar `CrucesProveedor` con
/// `GallosProveedor` (dos `ChangeNotifier` independientes).
typedef ObtenerGallo = Gallo? Function(String id);

/// Actualización de UN solo campo (`etapaVida`) de una madre. Nunca se
/// reescribe el documento completo del gallo (evita pisar ediciones offline).
class CambioEtapaMadre {
  final String galloId;
  final String etapaAnterior;
  final String etapaNueva;

  const CambioEtapaMadre({required this.galloId, required this.etapaAnterior, required this.etapaNueva});

  @override
  bool operator ==(Object other) =>
      other is CambioEtapaMadre &&
      other.galloId == galloId &&
      other.etapaAnterior == etapaAnterior &&
      other.etapaNueva == etapaNueva;

  @override
  int get hashCode => Object.hash(galloId, etapaAnterior, etapaNueva);

  @override
  String toString() => 'CambioEtapaMadre($galloId: $etapaAnterior -> $etapaNueva)';
}

/// Resultado de planificar una operación sobre un cruce.
class PlanEtapaMadre {
  /// Cruce a escribir (con `etapaPreviaMadre` ya resuelta); `null` al eliminar.
  final CruceModelo? cruce;

  /// Cambios de etapa a aplicar en el MISMO lote atómico que el cruce.
  final List<CambioEtapaMadre> cambios;

  /// Mensajes para el usuario (informativos, nunca bloquean).
  final List<String> mensajes;

  const PlanEtapaMadre({required this.cruce, this.cambios = const [], this.mensajes = const []});
}

/// Reglas de negocio del ciclo de postura (Cruces 2.0, plan 2.B-4).
///
/// - Al iniciar un cruce `enPostura`: se guarda la etapa actual de la madre en
///   `etapaPreviaMadre` y la madre pasa a `Postura`.
/// - Al completar la camada, eliminar el cruce o cambiar de madre: se restaura
///   `etapaPreviaMadre` (o `Madrilla` si es `null`) SOLO si la madre sigue en
///   `Postura`, está activa y no tiene otro cruce `enPostura`.
/// - Una madre puede tener varios cruces en postura (re-pisada): se avisa,
///   no se bloquea.
/// - Madre eliminada o no activa (Vendido/Retirado/Baja): no se toca su etapa.
///
/// No se ejecuta en importaciones de backup (solo desde el formulario/lista).
class ReglasEtapaMadre {
  static const String etapaPostura = 'Postura';
  static const String etapaRestauracionPorDefecto = 'Madrilla';
  static const String estadoActivo = 'Activo';

  /// Planifica crear ([anterior] `null`), editar o eliminar ([nuevo] `null`).
  /// [cruces] es la lista actual del perfil (para detectar otras posturas).
  static PlanEtapaMadre planificar({
    CruceModelo? anterior,
    CruceModelo? nuevo,
    required List<CruceModelo> cruces,
    required ObtenerGallo obtenerGallo,
  }) {
    final cambios = <CambioEtapaMadre>[];
    final mensajes = <String>[];
    final antesEnPostura = anterior?.estaEnPostura ?? false;
    final ahoraEnPostura = nuevo?.estaEnPostura ?? false;
    final mismaMadre = anterior != null && nuevo != null && anterior.madreId == nuevo.madreId;
    CruceModelo? resultado = nuevo;

    // 1. Liberar la madre anterior (terminó, se eliminó o cambió de madre)
    if (antesEnPostura && !(ahoraEnPostura && mismaMadre)) {
      final cambio = _liberar(anterior!, cruces, obtenerGallo, mensajes);
      if (cambio != null) cambios.add(cambio);
    }

    // 2. Iniciar (o continuar) la postura de la madre nueva
    if (ahoraEnPostura) {
      if (antesEnPostura && mismaMadre) {
        // Sigue en la misma postura: se conserva la etapa previa original
        resultado = nuevo.copyWith(
          etapaPreviaMadre: anterior.etapaPreviaMadre,
          limpiarEtapaPreviaMadre: anterior.etapaPreviaMadre == null,
        );
      } else {
        resultado = _iniciar(nuevo!, cruces, obtenerGallo, cambios, mensajes);
      }
    } else if (nuevo != null && anterior != null && antesEnPostura && mismaMadre) {
      // Camada completada: se conserva la etapa previa como dato histórico
      resultado = nuevo.copyWith(
        etapaPreviaMadre: anterior.etapaPreviaMadre,
        limpiarEtapaPreviaMadre: anterior.etapaPreviaMadre == null,
      );
    }

    return PlanEtapaMadre(cruce: resultado, cambios: cambios, mensajes: mensajes);
  }

  /// Otros cruces `enPostura` activos de [madreId], excluyendo [excluirId].
  static List<CruceModelo> otrasPosturas(List<CruceModelo> cruces, String madreId, {String? excluirId}) =>
      cruces.where((c) => c.estaEnPostura && c.madreId == madreId && c.id != excluirId).toList();

  /// Aviso para el formulario antes de guardar (no bloquea).
  static String? avisoPosturasActivas(List<CruceModelo> cruces, String? madreId, {String? excluirId}) {
    if (madreId == null || madreId.isEmpty) return null;
    final n = otrasPosturas(cruces, madreId, excluirId: excluirId).length;
    if (n == 0) return null;
    return n == 1
        ? 'Esta madre ya tiene 1 cruce en postura activo. Puedes registrar otro (re-pisada).'
        : 'Esta madre ya tiene $n cruces en postura activos. Puedes registrar otro (re-pisada).';
  }

  static CruceModelo _iniciar(
    CruceModelo nuevo,
    List<CruceModelo> cruces,
    ObtenerGallo obtenerGallo,
    List<CambioEtapaMadre> cambios,
    List<String> mensajes,
  ) {
    final otras = otrasPosturas(cruces, nuevo.madreId, excluirId: nuevo.id);
    final madre = obtenerGallo(nuevo.madreId);
    if (otras.isNotEmpty) {
      mensajes.add('${nuevo.nombreMadre} ya tenía ${otras.length} cruce(s) en postura activo(s).');
    }
    if (madre == null) {
      mensajes.add('La madre ya no existe en el plantel: no se cambió su etapa de vida.');
      return nuevo.copyWith(limpiarEtapaPreviaMadre: true);
    }
    if (madre.estado != estadoActivo) {
      mensajes.add('${madre.nombreMostrar} está "${madre.estado}": no se cambió su etapa de vida.');
      return nuevo.copyWith(limpiarEtapaPreviaMadre: true);
    }
    if (madre.etapaVida == etapaPostura) {
      // Ya estaba en Postura: si es por otro cruce, se hereda la etapa previa
      // real para restaurarla cuando termine el último.
      final previa = otras.map((c) => c.etapaPreviaMadre).whereType<String>().firstOrNull;
      return nuevo.copyWith(etapaPreviaMadre: previa, limpiarEtapaPreviaMadre: previa == null);
    }
    cambios.add(CambioEtapaMadre(galloId: madre.id, etapaAnterior: madre.etapaVida, etapaNueva: etapaPostura));
    mensajes.add('${madre.nombreMostrar} pasó a etapa $etapaPostura.');
    return nuevo.copyWith(etapaPreviaMadre: madre.etapaVida);
  }

  static CambioEtapaMadre? _liberar(
    CruceModelo anterior,
    List<CruceModelo> cruces,
    ObtenerGallo obtenerGallo,
    List<String> mensajes,
  ) {
    final madre = obtenerGallo(anterior.madreId);
    if (madre == null) return null; // eliminada: nada que restaurar
    if (otrasPosturas(cruces, anterior.madreId, excluirId: anterior.id).isNotEmpty) {
      mensajes.add('${madre.nombreMostrar} sigue en $etapaPostura por otro cruce activo.');
      return null;
    }
    if (madre.etapaVida != etapaPostura) return null; // el usuario ya la cambió
    if (madre.estado != estadoActivo) return null;
    final previa = anterior.etapaPreviaMadre?.trim();
    final destino = (previa == null || previa.isEmpty || previa == etapaPostura) ? etapaRestauracionPorDefecto : previa;
    mensajes.add('${madre.nombreMostrar} volvió a etapa $destino.');
    return CambioEtapaMadre(galloId: madre.id, etapaAnterior: madre.etapaVida, etapaNueva: destino);
  }
}
