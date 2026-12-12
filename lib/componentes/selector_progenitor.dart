import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import 'package:castasoft/componentes/icono_adaptativo.dart';
import 'package:castasoft/modelos/gallo_modelo.dart';

/// Rol del progenitor que se está eligiendo en un cruce.
enum RolProgenitor {
  padre('Macho', ['Padrote'], 'padre', FontAwesomeIcons.mars),
  madre('Hembra', ['Madrilla', 'Postura'], 'madre', FontAwesomeIcons.venus);

  const RolProgenitor(
      this.sexo, this.etapasRecomendadas, this.nombre, this.icono);

  /// Sexo requerido del ejemplar.
  final String sexo;

  /// Etapas habituales de reproducción: se muestran primero (nunca se ocultan las demás).
  final List<String> etapasRecomendadas;
  final String nombre;
  final FaIconData icono;
}

/// Lógica PURA (sin widgets) de búsqueda y filtrado de progenitores en RAM.
///
/// No usa ni modifica los filtros globales de `GallosProveedor`: trabaja sobre
/// una copia de la lista y cada instancia vive solo mientras el modal está abierto.
class BuscadorProgenitores {
  static const String etapaTodas = '__todas';
  static const String etapaRecomendadas = '__recomendadas';
  static const String etapaOtras = '__otras';
  static const String estadoTodos = '__todos';

  static const Map<String, String> _sinTildes = {
    'á': 'a',
    'à': 'a',
    'ä': 'a',
    'â': 'a',
    'é': 'e',
    'è': 'e',
    'ë': 'e',
    'ê': 'e',
    'í': 'i',
    'ì': 'i',
    'ï': 'i',
    'î': 'i',
    'ó': 'o',
    'ò': 'o',
    'ö': 'o',
    'ô': 'o',
    'ú': 'u',
    'ù': 'u',
    'ü': 'u',
    'û': 'u',
    'ñ': 'n',
  };

  /// Minúsculas, sin tildes/diéresis/ñ y sin `#`: "Cría" -> "cria", "#A7" -> "a7".
  static String normalizar(String texto) {
    final buffer = StringBuffer();
    for (final rune in texto.toLowerCase().runes) {
      final caracter = String.fromCharCode(rune);
      if (caracter == '#') continue;
      buffer.write(_sinTildes[caracter] ?? caracter);
    }
    return buffer.toString();
  }

  final RolProgenitor rol;

  /// Candidatos del sexo requerido (cualquier etapa y cualquier estado).
  final List<Gallo> candidatos;

  // id -> texto normalizado (apodo, placa, etapa, línea); se calcula UNA vez.
  final Map<String, String> _indice;

  BuscadorProgenitores(this.rol, List<Gallo> todos)
      : candidatos =
            todos.where((g) => g.sexo == rol.sexo).toList(growable: false),
        _indice = {};

  /// Construye el índice de forma perezosa (una sola vez por instancia).
  String _textoDe(Gallo g) => _indice.putIfAbsent(
        g.id,
        () => normalizar(
            '${g.nombre} ${g.placa} ${g.etapaVida} ${g.lineaGenetica}'),
      );

  bool esRecomendado(Gallo g) => rol.etapasRecomendadas.contains(g.etapaVida);

  /// Etapa fuera del catálogo del sexo (legadas como `Levante`, o cargadas por error).
  bool esOtraEtapa(Gallo g) =>
      !Gallo.etapasParaSexo(rol.sexo).contains(g.etapaVida);

  /// Todos los términos (separados por espacios) deben aparecer en el texto del ejemplar.
  bool coincideTexto(Gallo g, String texto) {
    final terminos =
        normalizar(texto).split(RegExp(r'\s+')).where((t) => t.isNotEmpty);
    if (terminos.isEmpty) return true;
    final indice = _textoDe(g);
    return terminos.every(indice.contains);
  }

  bool _coincideEtapa(Gallo g, String etapa) {
    switch (etapa) {
      case etapaTodas:
        return true;
      case etapaRecomendadas:
        return esRecomendado(g);
      case etapaOtras:
        return esOtraEtapa(g);
      default:
        return g.etapaVida == etapa;
    }
  }

