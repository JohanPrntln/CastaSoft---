import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import 'package:castasoft/modelos/ciclo_postura.dart';
import 'package:castasoft/modelos/cruce_modelo.dart';
import 'package:castasoft/modelos/gallo_modelo.dart';
import 'package:castasoft/pantallas/pantalla_detalle_cruce.dart';
import 'package:castasoft/pantallas/pantalla_formulario_cruce.dart';
import 'package:castasoft/pantallas/pantalla_lista_cruces.dart';
import 'package:castasoft/proveedores/cruces_proveedor.dart';
import 'package:castasoft/proveedores/fusion_snapshot.dart';
import 'package:castasoft/proveedores/gallos_proveedor.dart';
import 'package:castasoft/servicios/deduplicacion.dart';

// ==================== FÁBRICAS ====================

Gallo gallina(String id, {String etapa = 'Madrilla', String estado = 'Activo', String nombre = 'Perla'}) => Gallo(
      id: id, placa: 'H-$id', nombre: nombre, sexo: 'Hembra', fechaNacimiento: DateTime(2023),
      lineaGenetica: 'Hatch', colorPluma: 'Giro', faseLunar: 'Luna llena', estado: estado, etapaVida: etapa,
    );

Gallo gallo(String id) => Gallo(
      id: id, placa: 'M-$id', nombre: 'Rayo', sexo: 'Macho', fechaNacimiento: DateTime(2022),
      lineaGenetica: 'Kelso', colorPluma: 'Giro', faseLunar: 'Luna llena', estado: 'Activo', etapaVida: 'Padrote',
    );

CruceModelo cruce(
  String id, {
  String madreId = 'm1',
  EstadoCruce estado = EstadoCruce.enPostura,
  DateTime? fecha,
  String? etapaPrevia,
  int nacidos = 0,
  int muertos = 0,
  int? huevos,
  DateTime? nacimiento,
  String pataMarca = 'Pata Derecha',
}) =>
    CruceModelo(
      id: id, userId: 'uid', padreId: 'p1', nombrePadre: 'Rayo', madreId: madreId, nombreMadre: 'Perla',
      fechaCruce: fecha ?? DateTime(2026, 1, 10), faseLunar: 'Luna llena', cantidadPollitos: nacidos,
      pollitosMuertos: muertos, pollitosVivos: nacidos - muertos, pataMarca: pataMarca, detalleMarca: '',
      estado: estado, etapaPreviaMadre: etapaPrevia, huevosIncubados: huevos, fechaNacimiento: nacimiento,
    );

/// Mapa tal como lo guardaba la app ANTES de Cruces 2.0.
Map<String, dynamic> mapaHistorico() => {
      'id': 'viejo', 'userId': 'uid', 'padreId': 'p1', 'nombrePadre': 'Rayo', 'madreId': 'm1',
      'nombreMadre': 'Perla', 'fechaCruce': '2021-03-05T00:00:00.000', 'faseLunar': 'Llena',
      'cantidadPollitos': 6, 'pollitosMuertos': 1, 'pollitosVivos': 5, 'pollitosMachos': 2,
      'pollitosHembras': 2, 'pataMarca': 'Izquierda', 'detalleMarca': 'Cintillo rojo',
    };

Widget conProveedores(Widget hijo, {List<Gallo> gallos = const [], List<CruceModelo> cruces = const []}) =>
    MultiProvider(
      providers: [
        ChangeNotifierProvider<GallosProveedor>(create: (_) => GallosProveedor.enMemoria(gallos)),
        ChangeNotifierProvider<CrucesProveedor>(create: (_) => CrucesProveedor.enMemoria(cruces)),
      ],
      child: MaterialApp(home: hijo),
    );

