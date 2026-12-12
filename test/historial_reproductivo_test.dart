import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import 'package:castasoft/modelos/cruce_modelo.dart';
import 'package:castasoft/modelos/gallo_modelo.dart';
import 'package:castasoft/modelos/historial_reproductivo.dart';
import 'package:castasoft/pantallas/pantalla_detalle_cruce.dart';
import 'package:castasoft/pantallas/pantalla_detalle_gallo.dart';
import 'package:castasoft/pantallas/pantalla_formulario_cruce.dart';
import 'package:castasoft/proveedores/cruces_proveedor.dart';
import 'package:castasoft/proveedores/gallos_proveedor.dart';
import 'package:castasoft/servicios/deduplicacion.dart';

// ==================== FÁBRICAS ====================

Gallo ejemplar(String id, {String sexo = 'Macho', String etapa = 'Padrote', String nombre = 'Rayo', String? placa}) => Gallo(
      id: id, placa: placa ?? 'P-$id', nombre: nombre, sexo: sexo, fechaNacimiento: DateTime(2022),
      lineaGenetica: 'Kelso', colorPluma: 'Giro', faseLunar: 'Luna llena', estado: 'Activo', etapaVida: etapa,
    );

CruceModelo cruce(
  String id, {
  String padreId = 'p1',
  String madreId = 'm1',
  String nombrePadre = 'Rayo',
  String nombreMadre = 'Perla',
  DateTime? fecha,
  EstadoCruce estado = EstadoCruce.completada,
  int nacidos = 0,
  int muertos = 0,
  DateTime? nacimiento,
  String? notas,
  bool fechaRegistrada = true,
}) =>
    CruceModelo(
      id: id, userId: 'uid', padreId: padreId, nombrePadre: nombrePadre, madreId: madreId, nombreMadre: nombreMadre,
      fechaCruce: fecha ?? DateTime(2026, 1, 10), fechaCruceRegistrada: fechaRegistrada, faseLunar: 'Luna llena',
      cantidadPollitos: nacidos, pollitosMuertos: muertos, pollitosVivos: nacidos - muertos,
      pataMarca: 'Pata Derecha', detalleMarca: '', estado: estado, fechaNacimiento: nacimiento, notas: notas,
    );

Map<String, dynamic> mapaSinFecha() => {
      'id': 'antiguo', 'userId': 'uid', 'padreId': 'p1', 'nombrePadre': 'Rayo', 'madreId': 'm1',
      'nombreMadre': 'Perla', 'faseLunar': 'Llena', 'cantidadPollitos': 4, 'pollitosMuertos': 1,
      'pollitosVivos': 3, 'pataMarca': 'Izquierda', 'detalleMarca': '',
    };

Widget app(Widget hijo, {required CrucesProveedor cruces, List<Gallo> gallos = const []}) => MultiProvider(
      providers: [
        ChangeNotifierProvider<GallosProveedor>(create: (_) => GallosProveedor.enMemoria(gallos)),
        ChangeNotifierProvider<CrucesProveedor>.value(value: cruces),
      ],
      child: MaterialApp(home: hijo),
    );

/// [asentar] en `false` cuando hay un indicador de carga animado (nunca se asienta).
Future<void> montar(WidgetTester tester, Widget widget, {Size tamano = const Size(1200, 3200), bool asentar = true}) async {
  tester.view.physicalSize = tamano;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(widget);
  if (asentar) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
}