  /// Filtra y ordena. Por defecto NO oculta nada (todas las etapas y estados):
  /// solo prioriza (recomendados primero, luego estado `Activo`, luego apodo).
  List<Gallo> buscar({
    String texto = '',
    String etapa = etapaTodas,
    String estado = estadoTodos,
  }) {
    final resultado = candidatos.where((g) {
      if (!_coincideEtapa(g, etapa)) return false;
      if (estado != estadoTodos && g.estado != estado) return false;
      return coincideTexto(g, texto);
    }).toList();

    resultado.sort((a, b) {
      final porRecomendado =
          (esRecomendado(a) ? 0 : 1).compareTo(esRecomendado(b) ? 0 : 1);
      if (porRecomendado != 0) return porRecomendado;
      final porEstado = (a.estado == 'Activo' ? 0 : 1)
          .compareTo(b.estado == 'Activo' ? 0 : 1);
      if (porEstado != 0) return porEstado;
      final porNombre =
          normalizar(a.nombreMostrar).compareTo(normalizar(b.nombreMostrar));
      if (porNombre != 0) return porNombre;
      final porPlaca = a.placa.compareTo(b.placa);
      return porPlaca != 0 ? porPlaca : a.id.compareTo(b.id);
    });
    return resultado;
  }
}

Color _colorEstado(String estado) {
  switch (estado) {
    case 'Activo':
      return const Color(0xFF10B981);
    case 'Vendido':
      return const Color(0xFF6366F1);
    case 'Baja':
      return const Color(0xFFEF4444);
    case 'Retirado':
      return const Color(0xFFF59E0B);
    default:
      return Colors.grey;
  }
}

/// Abre el selector modal. Devuelve el id elegido o `null` si se cierra sin elegir
/// (en ese caso el valor actual NO cambia).
Future<String?> mostrarSelectorProgenitor(
  BuildContext context, {
  required RolProgenitor rol,
  required List<Gallo> gallos,
  String? seleccionadoId,
  String? textoActual,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    // En pantallas anchas (PC) la hoja no se estira a todo el ancho
    constraints: const BoxConstraints(maxWidth: 640),
    builder: (_) => _HojaSelector(
      buscador: BuscadorProgenitores(rol, gallos),
      seleccionadoId: seleccionadoId,
      textoActual: textoActual,
    ),
  );
}

class _HojaSelector extends StatefulWidget {
  final BuscadorProgenitores buscador;
  final String? seleccionadoId;
  final String? textoActual;

  const _HojaSelector(
      {required this.buscador, this.seleccionadoId, this.textoActual});

  @override
  State<_HojaSelector> createState() => _HojaSelectorState();
}

class _HojaSelectorState extends State<_HojaSelector> {
  final _ctrlBusqueda = TextEditingController();
  String _texto = '';
  String _etapa = BuscadorProgenitores.etapaTodas;
  String _estado = BuscadorProgenitores.estadoTodos;
  // null = decide por ancho: plegado en celular (la lista manda), abierto en PC
  bool? _filtrosAbiertos;

  RolProgenitor get _rol => widget.buscador.rol;

  @override
  void dispose() {
    _ctrlBusqueda.dispose();
    super.dispose();
  }

  bool get _hayFiltros =>
      _texto.trim().isNotEmpty ||
      _etapa != BuscadorProgenitores.etapaTodas ||
      _estado != BuscadorProgenitores.estadoTodos;

  void _limpiarFiltros() {
    _ctrlBusqueda.clear();
    setState(() {
      _texto = '';
      _etapa = BuscadorProgenitores.etapaTodas;
      _estado = BuscadorProgenitores.estadoTodos;
    });
  }