Future<void> pantallaGrande(WidgetTester tester, Widget app) async {
  tester.view.physicalSize = const Size(1200, 3200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(app);
  await tester.pumpAndSettle();
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  // ==================== RETROCOMPATIBILIDAD DEL MODELO ====================
  group('Retrocompatibilidad: CruceModelo.fromMap', () {
    test('un cruce histórico sin campos nuevos se lee como completada y es válido', () {
      final c = CruceModelo.fromMap(mapaHistorico());
      expect(c.estado, EstadoCruce.completada);
      expect(c.esCamadaCompleta, isTrue);
      expect(c.huevosIncubados, isNull);
      expect(c.fechaNacimiento, isNull);
      expect(c.etapaPreviaMadre, isNull);
      expect(c.diasRestantes, isNull, reason: 'los completados nunca muestran contador');
      expect(c.validar(), isNull);
      expect(c.cantidadPollitos, 6);
      expect(c.fechaCruce, DateTime(2021, 3, 5));
    });

    test('un mapa vacío o con tipos raros no lanza excepciones', () {
      expect(() => CruceModelo.fromMap({}), returnsNormally);
      final c = CruceModelo.fromMap({
        ...mapaHistorico(),
        'estado': 42,
        'huevosIncubados': 'abc',
        'fechaNacimiento': 'no-es-fecha',
        'etapaPreviaMadre': '  ',
      });
      expect(c.estado, EstadoCruce.completada);
      expect(c.huevosIncubados, isNull);
      expect(c.fechaNacimiento, isNull);
      expect(c.etapaPreviaMadre, isNull);
    });

    test('estado desconocido => completada; variantes de postura se reconocen', () {
      expect(EstadoCruce.desdeValor(null), EstadoCruce.completada);
      expect(EstadoCruce.desdeValor(''), EstadoCruce.completada);
      expect(EstadoCruce.desdeValor('archivado'), EstadoCruce.completada);
      expect(EstadoCruce.desdeValor('en_postura'), EstadoCruce.enPostura);
      expect(EstadoCruce.desdeValor('enPostura'), EstadoCruce.enPostura);
      expect(EstadoCruce.desdeValor('En Postura'), EstadoCruce.enPostura);
    });

    test('toMap/fromMap conserva los campos nuevos (backups JSON)', () {
      final original = cruce('c', estado: EstadoCruce.completada, nacidos: 7, huevos: 9,
          nacimiento: DateTime(2026, 2, 1), etapaPrevia: 'Cría');
      final mapa = original.toMap();
      expect(mapa['estado'], 'completada');
      expect(cruce('p').toMap()['estado'], 'en_postura');
      final leido = CruceModelo.fromMap(mapa);
      expect(leido.estado, EstadoCruce.completada);
      expect(leido.huevosIncubados, 9);
      expect(leido.fechaNacimiento, DateTime(2026, 2, 1));
      expect(leido.etapaPreviaMadre, 'Cría');
    });

    test('acepta fechas como DateTime (p. ej. ya convertidas)', () {
      final c = CruceModelo.fromMap({...mapaHistorico(), 'fechaNacimiento': DateTime(2021, 3, 26)});
      expect(c.fechaNacimiento, DateTime(2021, 3, 26));
    });

    test('normalizarPataMarca evita "Pata Pata ..." y traduce valores viejos', () {
      expect(CruceModelo.normalizarPataMarca('Pata Derecha'), 'Pata Derecha');
      expect(CruceModelo.normalizarPataMarca('Ala Izquierda'), 'Ala Izquierda');
      expect(CruceModelo.normalizarPataMarca('Izquierda'), 'Pata Izquierda');
      expect(CruceModelo.normalizarPataMarca('Derecha'), 'Pata Derecha');
      expect(CruceModelo.normalizarPataMarca(''), 'Sin Marca / Otro');
    });
  });

  // ==================== CONTADOR DE 21 DÍAS ====================
  group('Contador de incubación (~21 días)', () {
    final pisada = DateTime(2026, 1, 20, 18, 45); // con hora: se cuenta por días calendario
    final c = cruce('c', fecha: pisada);

    test('fechaEclosionEstimada = fechaCruce + 21 días', () {
      expect(c.fechaEclosionEstimada, DateTime(2026, 2, 10));
    });

    test('días restantes en distintos momentos', () {
      expect(c.diasRestantesAl(DateTime(2026, 1, 20, 8)), 21);
      expect(c.diasRestantesAl(DateTime(2026, 1, 25)), 16);
      expect(c.diasRestantesAl(DateTime(2026, 2, 9, 23, 59)), 1);
      expect(c.diasRestantesAl(DateTime(2026, 2, 10)), 0);
      expect(c.diasRestantesAl(DateTime(2026, 2, 14)), -4, reason: 'vencida: orientativo, no error');
    });

    test('cruza cambios de mes/año y horario de verano sin desfase', () {
      final fin = cruce('c', fecha: DateTime(2025, 12, 20));
      expect(fin.fechaEclosionEstimada, DateTime(2026, 1, 10));
      expect(fin.diasRestantesAl(DateTime(2025, 12, 31)), 10);
      final marzo = cruce('c', fecha: DateTime(2026, 3, 1));
      expect(marzo.diasRestantesAl(DateTime(2026, 3, 22)), 0);
    });

    test('completados (incluidos históricos) no tienen contador', () {
      expect(cruce('c', estado: EstadoCruce.completada).diasRestantesAl(DateTime(2026, 1, 11)), isNull);
      expect(CruceModelo.fromMap(mapaHistorico()).diasRestantesAl(DateTime(2021, 3, 6)), isNull);
    });

    test('texto del contador en la lista', () {
      expect(PantallaListaCrucesTextos.contador(c, DateTime(2026, 1, 25)), startsWith('Faltan 16 días'));
      expect(PantallaListaCrucesTextos.contador(c, DateTime(2026, 2, 9)), startsWith('Falta 1 día'));
      expect(PantallaListaCrucesTextos.contador(c, DateTime(2026, 2, 10)), 'Eclosión estimada hoy');
      expect(PantallaListaCrucesTextos.contador(c, DateTime(2026, 2, 13)), 'Eclosión estimada vencida (hace 3 d)');
    });
  });

  // ==================== VALIDACIONES POR ESTADO ====================
  group('Validaciones por estado', () {
    String? validar({
      EstadoCruce estado = EstadoCruce.completada,
      int nacidos = 5,
      int muertos = 0,
      int? huevos,
      DateTime? nacimiento,
      bool exigir = false,
    }) =>
        CruceModelo.validarReglasNegocio(
          padreId: 'p', madreId: 'm', cantidadNacidos: nacidos, pollitosMuertos: muertos,
          pollitosMachos: 0, pollitosHembras: 0, estado: estado, huevosIncubados: huevos,
          fechaCruce: DateTime(2026, 1, 1), fechaNacimiento: nacimiento, exigirFechaNacimiento: exigir,
        );

    test('en postura: solo RN-04 (sin camada todavía)', () {
      expect(validar(estado: EstadoCruce.enPostura, nacidos: 0), isNull);
      expect(validar(estado: EstadoCruce.enPostura, nacidos: 0, huevos: 12), isNull);
      expect(validar(estado: EstadoCruce.enPostura, huevos: -1), isNotNull);
      expect(
        CruceModelo.validarReglasNegocio(padreId: 'p', madreId: '', cantidadNacidos: 0, pollitosMuertos: 0,
            pollitosMachos: 0, pollitosHembras: 0, estado: EstadoCruce.enPostura),
        'Selecciona Padre y Madre',
      );
    });

    test('nacidos <= huevos incubados solo si hay huevos', () {
      expect(validar(nacidos: 10), isNull, reason: 'sin huevos no hay regla nueva');
      expect(validar(nacidos: 10, huevos: 10), isNull);
      expect(validar(nacidos: 11, huevos: 10), CruceModelo.mensajeNacidosExcedidos(11, 10));
    });

    test('RN-02 sigue igual en completada', () {
      expect(validar(nacidos: 4, muertos: 5), CruceModelo.mensajeMuertosExcedidos(5, 4));
    });

    test('fecha de nacimiento: exigida solo al completar camada', () {
      expect(validar(), isNull, reason: 'histórico sin fecha de nacimiento');
      expect(validar(exigir: true), CruceModelo.mensajeFechaNacimientoRequerida);
      expect(validar(exigir: true, nacimiento: DateTime(2026, 1, 22)), isNull);
      expect(validar(nacimiento: DateTime(2025, 12, 31)), CruceModelo.mensajeNacimientoAntesDeCruce);
    });
  });

  // ==================== REGLAS DE ETAPA DE LA MADRE ====================
  group('ReglasEtapaMadre', () {
    ObtenerGallo plantel(List<Gallo> gallos) {
      final mapa = {for (final g in gallos) g.id: g};
      return (id) => mapa[id];
    }

    test('iniciar postura: guarda la etapa previa y pasa la madre a Postura', () {
      final plan = ReglasEtapaMadre.planificar(
        nuevo: cruce('c1'), cruces: const [], obtenerGallo: plantel([gallina('m1', etapa: 'Cría')]),
      );
      expect(plan.cambios, [const CambioEtapaMadre(galloId: 'm1', etapaAnterior: 'Cría', etapaNueva: 'Postura')]);
      expect(plan.cruce!.etapaPreviaMadre, 'Cría');
    });

    test('completar camada: restaura la etapa previa (o Madrilla si es null)', () {
      final madre = plantel([gallina('m1', etapa: 'Postura')]);
      final anterior = cruce('c1', etapaPrevia: 'Cría');
      final completada = cruce('c1', estado: EstadoCruce.completada, nacidos: 5, nacimiento: DateTime(2026, 2, 1));
      var plan = ReglasEtapaMadre.planificar(anterior: anterior, nuevo: completada, cruces: [anterior], obtenerGallo: madre);
      expect(plan.cambios.single.etapaNueva, 'Cría');
      expect(plan.cruce!.etapaPreviaMadre, 'Cría', reason: 'se conserva como dato histórico');

      final sinPrevia = cruce('c1');
      plan = ReglasEtapaMadre.planificar(anterior: sinPrevia, nuevo: completada, cruces: [sinPrevia], obtenerGallo: madre);
      expect(plan.cambios.single.etapaNueva, 'Madrilla');
    });

    test('eliminar un cruce en postura restaura la madre', () {
      final anterior = cruce('c1', etapaPrevia: 'Madrilla');
      final plan = ReglasEtapaMadre.planificar(
        anterior: anterior, cruces: [anterior], obtenerGallo: plantel([gallina('m1', etapa: 'Postura')]),
      );
      expect(plan.cruce, isNull);
      expect(plan.cambios.single, const CambioEtapaMadre(galloId: 'm1', etapaAnterior: 'Postura', etapaNueva: 'Madrilla'));
    });

    test('re-pisada: se permite con aviso y no se restaura hasta terminar la última', () {
      final primera = cruce('c1', etapaPrevia: 'Cría');
      final madre = plantel([gallina('m1', etapa: 'Postura')]);
      final plan = ReglasEtapaMadre.planificar(nuevo: cruce('c2'), cruces: [primera], obtenerGallo: madre);
      expect(plan.cambios, isEmpty, reason: 'ya estaba en Postura');
      expect(plan.mensajes.join(), contains('ya tenía 1 cruce(s) en postura'));
      expect(plan.cruce!.etapaPreviaMadre, 'Cría', reason: 'hereda la etapa previa real');

      final segunda = plan.cruce!;
      final completarPrimera = ReglasEtapaMadre.planificar(
        anterior: primera,
        nuevo: cruce('c1', estado: EstadoCruce.completada, nacimiento: DateTime(2026, 2, 1)),
        cruces: [primera, segunda],
        obtenerGallo: madre,
      );
      expect(completarPrimera.cambios, isEmpty);
      expect(completarPrimera.mensajes.join(), contains('sigue en Postura'));

      final eliminarSegunda = ReglasEtapaMadre.planificar(anterior: segunda, cruces: [segunda], obtenerGallo: madre);
      expect(eliminarSegunda.cambios.single.etapaNueva, 'Cría');
    });

    test('aviso previo en el formulario cuando la madre ya tiene posturas', () {
      final cruces = [cruce('c1'), cruce('c2', estado: EstadoCruce.completada)];
      expect(ReglasEtapaMadre.avisoPosturasActivas(cruces, 'm1'), contains('1 cruce en postura'));
      expect(ReglasEtapaMadre.avisoPosturasActivas(cruces, 'm1', excluirId: 'c1'), isNull);
      expect(ReglasEtapaMadre.avisoPosturasActivas(cruces, 'otra'), isNull);
      expect(ReglasEtapaMadre.avisoPosturasActivas(cruces, null), isNull);
    });

    test('no toca a la madre si el usuario ya la cambió de etapa', () {
      final anterior = cruce('c1', etapaPrevia: 'Madrilla');
      final plan = ReglasEtapaMadre.planificar(
        anterior: anterior,
        nuevo: cruce('c1', estado: EstadoCruce.completada, nacimiento: DateTime(2026, 2, 1)),
        cruces: [anterior],
        obtenerGallo: plantel([gallina('m1', etapa: 'Muda')]),
      );
      expect(plan.cambios, isEmpty);
    });

    test('madre vendida, de baja o eliminada: no se cambia su etapa y se avisa', () {
      for (final estado in ['Vendido', 'Retirado', 'Baja']) {
        final plan = ReglasEtapaMadre.planificar(
          nuevo: cruce('c1'), cruces: const [], obtenerGallo: plantel([gallina('m1', estado: estado)]),
        );
        expect(plan.cambios, isEmpty, reason: estado);
        expect(plan.mensajes.join(), contains(estado));
        expect(plan.cruce!.etapaPreviaMadre, isNull);
      }
      final eliminada = ReglasEtapaMadre.planificar(nuevo: cruce('c1'), cruces: const [], obtenerGallo: plantel([]));
      expect(eliminada.cambios, isEmpty);
      expect(eliminada.mensajes.join(), contains('ya no existe'));

      final anterior = cruce('c1', etapaPrevia: 'Madrilla');
      final liberarEliminada = ReglasEtapaMadre.planificar(anterior: anterior, cruces: [anterior], obtenerGallo: plantel([]));
      expect(liberarEliminada.cambios, isEmpty);
    });

    test('editar una postura cambiando de madre: libera la anterior y ocupa la nueva', () {
      final anterior = cruce('c1', madreId: 'm1', etapaPrevia: 'Madrilla');
      final plan = ReglasEtapaMadre.planificar(
        anterior: anterior,
        nuevo: cruce('c1', madreId: 'm2'),
        cruces: [anterior],
        obtenerGallo: plantel([gallina('m1', etapa: 'Postura'), gallina('m2', etapa: 'Pollonas')]),
      );
      expect(plan.cambios, [
        const CambioEtapaMadre(galloId: 'm1', etapaAnterior: 'Postura', etapaNueva: 'Madrilla'),
        const CambioEtapaMadre(galloId: 'm2', etapaAnterior: 'Pollonas', etapaNueva: 'Postura'),
      ]);
      expect(plan.cruce!.etapaPreviaMadre, 'Pollonas');
    });

    test('editar una postura sin cambiar de madre conserva la etapa previa y no escribe gallos', () {
      final anterior = cruce('c1', etapaPrevia: 'Cría');
      final plan = ReglasEtapaMadre.planificar(
        anterior: anterior, nuevo: cruce('c1', huevos: 12), cruces: [anterior],
        obtenerGallo: plantel([gallina('m1', etapa: 'Postura')]),
      );
      expect(plan.cambios, isEmpty);
      expect(plan.cruce!.etapaPreviaMadre, 'Cría');
    });

    test('editar un cruce histórico completado nunca cambia etapas', () {
      final historico = CruceModelo.fromMap(mapaHistorico());
      final plan = ReglasEtapaMadre.planificar(
        anterior: historico, nuevo: historico, cruces: [historico],
        obtenerGallo: plantel([gallina('m1', etapa: 'Postura')]),
      );
      expect(plan.cambios, isEmpty);
      expect(plan.mensajes, isEmpty);
    });
  });

  // ==================== PROVEEDOR (EN MEMORIA) ====================
  group('CrucesProveedor', () {
    test('ordena en RAM (más recientes primero) aunque lleguen desordenados', () {
      final prov = CrucesProveedor.enMemoria([
        cruce('a', fecha: DateTime(2020, 1, 1), estado: EstadoCruce.completada),
        cruce('b', fecha: DateTime(2026, 1, 1)),
        CruceModelo.fromMap(mapaHistorico()),
      ]);
      expect(prov.cruces.map((c) => c.id), ['b', 'viejo', 'a']);
      expect(prov.datosCargados, isTrue);
      expect(prov.crucesEnPostura.map((c) => c.id), ['b']);
      expect(prov.crucesCompletados.length, 2);
    });

    test('crear postura devuelve el cambio de etapa y guarda etapaPreviaMadre', () async {
      final prov = CrucesProveedor.enMemoria(const []);
      final madre = gallina('m1', etapa: 'Madrilla');
      final r = await prov.agregarCruce(cruce('c1'), obtenerGallo: (id) => id == 'm1' ? madre : null);
      expect(r.confirmado, isTrue);
      expect(r.cambiosEtapa.single.etapaNueva, 'Postura');
      expect(prov.obtenerCrucePorId('c1')!.etapaPreviaMadre, 'Madrilla');
    });

    test('sin obtenerGallo no se planifica ningún cambio de etapa', () async {
      final prov = CrucesProveedor.enMemoria(const []);
      final r = await prov.agregarCruce(cruce('c1'));
      expect(r.cambiosEtapa, isEmpty);
    });

    test('editar un histórico sin fecha de nacimiento NO falla', () async {
      final historico = CruceModelo.fromMap(mapaHistorico());
      final prov = CrucesProveedor.enMemoria([historico]);
      final r = await prov.actualizarCruce(historico, obtenerGallo: (_) => gallina('m1'));
      expect(r.cambiosEtapa, isEmpty);
      expect(prov.obtenerCrucePorId('viejo')!.esCamadaCompleta, isTrue);
    });

    test('completar una postura exige fecha de nacimiento', () async {
      final prov = CrucesProveedor.enMemoria([cruce('c1')]);
      await expectLater(
        prov.actualizarCruce(cruce('c1', estado: EstadoCruce.completada, nacidos: 4)),
        throwsA(predicate((e) => e.toString().contains(CruceModelo.mensajeFechaNacimientoRequerida))),
      );
      final r = await prov.actualizarCruce(
        cruce('c1', estado: EstadoCruce.completada, nacidos: 4, nacimiento: DateTime(2026, 2, 1)),
        obtenerGallo: (_) => gallina('m1', etapa: 'Postura'),
      );
      expect(r.cambiosEtapa.single.etapaNueva, 'Madrilla');
    });

    test('eliminar una postura restaura la madre', () async {
      final prov = CrucesProveedor.enMemoria([cruce('c1', etapaPrevia: 'Cría')]);
      final r = await prov.eliminarCruce('c1', obtenerGallo: (_) => gallina('m1', etapa: 'Postura'));
      expect(r.cambiosEtapa.single.etapaNueva, 'Cría');
      expect(prov.cruces, isEmpty);
    });
  });

  // ==================== DEDUPLICACIÓN / BACKUPS ====================
  group('Deduplicacion.firmaCruce (Cruces 2.0)', () {
    test('registros históricos generan la misma firma antes y después de reguardarse', () {
      final historico = CruceModelo.fromMap(mapaHistorico());
      final reguardado = CruceModelo.fromMap(historico.toMap());
      expect(Deduplicacion.firmaCruce(reguardado), Deduplicacion.firmaCruce(historico));
    });

    test('postura y camada completada de la misma pareja/fecha no son duplicados', () {
      final postura = cruce('a');
      final completada = cruce('b', estado: EstadoCruce.completada);
      expect(Deduplicacion.firmaCruce(postura), isNot(Deduplicacion.firmaCruce(completada)));
      final otraFecha = cruce('c', estado: EstadoCruce.completada, nacimiento: DateTime(2026, 2, 1));
      expect(Deduplicacion.firmaCruce(completada), isNot(Deduplicacion.firmaCruce(otraFecha)));
    });

    test('importar un backup con una postura la conserva tal cual (sin reglas de etapa)', () {
      var n = 0;
      final plan = Deduplicacion.planificarImportacion(
        uid: 'uid',
        gallosExistentes: [gallina('m1')],
        crucesExistentes: const [],
        gallosJson: const [],
        crucesJson: [cruce('c-backup').toMap(), mapaHistorico()],
        generarId: (col) => '$col-${++n}',
      );
      expect(plan.crucesNuevos.length, 2);
      expect(plan.crucesNuevos.first['estado'], 'en_postura');
      expect(plan.crucesNuevos.last.containsKey('estado'), isFalse, reason: 'el histórico no se altera');
      expect(plan.gallosNuevos, isEmpty);
    });
  });

  // ==================== PANTALLAS ====================
  group('PantallaListaCruces', () {
    testWidgets('pestañas, totales separados, contador y "Registrar nacimiento"', (tester) async {
      final hoy = DateTime.now();
      final postura = cruce('p1', fecha: DateTime(hoy.year, hoy.month, hoy.day - 5), huevos: 12);
      final historico = CruceModelo.fromMap(mapaHistorico());
      await pantallaGrande(tester, conProveedores(const PantallaListaCruces(), cruces: [postura, historico]));
      expect(tester.takeException(), isNull);

      expect(find.text('Todas (2)'), findsOneWidget);
      expect(find.text('En postura (1)'), findsOneWidget);
      expect(find.text('Completadas (1)'), findsOneWidget);
      expect(find.textContaining('Faltan 16 días'), findsOneWidget);
      expect(find.text('12 huevos'), findsOneWidget);
      expect(find.byKey(const Key('registrar-nacimiento-p1')), findsOneWidget);
      expect(find.byKey(const Key('registrar-nacimiento-viejo')), findsNothing);
      expect(find.text('5 Vivos'), findsOneWidget);

      // Totales sobre la lista completa aunque se filtre
      await tester.tap(find.text('En postura (1)'));
      await tester.pumpAndSettle();
      expect(find.text('5 Vivos'), findsNothing);
      expect(find.textContaining('Faltan 16 días'), findsOneWidget);
      final resumen = find.byKey(const Key('resumen-cruces'));
      expect(find.descendant(of: resumen, matching: find.text('2')), findsOneWidget);

      await tester.tap(find.text('Completadas (1)'));
      await tester.pumpAndSettle();
      expect(find.text('5 Vivos'), findsOneWidget);
      expect(find.textContaining('Faltan'), findsNothing);
    });

    testWidgets('en 320 px no hay overflow con una postura', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(conProveedores(const PantallaListaCruces(), cruces: [cruce('p1', fecha: DateTime.now())]));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('PantallaDetalleCruce', () {
    testWidgets('corrige "Pata Pata ..." y muestra datos viejos sin error', (tester) async {
      await pantallaGrande(tester, conProveedores(PantallaDetalleCruce(cruce: cruce('c', estado: EstadoCruce.completada, nacidos: 3))));
      expect(find.text('Pata Derecha'), findsOneWidget);
      expect(find.textContaining('Pata Pata'), findsNothing);

      final historico = CruceModelo.fromMap(mapaHistorico());
      await pantallaGrande(tester, conProveedores(PantallaDetalleCruce(cruce: historico), cruces: [historico]));
      expect(tester.takeException(), isNull);
      expect(find.text('Pata Izquierda'), findsOneWidget);
      expect(find.text('🐣 Camada completada'), findsOneWidget);
      expect(find.byKey(const Key('tarjeta-postura')), findsNothing);
      expect(find.byKey(const Key('fila-huevos')), findsNothing);
    });

    testWidgets('una postura muestra contador y acción "Registrar nacimiento"', (tester) async {
      final c = cruce('p1', fecha: DateTime.now(), etapaPrevia: 'Cría');
      await pantallaGrande(tester, conProveedores(PantallaDetalleCruce(cruce: c), cruces: [c]));
      expect(find.text('🥚 En postura'), findsOneWidget);
      expect(find.text('Faltan 21 días'), findsOneWidget);
      expect(find.byKey(const Key('detalle-registrar-nacimiento')), findsOneWidget);
      await tester.tap(find.byKey(const Key('detalle-registrar-nacimiento')));
      await tester.pumpAndSettle();
      expect(find.text('Registrar Nacimiento'), findsOneWidget);
    });
  });

  group('PantallaFormularioCruce (Cruces 2.0)', () {
    testWidgets('un cruce nuevo empieza en postura con eclosión estimada y sin conteos', (tester) async {
      await pantallaGrande(tester, conProveedores(const PantallaFormularioCruce()));
      expect(find.byKey(const Key('selector-estado')), findsOneWidget);
      expect(find.byKey(const Key('info-eclosion')), findsOneWidget);
      expect(find.text('Huevos incubados'), findsOneWidget);
      expect(find.text('Pollitos Nacidos *'), findsNothing);
      expect(find.text('GUARDAR POSTURA'), findsOneWidget);
    });

    testWidgets('aviso informativo de re-pisada al elegir una madre con postura activa', (tester) async {
      await pantallaGrande(
        tester,
        conProveedores(const PantallaFormularioCruce(), gallos: [gallo('p1'), gallina('m1', etapa: 'Postura')], cruces: [cruce('c1')]),
      );
      expect(find.byKey(const Key('aviso-repisada')), findsNothing);
      await tester.tap(find.text('Madre (Madrilla) *'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Perla (#H-m1)').last);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('aviso-repisada')), findsOneWidget);
      // No bloquea: el botón de guardar sigue habilitado
      expect(tester.widget<ElevatedButton>(find.widgetWithText(ElevatedButton, 'GUARDAR POSTURA')).onPressed, isNotNull);
    });

    testWidgets('editar un histórico completado: sin selector de estado y fecha de nacimiento opcional', (tester) async {
      final historico = CruceModelo.fromMap(mapaHistorico());
      await pantallaGrande(tester, conProveedores(PantallaFormularioCruce(cruceEditar: historico), cruces: [historico]));
      expect(find.byKey(const Key('selector-estado')), findsNothing);
      expect(find.text('Fecha de nacimiento'), findsOneWidget);
      expect(find.text('Fecha de nacimiento *'), findsNothing);
      expect(find.text('ACTUALIZAR DATOS'), findsOneWidget);
    });

    testWidgets('date picker no falla con cruces anteriores a 2020', (tester) async {
      final viejo = CruceModelo.fromMap({...mapaHistorico(), 'fechaCruce': '2017-06-15T00:00:00.000'});
      await pantallaGrande(tester, conProveedores(PantallaFormularioCruce(cruceEditar: viejo), cruces: [viejo]));
      await tester.tap(find.byKey(const Key('campo-fecha-cruce')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(DatePickerDialog), findsOneWidget);
    });

    testWidgets('registrar nacimiento de punta a punta: valida huevos y completa la camada', (tester) async {
      final postura = cruce('c1', fecha: DateTime.now().subtract(const Duration(days: 21)), huevos: 10, etapaPrevia: 'Cría');
      final crucesProv = CrucesProveedor.enMemoria([postura]);
      await pantallaGrande(
        tester,
        MultiProvider(
          providers: [
            ChangeNotifierProvider<GallosProveedor>(
                create: (_) => GallosProveedor.enMemoria([gallo('p1'), gallina('m1', etapa: 'Postura')])),
            ChangeNotifierProvider<CrucesProveedor>.value(value: crucesProv),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => Navigator.push(ctx, MaterialPageRoute(
                      builder: (_) => PantallaFormularioCruce(cruceEditar: postura, registrarNacimiento: true),
                    )),
                    child: const Text('abrir'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();

      expect(find.text('Registrar Nacimiento'), findsOneWidget);
      expect(find.text('Fecha de nacimiento *'), findsOneWidget);
      // La fecha de nacimiento se propone (hoy) y es editable
      final fechaNac = tester.widget<TextFormField>(find.widgetWithText(TextFormField, 'Fecha de nacimiento *'));
      expect(fechaNac.controller!.text, isNotEmpty);

      final nacidos = find.widgetWithText(TextFormField, 'Pollitos Nacidos *');
      await tester.enterText(nacidos, '11');
      await tester.pump();
      expect(find.text(CruceModelo.mensajeNacidosExcedidos(11, 10)), findsOneWidget);
      await tester.enterText(nacidos, '8');
      await tester.pump();
      expect(find.textContaining('no pueden superar los huevos'), findsNothing);

      await tester.tap(find.text('REGISTRAR NACIMIENTO'));
      await tester.pumpAndSettle();
      expect(find.text('abrir'), findsOneWidget, reason: 'volvió a la pantalla anterior');
      expect(find.textContaining('Nacimiento registrado'), findsOneWidget);
      expect(find.textContaining('volvió a etapa Cría'), findsOneWidget);

      final guardado = crucesProv.obtenerCrucePorId('c1')!;
      expect(guardado.esCamadaCompleta, isTrue);
      expect(guardado.cantidadPollitos, 8);
      expect(guardado.pollitosVivos, 8);
      expect(guardado.fechaNacimiento, isNotNull);
      expect(guardado.etapaPreviaMadre, 'Cría');
    });
  });

  // ==================== RENDIMIENTO: FUSIÓN DE SNAPSHOTS ====================
  group('fusionarSnapshot', () {
    test('reutiliza las instancias sin cambios (fotos ya decodificadas) y solo parsea las modificadas', () {
      final a = cruce('a');
      final b = cruce('b');
      final parseados = <String>[];
      final r = fusionarSnapshot<CruceModelo>(
        idsEnOrden: ['a', 'b', 'c'],
        idsCambiados: {'b', 'c'},
        previos: {'a': a, 'b': b},
        parsear: (id) {
          parseados.add(id);
          return cruce(id);
        },
      );
      expect(parseados, ['b', 'c']);
      expect(identical(r[0], a), isTrue, reason: 'misma instancia => MemoryImage no re-decodifica');
      expect(identical(r[1], b), isFalse);
      expect(r.map((c) => c.id), ['a', 'b', 'c']);
    });

    test('elimina los documentos que ya no están y omite los ilegibles', () {
      final r = fusionarSnapshot<CruceModelo>(
        idsEnOrden: ['b', 'x'],
        idsCambiados: {'a', 'x'},
        previos: {'a': cruce('a'), 'b': cruce('b')},
        parsear: (id) => id == 'x' ? null : cruce(id),
      );
      expect(r.map((c) => c.id), ['b']);
    });

    test('primer snapshot: todo se parsea', () {
      var n = 0;
      final r = fusionarSnapshot<CruceModelo>(
        idsEnOrden: ['a', 'b'], idsCambiados: {'a', 'b'}, previos: const {},
        parsear: (id) { n++; return cruce(id); },
      );
      expect(n, 2);
      expect(r.length, 2);
    });
  });

  group('Botón "Registrar nacimiento" en celular', () {
    for (final ancho in [320.0, 360.0, 412.0]) {
      testWidgets('se ve completo (sin "...") en ${ancho.toInt()} px', (tester) async {
        tester.view.physicalSize = Size(ancho, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(conProveedores(const PantallaListaCruces(), cruces: [cruce('p1', fecha: DateTime.now(), huevos: 12)]));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final texto = find.descendant(of: find.byKey(const Key('registrar-nacimiento-p1')), matching: find.text('Registrar nacimiento'));
        expect(texto, findsOneWidget);
        final parrafo = tester.renderObject<RenderParagraph>(texto);
        expect(parrafo.didExceedMaxLines, isFalse);
        expect(tester.widget<Text>(texto).overflow, isNot(TextOverflow.ellipsis));
        // Los botones de editar/eliminar siguen visibles
        expect(find.byIcon(Icons.edit), findsOneWidget);
        expect(find.byIcon(Icons.delete), findsOneWidget);
      });
    }
  });
}