final _seccion = find.byKey(const Key('seccion-historial-reproductivo'));

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  // ==================== LÓGICA PURA ====================
  group('HistorialReproductivo.calcular', () {
    test('filtra padre o madre, ignora ajenos y ordena del más reciente al más antiguo', () {
      final cruces = [
        cruce('viejo', padreId: 'g', fecha: DateTime(2023, 5, 1), nacidos: 3),
        cruce('ajeno', padreId: 'otro', madreId: 'otra'),
        cruce('nuevo', madreId: 'g', padreId: 'p9', fecha: DateTime(2026, 3, 1)),
        cruce('medio', padreId: 'g', fecha: DateTime(2025, 1, 1)),
        cruce('sinFecha', padreId: 'g', fecha: CruceModelo.fechaSinRegistrar, fechaRegistrada: false),
      ];
      final h = HistorialReproductivo.calcular('g', cruces);

      expect(h.entradas.map((e) => e.cruce.id), ['nuevo', 'medio', 'viejo', 'sinFecha']);
      expect(h.entradas.first.rol, RolReproductivo.madre);
      expect(h.entradas.first.parejaId, 'p9');
      expect(h.entradas.first.nombreParejaGuardado, 'Rayo');
      expect(h.entradas[1].rol, RolReproductivo.padre);
      expect(h.entradas[1].parejaId, 'm1');
      expect(h.entradas[1].rolPareja, RolReproductivo.madre);
    });

    test('resumen: cruces, camadas, nacidos, vivos y en postura', () {
      final cruces = [
        cruce('a', padreId: 'g', nacidos: 6, muertos: 1),
        cruce('b', padreId: 'g', nacidos: 4, muertos: 0),
        cruce('c', padreId: 'g', estado: EstadoCruce.enPostura),
        // Dato inconsistente heredado: más muertos que nacidos => 0 vivos, no negativo
        cruce('d', madreId: 'g', nacidos: 2, muertos: 5),
        cruce('x', padreId: 'otro', nacidos: 99),
      ];
      final r = HistorialReproductivo.calcular('g', cruces).resumen;
      expect(
        r,
        const ResumenReproductivo(totalCruces: 4, camadasCompletadas: 3, enPostura: 1, nacidos: 12, vivos: 9),
      );
    });

    test('sin cruces o con id vacío devuelve el historial vacío', () {
      expect(HistorialReproductivo.calcular('g', const []).estaVacio, isTrue);
      // Cruces antiguos sin progenitor (id '') nunca se asignan a nadie
      final h = HistorialReproductivo.calcular('', [cruce('a', padreId: '', madreId: '')]);
      expect(h.estaVacio, isTrue);
      expect(h.resumen, ResumenReproductivo.vacio);
    });

    test('mismo ejemplar como padre y madre (error de captura) se cuenta una vez', () {
      final h = HistorialReproductivo.calcular('g', [cruce('a', padreId: 'g', madreId: 'g', nacidos: 2)]);
      expect(h.entradas, hasLength(1));
      expect(h.resumen.totalCruces, 1);
    });

    test('empates de fecha: orden estable por id', () {
      final f = DateTime(2025, 6, 1);
      final h = HistorialReproductivo.calcular('g', [cruce('b', padreId: 'g', fecha: f), cruce('a', padreId: 'g', fecha: f)]);
      expect(h.entradas.map((e) => e.cruce.id), ['a', 'b']);
    });

    test('debeMostrarse: etapas reproductivas o con cruces; pollos jóvenes sin historial no', () {
      for (final etapa in ['Padrote', 'Madrilla', 'Postura']) {
        expect(HistorialReproductivo.debeMostrarse(ejemplar('g', etapa: etapa), totalCruces: 0), isTrue, reason: etapa);
      }
      for (final etapa in ['Cría', 'Pollos crestones', 'Pollonas', 'Combate', 'Muda']) {
        expect(HistorialReproductivo.debeMostrarse(ejemplar('g', etapa: etapa), totalCruces: 0), isFalse, reason: etapa);
      }
      expect(HistorialReproductivo.debeMostrarse(ejemplar('g', etapa: 'Cría'), totalCruces: 1), isTrue);
    });

    test('CrucesProveedor.historialDeGallo refleja cada snapshot', () {
      final prov = CrucesProveedor.enMemoria(const [], datosCargados: false);
      expect(prov.datosCargados, isFalse);
      expect(prov.historialDeGallo('g').estaVacio, isTrue);

      prov.simularSnapshotEnMemoria([cruce('a', padreId: 'g', nacidos: 3)]);
      expect(prov.datosCargados, isTrue);
      expect(prov.historialDeGallo('g').resumen.nacidos, 3);
    });

    test('textoEstado: días orientativos en postura y resultado en completada', () {
      final hoy = DateTime(2026, 1, 15);
      String estado(DateTime pisada) =>
          SeccionHistorialReproductivo.textoEstado(cruce('a', estado: EstadoCruce.enPostura, fecha: pisada), hoy: hoy);
      expect(estado(DateTime(2026, 1, 10)), 'En postura · faltan ~16 días');
      expect(estado(DateTime(2025, 12, 26)), 'En postura · falta ~1 día');
      expect(estado(DateTime(2025, 12, 25)), 'En postura · eclosión estimada hoy');
      expect(estado(DateTime(2025, 12, 20)), 'En postura · eclosión estimada vencida (hace 5 d)');
      expect(SeccionHistorialReproductivo.textoEstado(cruce('b', nacidos: 6, muertos: 1)), 'Completada · 6 nacidos / 5 vivos');
    });
  });

  // ==================== DEUDA FASE 2: documentos sin fechaCruce ====================
  group('Cruces antiguos sin fechaCruce', () {
    test('se leen con fecha estable "sin registrar", sin inventar "hoy"', () {
      final c = CruceModelo.fromMap(mapaSinFecha());
      expect(c.fechaCruceRegistrada, isFalse);
      expect(c.fechaCruceConocida, isNull);
      expect(c.fechaCruce, CruceModelo.fechaSinRegistrar);
      expect(c.esCamadaCompleta, isTrue);
      expect(c.validar(), isNull);
      // Ida y vuelta: el campo sigue ausente (null), nunca se persiste 1970
      expect(c.toMap()['fechaCruce'], isNull);
      expect(CruceModelo.fromMap(c.toMap()).fechaCruceRegistrada, isFalse);
      // Los cruces con fecha no cambian
      expect(CruceModelo.fromMap({...mapaSinFecha(), 'fechaCruce': '2021-03-05T00:00:00.000'}).fechaCruceRegistrada, isTrue);
    });

    test('firmaCruce es estable entre lecturas (el mismo backup no se duplica)', () {
      final a = Deduplicacion.firmaCruce(CruceModelo.fromMap(mapaSinFecha()));
      final b = Deduplicacion.firmaCruce(CruceModelo.fromMap(mapaSinFecha()));
      expect(a, b);
      expect(a, contains('|sin-fecha|'));
      final plan = Deduplicacion.planificarImportacion(
        uid: 'uid',
        gallosExistentes: const [],
        crucesExistentes: [CruceModelo.fromMap({...mapaSinFecha(), 'id': 'otroId'})],
        gallosJson: const [],
        crucesJson: [mapaSinFecha()],
        generarId: (_) => 'nuevo',
      );
      expect(plan.crucesNuevos, isEmpty);
    });

    testWidgets('editar y guardar en el formulario conserva la fecha como "sin registrar"', (tester) async {
      final viejo = CruceModelo.fromMap(mapaSinFecha());
      final prov = CrucesProveedor.enMemoria([viejo]);
      await montar(
        tester,
        app(
          Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () => Navigator.push(
                    ctx, MaterialPageRoute(builder: (_) => PantallaFormularioCruce(cruceEditar: viejo))),
                child: const Text('abrir'),
              ),
            ),
          ),
          cruces: prov,
          gallos: [ejemplar('p1'), ejemplar('m1', sexo: 'Hembra', etapa: 'Madrilla', nombre: 'Perla')],
        ),
      );
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();

      expect(find.text('Fecha del cruce (pisada) · sin registrar'), findsOneWidget);
      final campo = tester.widget<TextFormField>(find.byKey(const Key('campo-fecha-cruce')));
      expect(campo.controller!.text, isEmpty);

      await tester.tap(find.text('ACTUALIZAR DATOS'));
      await tester.pumpAndSettle();
      expect(find.text('abrir'), findsOneWidget, reason: 'guardó y volvió');
      final guardado = prov.obtenerCrucePorId('antiguo')!;
      expect(guardado.fechaCruceRegistrada, isFalse);
      expect(guardado.toMap()['fechaCruce'], isNull);
    });

    test('una postura sin fecha no muestra contador absurdo', () {
      final c = CruceModelo.fromMap({...mapaSinFecha(), 'estado': 'en_postura'});
      expect(c.diasRestantesAl(DateTime(2026, 1, 1)), isNull);
    });
  });

  // ==================== WIDGET: FICHA DEL EJEMPLAR ====================
  group('PantallaDetalleGallo · Historial reproductivo', () {
    final padre = ejemplar('p1', nombre: 'Rayo', placa: 'A7');
    final madre = ejemplar('m1', sexo: 'Hembra', etapa: 'Madrilla', nombre: 'Perla', placa: 'H3');

    testWidgets('mientras carga muestra "Cargando historial…", nunca "sin cruces" falso', (tester) async {
      final prov = CrucesProveedor.enMemoria(const [], datosCargados: false);
      await montar(tester, app(PantallaDetalleGallo(gallo: madre), cruces: prov, gallos: [padre, madre]), asentar: false);

      expect(find.byKey(const Key('historial-cargando')), findsOneWidget);
      expect(find.text('Cargando historial…'), findsOneWidget);
      expect(find.byKey(const Key('historial-vacio')), findsNothing);

      // Llega el snapshot vacío: ahora sí "sin cruces"
      prov.simularSnapshotEnMemoria(const []);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('historial-cargando')), findsNothing);
      expect(find.text('Sin cruces registrados todavía.'), findsOneWidget);

      // Se registra un cruce (tiempo real): aparece sin reabrir la ficha
      prov.simularSnapshotEnMemoria([cruce('c1', nacidos: 6, muertos: 1)]);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('historial-vacio')), findsNothing);
      expect(find.byKey(const Key('historial-cruce-c1')), findsOneWidget);
    });

    testWidgets('error de lectura antes del primer snapshot: aviso, no "sin cruces"', (tester) async {
      final prov = CrucesProveedor.enMemoria(const [], datosCargados: false);
      await montar(tester, app(PantallaDetalleGallo(gallo: madre), cruces: prov), asentar: false);
      prov.simularSnapshotEnMemoria(const [], error: Exception('sin red'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('historial-error')), findsOneWidget);
      expect(find.byKey(const Key('historial-vacio')), findsNothing);
    });

    testWidgets('pollo joven sin cruces: la sección no aparece (ni cargando)', (tester) async {
      final pollo = ejemplar('x', etapa: 'Cría');
      final prov = CrucesProveedor.enMemoria(const [], datosCargados: false);
      await montar(tester, app(PantallaDetalleGallo(gallo: pollo), cruces: prov));
      expect(_seccion, findsNothing);
      prov.simularSnapshotEnMemoria([cruce('ajeno', padreId: 'otro')]);
      await tester.pumpAndSettle();
      expect(_seccion, findsNothing);
    });

    testWidgets('ejemplar no reproductivo con cruces sí muestra su historial', (tester) async {
      final enCria = ejemplar('p1', etapa: 'Combate');
      final prov = CrucesProveedor.enMemoria([cruce('c1', nacidos: 2)]);
      await montar(tester, app(PantallaDetalleGallo(gallo: enCria), cruces: prov));
      expect(_seccion, findsOneWidget);
      expect(find.byKey(const Key('historial-cruce-c1')), findsOneWidget);
    });

    testWidgets('cada ítem muestra rol, pareja, fechas, estado y notas; resumen correcto', (tester) async {
      final hoy = DateTime.now();
      final pisadaPostura = DateTime(hoy.year, hoy.month, hoy.day - 5);
      final prov = CrucesProveedor.enMemoria([
        cruce('c1', fecha: DateTime(2025, 2, 1), nacimiento: DateTime(2025, 2, 22), nacidos: 6, muertos: 1,
            notas: 'Camada fuerte, buen plumaje'),
        cruce('c2', fecha: pisadaPostura, estado: EstadoCruce.enPostura),
        cruce('c3', madreId: 'borrada', nombreMadre: 'Luna (antigua)', fecha: DateTime(2024, 1, 1), nacidos: 3),
      ]);
      await montar(tester, app(PantallaDetalleGallo(gallo: padre), cruces: prov, gallos: [padre, madre]));

      // Resumen
      expect(find.text('3 cruces'), findsOneWidget);
      expect(find.text('2 camadas'), findsOneWidget);
      expect(find.text('9 nacidos'), findsOneWidget);
      expect(find.text('8 vivos'), findsOneWidget);
      expect(find.text('1 en postura'), findsOneWidget);

      // Rol y pareja (placa/nombre vigente o nombre guardado si ya no existe)
      expect(find.text('Padre'), findsWidgets);
      expect(find.text('Madre: Perla (#H3)'), findsNWidgets(2));
      expect(find.text('Madre: Luna (antigua)'), findsOneWidget);

      // Fechas y estado
      expect(find.textContaining('Nació'), findsOneWidget);
      expect(find.text('Completada · 6 nacidos / 5 vivos'), findsOneWidget);
      expect(find.text('En postura · faltan ~16 días'), findsOneWidget);
      expect(find.text('Camada fuerte, buen plumaje'), findsOneWidget);

      // Orden: más reciente primero (c2 postura, c1, c3)
      final y = [for (final id in ['c2', 'c1', 'c3']) tester.getTopLeft(find.byKey(Key('historial-cruce-$id'))).dy];
      expect(y[0] < y[1] && y[1] < y[2], isTrue);
    });

    testWidgets('tocar un cruce abre el detalle por id y nunca muestra datos obsoletos', (tester) async {
      final prov = CrucesProveedor.enMemoria([cruce('c1', nacidos: 6, muertos: 1, notas: 'Versión 1')]);
      await montar(tester, app(PantallaDetalleGallo(gallo: madre), cruces: prov, gallos: [padre, madre]));

      await tester.tap(find.byKey(const Key('historial-cruce-c1')));
      await tester.pumpAndSettle();

      final detalle = tester.widget<PantallaDetalleCruce>(find.byType(PantallaDetalleCruce));
      expect(detalle.cruceId, 'c1');
      expect(detalle.cruceInicial, isNull); // solo id, sin instantánea
      expect(find.text('Versión 1'), findsOneWidget);

      // Se edita el cruce (p. ej. desde otro dispositivo): el detalle se actualiza
      prov.simularSnapshotEnMemoria([cruce('c1', nacidos: 8, muertos: 0, notas: 'Versión 2')]);
      await tester.pumpAndSettle();
      expect(find.text('Versión 1'), findsNothing);
      expect(find.text('Versión 2'), findsOneWidget);

      // Al volver, la ficha también refleja el cambio
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Completada · 8 nacidos / 8 vivos'), findsOneWidget);
    });

    testWidgets('a 320 px no hay overflow', (tester) async {
      final prov = CrucesProveedor.enMemoria([
        cruce('c1', nombreMadre: 'Nombre de madre larguísimo para probar el ajuste', madreId: 'zz', nacidos: 12, muertos: 2,
            notas: 'Notas muy largas ' * 10),
        cruce('c2', estado: EstadoCruce.enPostura, fecha: DateTime.now()),
      ]);
      await montar(tester, app(PantallaDetalleGallo(gallo: padre), cruces: prov), tamano: const Size(320, 4000));
      expect(tester.takeException(), isNull);
      expect(_seccion, findsOneWidget);
    });
  });

  // ==================== WIDGET: DETALLE DEL CRUCE POR ID ====================
  group('PantallaDetalleCruce.porId', () {
    testWidgets('antes del primer snapshot muestra carga y luego el cruce', (tester) async {
      final prov = CrucesProveedor.enMemoria(const [], datosCargados: false);
      tester.view.physicalSize = const Size(1200, 3200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(app(const PantallaDetalleCruce.porId(cruceId: 'c1'), cruces: prov));
      await tester.pump();
      expect(find.byKey(const Key('detalle-cruce-cargando')), findsOneWidget);

      prov.simularSnapshotEnMemoria([cruce('c1', nacidos: 4)]);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('detalle-cruce-cargando')), findsNothing);
      expect(find.text('Rayo x Perla'), findsOneWidget);
    });

    testWidgets('cruce inexistente (eliminado): mensaje, sin crash', (tester) async {
      final prov = CrucesProveedor.enMemoria([cruce('otro')]);
      await montar(tester, app(const PantallaDetalleCruce.porId(cruceId: 'c1'), cruces: prov));
      expect(find.byKey(const Key('detalle-cruce-no-encontrado')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('cruce antiguo sin fecha: "Fecha no registrada", nunca 1970', (tester) async {
      final viejo = CruceModelo.fromMap(mapaSinFecha());
      final prov = CrucesProveedor.enMemoria([viejo]);
      await montar(tester, app(const PantallaDetalleCruce.porId(cruceId: 'antiguo'), cruces: prov));
      expect(find.text('Fecha no registrada'), findsOneWidget);
      expect(find.textContaining('1970'), findsNothing);
    });
  });
}