  /// Chips en `Wrap`: se acomodan en varias líneas, así NINGUNA opción queda
  /// cortada ni oculta tras un scroll horizontal (móvil o PC).
  Widget _grupoChips(String titulo, List<(String, String)> opciones,
      String actual, ValueChanged<String> alElegir) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(titulo,
              style: const TextStyle(
                  fontSize: 12,
                  color: Colors.grey,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 0,
            children: [
              for (final (valor, etiqueta) in opciones)
                ChoiceChip(
                  label: Text(etiqueta),
                  selected: actual == valor,
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onSelected: (_) => alElegir(valor),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _avatar(Gallo g) {
    final bytes =
        g.fotoBytes; // memoizada en el modelo: sin decodificar en build
    if (bytes != null) return CircleAvatar(backgroundImage: MemoryImage(bytes));
    return CircleAvatar(
      backgroundColor: Colors.grey.shade200,
      child: IconoAdaptativo(_rol.icono, size: 16, color: Colors.blueGrey),
    );
  }

  Widget _tarjeta(Gallo g) {
    final seleccionado = g.id == widget.seleccionadoId;
    final recomendado = widget.buscador.esRecomendado(g);
    final color = _colorEstado(g.estado);
    return ListTile(
      selected: seleccionado,
      selectedTileColor: const Color(0xFF059669).withValues(alpha: 0.08),
      leading: _avatar(g),
      title: Text(g.etiquetaSelector,
          maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text('${recomendado ? '⭐ ' : ''}${g.etapaVida}'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (g.estado != 'Activo')
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: color.withValues(alpha: 0.5)),
              ),
              child: Text(g.estado,
                  style: TextStyle(
                      fontSize: 11, fontWeight: FontWeight.bold, color: color)),
            ),
          if (seleccionado)
            const Padding(
                padding: EdgeInsets.only(left: 6),
                child: Icon(Icons.check_circle, color: Color(0xFF059669))),
        ],
      ),
      onTap: () => Navigator.pop(context, g.id),
    );
  }

  @override
  Widget build(BuildContext context) {
    final buscador = widget.buscador;
    final resultados =
        buscador.buscar(texto: _texto, etapa: _etapa, estado: _estado);
    final idActual = widget.seleccionadoId;
    final abiertos =
        _filtrosAbiertos ?? MediaQuery.sizeOf(context).width >= 600;
    final filtrosActivos = (_etapa != BuscadorProgenitores.etapaTodas ? 1 : 0) +
        (_estado != BuscadorProgenitores.estadoTodos ? 1 : 0);
    final actualFueraDeLista = idActual != null &&
        idActual.isNotEmpty &&
        !buscador.candidatos.any((g) => g.id == idActual);

    // Sin chip "Recomendadas": las etapas reproductivas llevan ⭐ y siguen
    // saliendo primero en los resultados. "Otras" (etapas antiguas como
    // Levante/Descanso o fuera del catálogo del sexo) solo aparece si hay
    // ejemplares así, o si ya estaba elegida (para no dejarla huérfana).
    final hayOtras = buscador.candidatos.any(buscador.esOtraEtapa);
    final opcionesEtapa = <(String, String)>[
      (BuscadorProgenitores.etapaTodas, 'Todas'),
      for (final e in Gallo.etapasParaSexo(_rol.sexo))
        (e, _rol.etapasRecomendadas.contains(e) ? '⭐ $e' : e),
      if (hayOtras || _etapa == BuscadorProgenitores.etapaOtras)
        (BuscadorProgenitores.etapaOtras, 'Otras'),
    ];
    final opcionesEstado = <(String, String)>[
      (BuscadorProgenitores.estadoTodos, 'Todos'),
      for (final e in Gallo.estadosValidos) (e, e),
    ];

    return LayoutBuilder(builder: (context, c) {
      final inset = MediaQuery.viewInsetsOf(context).bottom;
      final alto =
          math.max(0.0, math.min(c.maxHeight * 0.9, c.maxHeight - inset));
      return Padding(
        padding: EdgeInsets.only(bottom: inset),
        child: SizedBox(
          height: alto,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Elegir ${_rol.nombre} (${_rol.sexo})',
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                TextField(
                  controller: _ctrlBusqueda,
                  decoration: InputDecoration(
                    hintText: 'Buscar por placa, apodo, etapa o línea…',
                    hintMaxLines: 2,
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _texto.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Borrar búsqueda',
                            icon: const Icon(Icons.close),
                            onPressed: () {
                              _ctrlBusqueda.clear();
                              setState(() => _texto = '');
                            },
                          ),
                    isDense: true,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                  onChanged: (v) => setState(() => _texto = v),
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    TextButton.icon(
                      onPressed: () =>
                          setState(() => _filtrosAbiertos = !abiertos),
                      icon: Icon(
                          abiertos ? Icons.expand_less : Icons.filter_list,
                          size: 18),
                      label: Text(filtrosActivos == 0
                          ? 'Filtros'
                          : 'Filtros ($filtrosActivos)'),
                    ),
                    const Spacer(),
                    Flexible(
                      child: Text(
                          '${resultados.length} de ${buscador.candidatos.length}',
                          style: const TextStyle(
                              fontSize: 12, color: Colors.grey)),
                    ),
                  ],
                ),
                Expanded(
                  child: CustomScrollView(
                    slivers: [
                      SliverToBoxAdapter(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (abiertos) ...[
                              _grupoChips('Etapa', opcionesEtapa, _etapa,
                                  (v) => setState(() => _etapa = v)),
                              _grupoChips('Estado', opcionesEstado, _estado,
                                  (v) => setState(() => _estado = v)),
                              if (filtrosActivos > 0)
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: TextButton(
                                    onPressed: () => setState(() {
                                      _etapa = BuscadorProgenitores.etapaTodas;
                                      _estado =
                                          BuscadorProgenitores.estadoTodos;
                                    }),
                                    child: const Text('Restablecer filtros'),
                                  ),
                                ),
                            ],
                            if (actualFueraDeLista)
                              Container(
                                width: double.infinity,
                                margin: const EdgeInsets.only(top: 6),
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: Colors.amber.shade50,
                                  borderRadius: BorderRadius.circular(8),
                                  border:
                                      Border.all(color: Colors.amber.shade300),
                                ),
                                child: Text(
                                  'Actual: ${widget.textoActual ?? 'Desconocido'}. Se conservará si no eliges otro.',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                            const Divider(height: 16),
                          ],
                        ),
                      ),
                      if (resultados.isEmpty)
                        SliverToBoxAdapter(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  buscador.candidatos.isEmpty
                                      ? 'Aún no tienes ${_rol.sexo == 'Macho' ? 'machos' : 'hembras'} registrados'
                                      : 'Sin resultados con estos filtros',
                                  style: const TextStyle(color: Colors.grey),
                                  textAlign: TextAlign.center,
                                ),
                                if (_hayFiltros &&
                                    buscador.candidatos.isNotEmpty)
                                  TextButton(
                                      onPressed: _limpiarFiltros,
                                      child: const Text('Quitar filtros')),
                              ],
                            ),
                          ),
                        )
                      else
                        SliverList.builder(
                          itemCount: resultados.length,
                          itemBuilder: (_, i) => _tarjeta(resultados[i]),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    });
  }
}

