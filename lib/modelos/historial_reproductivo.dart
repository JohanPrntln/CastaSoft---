import 'package:castasoft/modelos/cruce_modelo.dart';
import 'package:castasoft/modelos/gallo_modelo.dart';

/// Rol de un ejemplar dentro de un cruce.
enum RolReproductivo {
  padre('Padre'),
  madre('Madre');

  const RolReproductivo(this.etiqueta);
  final String etiqueta;
}

/// Un cruce visto desde la ficha de UNO de sus progenitores.
class EntradaHistorial {
  final CruceModelo cruce;
  final RolReproductivo rol;

  const EntradaHistorial({required this.cruce, required this.rol});

  /// Id del otro progenitor (puede estar vacío en registros antiguos).
  String get parejaId => rol == RolReproductivo.padre ? cruce.madreId : cruce.padreId;

  /// Nombre desnormalizado del otro progenitor guardado en el cruce (RN-03).
  String get nombreParejaGuardado => rol == RolReproductivo.padre ? cruce.nombreMadre : cruce.nombrePadre;

  /// Rol del otro progenitor ("Madre" si este ejemplar es el padre).
  RolReproductivo get rolPareja => rol == RolReproductivo.padre ? RolReproductivo.madre : RolReproductivo.padre;
}

/// Totales del historial reproductivo de un ejemplar.
class ResumenReproductivo {
  /// Cruces en los que participa (en postura + completados).
  final int totalCruces;

  /// Camadas que ya nacieron.
  final int camadasCompletadas;

  /// Cruces actualmente incubándose.
  final int enPostura;

  /// Pollitos nacidos en las camadas completadas.
  final int nacidos;

  /// Pollitos vivos (nacidos - muertos) en las camadas completadas.
  final int vivos;

  const ResumenReproductivo({
    this.totalCruces = 0,
    this.camadasCompletadas = 0,
    this.enPostura = 0,
    this.nacidos = 0,
    this.vivos = 0,
  });

  static const ResumenReproductivo vacio = ResumenReproductivo();

  @override
  bool operator ==(Object other) =>
      other is ResumenReproductivo &&
      other.totalCruces == totalCruces &&
      other.camadasCompletadas == camadasCompletadas &&
      other.enPostura == enPostura &&
      other.nacidos == nacidos &&
      other.vivos == vivos;

  @override
  int get hashCode => Object.hash(totalCruces, camadasCompletadas, enPostura, nacidos, vivos);

  @override
  String toString() =>
      'ResumenReproductivo(cruces: $totalCruces, completadas: $camadasCompletadas, '
      'enPostura: $enPostura, nacidos: $nacidos, vivos: $vivos)';
}

/// Trazabilidad reproductiva (Cruces 2.0, Fase 3). Lógica PURA en memoria:
/// se deriva de `CruceModelo.padreId/madreId`, sin campos extra en `Gallo`
/// ni en Firestore (una sola fuente de verdad).
class HistorialReproductivo {
  /// Cruces del ejemplar, del más reciente al más antiguo (por fecha de pisada).
  final List<EntradaHistorial> entradas;
  final ResumenReproductivo resumen;

  const HistorialReproductivo._(this.entradas, this.resumen);

  static const HistorialReproductivo vacio = HistorialReproductivo._([], ResumenReproductivo.vacio);

  bool get estaVacio => entradas.isEmpty;

  /// Etapas en las que la sección se muestra aunque aún no haya cruces.
  static const Set<String> etapasReproductivas = {'Padrote', 'Madrilla', 'Postura'};

  /// Evita ruido en pollos jóvenes: la sección aparece si el ejemplar ya tiene
  /// cruces o si su etapa es reproductiva. Mientras los cruces cargan, solo
  /// se decide por la etapa (no se sabe aún si hay historial).
  static bool debeMostrarse(Gallo gallo, {required int totalCruces}) =>
      totalCruces > 0 || etapasReproductivas.contains(gallo.etapaVida.trim());

  /// Filtra [cruces] donde `padreId == galloId || madreId == galloId`.
  ///
  /// - Orden: fecha de pisada descendente; los registros antiguos sin fecha
  ///   quedan al final. Empates: el id, para un orden estable.
  /// - Un id vacío nunca coincide (registros antiguos sin progenitor).
  /// - Si por un error de captura el ejemplar aparece como padre y madre del
  ///   mismo cruce, se cuenta una sola vez (como padre).
  static HistorialReproductivo calcular(String galloId, Iterable<CruceModelo> cruces) {
    if (galloId.isEmpty) return vacio;

    final entradas = <EntradaHistorial>[];
    for (final c in cruces) {
      if (c.padreId == galloId) {
        entradas.add(EntradaHistorial(cruce: c, rol: RolReproductivo.padre));
      } else if (c.madreId == galloId) {
        entradas.add(EntradaHistorial(cruce: c, rol: RolReproductivo.madre));
      }
    }
    if (entradas.isEmpty) return vacio;

    entradas.sort((a, b) {
      final porFecha = b.cruce.fechaCruce.compareTo(a.cruce.fechaCruce);
      return porFecha != 0 ? porFecha : a.cruce.id.compareTo(b.cruce.id);
    });

    var completadas = 0, enPostura = 0, nacidos = 0, vivos = 0;
    for (final e in entradas) {
      final c = e.cruce;
      if (c.estaEnPostura) {
        enPostura++;
      } else {
        completadas++;
        nacidos += c.cantidadPollitos < 0 ? 0 : c.cantidadPollitos;
        vivos += c.vivosCalculados;
      }
    }

    return HistorialReproductivo._(
      List<EntradaHistorial>.unmodifiable(entradas),
      ResumenReproductivo(
        totalCruces: entradas.length,
        camadasCompletadas: completadas,
        enPostura: enPostura,
        nacidos: nacidos,
        vivos: vivos,
      ),
    );
  }
}
