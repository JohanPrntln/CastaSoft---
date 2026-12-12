import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

import 'package:castasoft/modelos/cruce_modelo.dart';
import 'package:castasoft/pantallas/pantalla_lista_cruces.dart';
import 'package:castasoft/proveedores/cruces_proveedor.dart';
import 'package:castasoft/proveedores/gallos_proveedor.dart';

CruceModelo cruce(String id, DateTime fecha, {EstadoCruce estado = EstadoCruce.completada, String padre = 'Rayo'}) =>
    CruceModelo(
      id: id, userId: 'uid', padreId: 'p', nombrePadre: padre, madreId: 'm', nombreMadre: 'Perla',
      fechaCruce: fecha, faseLunar: 'Luna llena', cantidadPollitos: 5, pollitosMuertos: 1, pollitosVivos: 4,
      pataMarca: 'Pata Derecha', detalleMarca: '', estado: estado,
    );

Future<void> abrir(WidgetTester tester, Size tamano, List<CruceModelo> cruces) async {
  tester.view.physicalSize = tamano;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MultiProvider(
    providers: [
      ChangeNotifierProvider<GallosProveedor>(create: (_) => GallosProveedor.enMemoria(const [])),
      ChangeNotifierProvider<CrucesProveedor>(create: (_) => CrucesProveedor.enMemoria(cruces)),
    ],
    child: const MaterialApp(home: PantallaListaCruces()),
  ));
  await tester.pumpAndSettle();
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  final datos = [
    cruce('a', DateTime(2026, 1, 1), padre: 'Antiguo'),
    cruce('b', DateTime(2026, 3, 1), estado: EstadoCruce.enPostura, padre: 'Medio'),
    cruce('c', DateTime(2026, 5, 1), padre: 'Reciente'),
  ];

  for (final ancho in [280.0, 320.0, 360.0, 600.0, 1200.0]) {
    testWidgets('lista de cruces a $ancho px: resumen y filtros visibles, sin overflow ni deslizar', (tester) async {
      await abrir(tester, Size(ancho, 700), datos);
      expect(tester.takeException(), isNull);

      // Resumen: 3 indicadores, sin "Pollitos vivos"
      expect(find.text('Pollitos vivos'), findsNothing);
      final resumen = find.byKey(const Key('resumen-cruces'));
      for (final t in ['Cruces', 'En postura', 'Completadas']) {
        expect(find.descendant(of: resumen, matching: find.text(t)), findsOneWidget, reason: t);
      }
      // "Completadas" en una sola línea
      expect(tester.getSize(find.descendant(of: resumen, matching: find.text('Completadas'))).height, lessThan(20));

      // Los tres botones de estado visibles dentro de la pantalla, sin SingleChildScrollView horizontal
      for (final t in ['Todas (3)', 'En postura (1)', 'Completadas (2)']) {
        final chip = find.widgetWithText(ChoiceChip, t);
        expect(chip, findsOneWidget, reason: t);
        final r = tester.getRect(chip);
        expect(r.left, greaterThanOrEqualTo(0), reason: t);
        expect(r.right, lessThanOrEqualTo(ancho), reason: t);
      }

      // Orden: un solo botón visible
      final orden = tester.getRect(find.byKey(const Key('boton-orden-cruces')));
      expect(orden.right, lessThanOrEqualTo(ancho));
      expect(find.text('Más recientes'), findsOneWidget);
      expect(find.text('Más antiguos'), findsNothing);
    });
  }

  testWidgets('en pantalla ancha el contenido queda acotado y centrado (máx. 720 px)', (tester) async {
    await abrir(tester, const Size(1600, 800), datos);
    final r = tester.getRect(find.widgetWithText(ChoiceChip, 'Todas (3)'));
    final fin = tester.getRect(find.widgetWithText(ChoiceChip, 'Completadas (2)'));
    expect(fin.right - r.left, lessThanOrEqualTo(720));
    expect((r.left + fin.right) / 2, closeTo(800, 2));
  });

  testWidgets('el botón de orden alterna recientes/antiguos y reordena la lista', (tester) async {
    await abrir(tester, const Size(360, 2400), datos);
    double y(String t) => tester.getTopLeft(find.textContaining(t).first).dy;
    expect(y('Reciente') < y('Antiguo'), isTrue);

    await tester.tap(find.byKey(const Key('boton-orden-cruces')));
    await tester.pumpAndSettle();
    expect(find.text('Más antiguos'), findsOneWidget);
    expect(y('Antiguo') < y('Reciente'), isTrue);

    await tester.tap(find.byKey(const Key('boton-orden-cruces')));
    await tester.pumpAndSettle();
    expect(find.text('Más recientes'), findsOneWidget);
  });

  testWidgets('filtrar por estado actualiza el contador y los totales no cambian', (tester) async {
    await abrir(tester, const Size(360, 700), datos);
    expect(find.text('3 cruces'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'En postura (1)'));
    await tester.pumpAndSettle();
    expect(find.text('1 cruce'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Todas (3)'), findsOneWidget);
  });
}
