import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:castasoft/componentes/selector_progenitor.dart';
import 'package:castasoft/modelos/gallo_modelo.dart';

Gallo ave(
  String id, {
  String placa = '',
  String nombre = '',
  String sexo = 'Macho',
  String etapa = 'Padrote',
  String estado = 'Activo',
  String linea = 'Kelso',
}) =>
    Gallo(
      id: id, placa: placa, nombre: nombre, sexo: sexo, fechaNacimiento: DateTime(2023),
      lineaGenetica: linea, colorPluma: 'Giro', faseLunar: 'Luna llena', estado: estado, etapaVida: etapa,
    );

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  group('BuscadorProgenitores (lógica pura)', () {
    final todos = [
      ave('p1', placa: 'A7', nombre: 'Rayo', etapa: 'Padrote'),
      ave('p2', placa: 'B2', nombre: 'Ñandú', etapa: 'Cría', linea: 'Hatch'),
      ave('p3', placa: 'C9', nombre: 'Trueno', etapa: 'Padrote', estado: 'Vendido', linea: 'Sweater'),
      ave('p4', placa: 'D1', nombre: 'Viejo', etapa: 'Levante', estado: 'Baja'),
      ave('p5', placa: 'E5', nombre: 'Coloso', etapa: 'Combate', estado: 'Retirado'),
      ave('m1', placa: 'M1', nombre: 'Luna', sexo: 'Hembra', etapa: 'Madrilla'),
      ave('m2', placa: 'M2', nombre: 'Perla', sexo: 'Hembra', etapa: 'Postura', linea: 'Hatch'),
      ave('m3', placa: 'M3', nombre: 'Pollita', sexo: 'Hembra', etapa: 'Cría'),
    ];
    final padres = BuscadorProgenitores(RolProgenitor.padre, todos);
    final madres = BuscadorProgenitores(RolProgenitor.madre, todos);

    List<String> ids(List<Gallo> l) => l.map((g) => g.id).toList();

    test('normaliza tildes, ñ, mayúsculas y #', () {
      expect(BuscadorProgenitores.normalizar('Cría'), 'cria');
      expect(BuscadorProgenitores.normalizar('Ñandú'), 'nandu');
      expect(BuscadorProgenitores.normalizar('#A7'), 'a7');
    });

    test('por defecto no oculta ningún estado ni etapa del sexo requerido', () {
      expect(ids(padres.buscar()).toSet(), {'p1', 'p2', 'p3', 'p4', 'p5'});
      expect(ids(madres.buscar()).toSet(), {'m1', 'm2', 'm3'});
    });

    test('prioriza etapa recomendada y luego estado Activo', () {
      // Padrotes primero (activo antes que vendido); luego el resto
      expect(ids(padres.buscar()).take(2), ['p1', 'p3']);
      expect(ids(madres.buscar()).take(2), ['m1', 'm2']);
      expect(ids(madres.buscar()).last, 'm3');
    });

    test('busca por placa, apodo, etapa y línea (sin tildes, varios términos)', () {
      expect(ids(padres.buscar(texto: 'a7')), ['p1']);
      expect(ids(padres.buscar(texto: '#A7')), ['p1']);
      expect(ids(padres.buscar(texto: 'nandu')), ['p2']);
      expect(ids(padres.buscar(texto: 'cria')), ['p2']);
      expect(ids(padres.buscar(texto: 'sweater')), ['p3']);
      expect(ids(padres.buscar(texto: 'padrote kelso')), ['p1']);
      expect(ids(padres.buscar(texto: 'padrote hatch')), isEmpty);
      expect(ids(padres.buscar(texto: '   ')).length, 5);
    });

    test('filtros de etapa: recomendadas, etapa concreta (Cría) y Otras', () {
      expect(ids(padres.buscar(etapa: BuscadorProgenitores.etapaRecomendadas)), ['p1', 'p3']);
      expect(ids(madres.buscar(etapa: BuscadorProgenitores.etapaRecomendadas)), ['m1', 'm2']);
      expect(ids(padres.buscar(etapa: 'Cría')), ['p2']);
      // `Levante` (legada) no pertenece al catálogo del macho: cae en "Otras"
      expect(ids(padres.buscar(etapa: BuscadorProgenitores.etapaOtras)), ['p4']);
    });

    test('filtro de estado alcanza Vendido, Retirado y Baja', () {
      expect(ids(padres.buscar(estado: 'Vendido')), ['p3']);
      expect(ids(padres.buscar(estado: 'Retirado')), ['p5']);
      expect(ids(padres.buscar(estado: 'Baja')), ['p4']);
      expect(ids(padres.buscar(estado: 'Activo')).toSet(), {'p1', 'p2'});
    });
  });

  Future<void> abrirFiltros(WidgetTester tester) async {
    // En celular los filtros inician plegados; en PC ya están abiertos
    final boton = find.textContaining('Filtros');
    if (find.widgetWithText(ChoiceChip, 'Todas').evaluate().isEmpty) {
      await tester.tap(boton.first);
      await tester.pumpAndSettle();
    }
  }

  group('CampoProgenitor (widget)', () {
    final gallos = [
      ave('p1', placa: 'A7', nombre: 'Rayo'),
      ave('p2', placa: 'B2', nombre: 'Ñandú', etapa: 'Cría', linea: 'Hatch'),
      ave('p3', placa: 'C9', nombre: 'Trueno', estado: 'Vendido', linea: 'Sweater'),
      ave('m1', placa: 'M1', nombre: 'Luna', sexo: 'Hembra', etapa: 'Madrilla'),
    ];

    Future<GlobalKey<FormState>> abrir(
      WidgetTester tester, {
      String? valorId,
      String? nombreGuardado,
      List<Gallo>? lista,
      List<String?>? elegidos,
      Size tamano = const Size(360, 640),
    }) async {
      tester.view.physicalSize = tamano;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final clave = GlobalKey<FormState>();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Form(
            key: clave,
            child: CampoProgenitor(
              rol: RolProgenitor.padre,
              gallos: lista ?? gallos,
              valorId: valorId,
              nombreGuardado: nombreGuardado,
              decoration: const InputDecoration(label: Text('Padre *'), errorMaxLines: 3),
              onChanged: (id) => elegidos?.add(id),
              validator: (v) => (v == null || v.isEmpty) ? 'Selecciona el padre' : null,
            ),
          ),
        ),
      ));
      return clave;
    }

    testWidgets('lista todos los machos (Cría y Vendido incluidos) y elige uno', (tester) async {
      final elegidos = <String?>[];
      await abrir(tester, elegidos: elegidos);
      await tester.tap(find.text('Padre *'));
      await tester.pumpAndSettle();
      expect(find.text('Rayo (#A7) • Kelso'), findsOneWidget);
      expect(find.text('Ñandú (#B2) • Hatch'), findsOneWidget);
      expect(find.text('Trueno (#C9) • Sweater'), findsOneWidget);
      expect(find.text('Luna (#M1) • Kelso'), findsNothing); // solo machos
      expect(find.text('Vendido'), findsWidgets);

      await tester.tap(find.text('Trueno (#C9) • Sweater'));
      await tester.pumpAndSettle();
      expect(elegidos, ['p3']);
      expect(find.text('Trueno (#C9) • Sweater'), findsOneWidget);
    });

    testWidgets('buscador instantáneo y chips; estado vacío ofrece quitar filtros', (tester) async {
      await abrir(tester);
      await tester.tap(find.text('Padre *'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'nandu');
      await tester.pump();
      expect(find.text('Ñandú (#B2) • Hatch'), findsOneWidget);
      expect(find.text('Rayo (#A7) • Kelso'), findsNothing);
      expect(find.text('1 de 3'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '');
      await tester.pump();
      await abrirFiltros(tester);
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Vendido'));
      await tester.pump();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Vendido'));
      await tester.pump();
      expect(find.text('Trueno (#C9) • Sweater'), findsOneWidget);
      expect(find.text('Rayo (#A7) • Kelso'), findsNothing);

      await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Cría'));
      await tester.pump();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Cría'));
      await tester.pump();
      expect(find.text('Sin resultados con estos filtros'), findsOneWidget);
      await tester.ensureVisible(find.text('Quitar filtros'));
      await tester.pump();
      await tester.tap(find.text('Quitar filtros'));
      await tester.pump();
      expect(find.text('3 de 3'), findsOneWidget);
    });

    testWidgets('cerrar sin elegir conserva el valor; progenitor vendido o eliminado se conserva', (tester) async {
      final elegidos = <String?>[];
      await abrir(tester, valorId: 'p3', elegidos: elegidos);
      expect(find.text('Trueno (#C9) • Sweater'), findsOneWidget);
      await tester.tap(find.text('Trueno (#C9) • Sweater'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(10, 10)); // cierra tocando fuera
      await tester.pumpAndSettle();
      expect(elegidos, isEmpty);
      expect(find.text('Trueno (#C9) • Sweater'), findsOneWidget);

      await abrir(tester, valorId: 'ya-no-existe', nombreGuardado: 'Rayo');
      await tester.pump();
      expect(find.text('Rayo (eliminado)'), findsOneWidget);
      await tester.tap(find.text('Rayo (eliminado)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Se conservará si no eliges otro'), findsOneWidget);
    });

    testWidgets('la X quita el progenitor y deja el campo en blanco para elegir otro', (tester) async {
      final elegidos = <String?>[];
      await abrir(tester, valorId: 'p1', elegidos: elegidos);
      expect(find.text('Rayo (#A7) • Kelso'), findsOneWidget);
      await tester.tap(find.byTooltip('Quitar padre'));
      await tester.pumpAndSettle();
      expect(elegidos, [null]);
      expect(find.text('Rayo (#A7) • Kelso'), findsNothing);
      expect(find.byTooltip('Quitar padre'), findsNothing);
      expect(find.text('Selecciona el padre'), findsOneWidget);
      // Se puede volver a elegir
      await tester.tap(find.text('Padre *'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Trueno (#C9) • Sweater'));
      await tester.pumpAndSettle();
      expect(elegidos, [null, 'p3']);
    });

    testWidgets('todos los chips de etapa y estado quedan visibles (sin recortes) en 320 y 1200 px', (tester) async {
      for (final ancho in [320.0, 1200.0]) {
        await abrir(tester, tamano: Size(ancho, 640));
        await tester.tap(find.text('Padre *'));
        await tester.pumpAndSettle();
        await abrirFiltros(tester);
        // Sin "Recomendadas" (la ⭐ marca Padrote) y sin "Otras" (no hay etapas fuera de catálogo)
        for (final etapa in ['Todas', 'Cría', 'Pollos crestones', 'Muda', '⭐ Padrote', 'Combate',
                             'Todos', 'Activo', 'Vendido', 'Baja', 'Retirado']) {
          final chip = find.widgetWithText(ChoiceChip, etapa);
          expect(chip, findsOneWidget, reason: '$etapa @ $ancho');
          final caja = tester.getRect(chip);
          expect(caja.left, greaterThanOrEqualTo(0), reason: '$etapa @ $ancho');
          expect(caja.right, lessThanOrEqualTo(ancho), reason: '$etapa @ $ancho');
        }
        expect(tester.takeException(), isNull);
        await tester.tapAt(const Offset(2, 2));
        await tester.pumpAndSettle();
      }
    });

    testWidgets('no existe el chip "Recomendadas"; "Otras" solo aparece si hay etapas fuera de catálogo', (tester) async {
      await abrir(tester);
      await tester.tap(find.text('Padre *'));
      await tester.pumpAndSettle();
      await abrirFiltros(tester);
      expect(find.widgetWithText(ChoiceChip, '⭐ Recomendadas'), findsNothing);
      expect(find.widgetWithText(ChoiceChip, 'Recomendadas'), findsNothing);
      expect(find.widgetWithText(ChoiceChip, 'Otras'), findsNothing);
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();

      // Con un ejemplar de etapa antigua (Levante) "Otras" sí es necesaria
      await abrir(tester, lista: [...gallos, ave('p9', placa: 'L1', nombre: 'Viejo', etapa: 'Levante')]);
      await tester.tap(find.text('Padre *'));
      await tester.pumpAndSettle();
      await abrirFiltros(tester);
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'Otras'));
      expect(find.widgetWithText(ChoiceChip, 'Otras'), findsOneWidget);
    });

    testWidgets('validator se muestra si no hay selección', (tester) async {
      final clave = await abrir(tester);
      expect(clave.currentState!.validate(), isFalse);
      await tester.pump();
      expect(find.text('Selecciona el padre'), findsOneWidget);
    });

    testWidgets('80 ejemplares en 320 px sin overflow', (tester) async {
      final muchos = [
        for (var i = 0; i < 80; i++)
          ave('x$i', placa: 'P$i', nombre: 'Gallo muy largo número $i de la línea', etapa: i.isEven ? 'Cría' : 'Padrote',
              estado: i % 5 == 0 ? 'Retirado' : 'Activo'),
      ];
      await abrir(tester, lista: muchos, tamano: const Size(320, 640));
      await tester.tap(find.text('Padre *'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('80 de 80'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'p79');
      await tester.pump();
      expect(find.text('1 de 80'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