/// Campo de formulario que reemplaza al desplegable de Padre/Madre: muestra el
/// progenitor elegido y abre el selector modal al tocarlo. Conserva el valor
/// (por id) aunque el ejemplar ya no exista o no cumpla ningún filtro.
class CampoProgenitor extends FormField<String> {
  CampoProgenitor({
    super.key,
    required RolProgenitor rol,
    required List<Gallo> gallos,
    required InputDecoration decoration,
    required ValueChanged<String?> onChanged,
    String? valorId,
    String? nombreGuardado,
    super.validator,
  }) : super(
          initialValue: valorId,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          builder: (FormFieldState<String> state) {
            final id = state.value;
            final tieneValor = id != null && id.isNotEmpty;
            Gallo? actual;
            if (tieneValor) {
              for (final g in gallos) {
                if (g.id == id) {
                  actual = g;
                  break;
                }
              }
            }
            final guardado = nombreGuardado?.trim() ?? '';
            final texto = !tieneValor
                ? null
                : (actual?.etiquetaSelector ??
                    '${guardado.isEmpty ? 'Desconocido' : guardado} (eliminado)');

            Future<void> abrir() async {
              final elegido = await mostrarSelectorProgenitor(
                state.context,
                rol: rol,
                gallos: gallos,
                seleccionadoId: id,
                textoActual: texto,
              );
              if (elegido == null || !state.mounted) return;
              state.didChange(elegido);
              onChanged(elegido);
            }

            void quitar() {
              state.didChange(null);
              onChanged(null);
            }

            return Semantics(
              button: true,
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: abrir,
                child: InputDecorator(
                  isEmpty: !tieneValor,
                  decoration: decoration.copyWith(
                    errorText: state.errorText,
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (tieneValor)
                          IconButton(
                            tooltip: 'Quitar ${rol.nombre}',
                            icon: const Icon(Icons.close, size: 20),
                            visualDensity: VisualDensity.compact,
                            onPressed: quitar,
                          ),
                        const Icon(Icons.arrow_drop_down),
                        const SizedBox(width: 8),
                      ],
                    ),
                  ),
                  child: texto == null
                      ? const SizedBox(height: 20)
                      : Text(texto,
                          maxLines: 2, overflow: TextOverflow.ellipsis),
                ),
              ),
            );
          },
        );
}
