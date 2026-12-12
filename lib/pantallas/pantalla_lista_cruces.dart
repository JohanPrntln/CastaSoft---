import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';
import 'package:castasoft/modelos/cruce_modelo.dart';
import 'package:castasoft/proveedores/cruces_proveedor.dart';
import 'package:castasoft/proveedores/gallos_proveedor.dart';
import 'package:castasoft/pantallas/pantalla_formulario_cruce.dart';
import 'package:castasoft/pantallas/pantalla_detalle_cruce.dart';

/// Textos de la lista de cruces (funciones puras, testeables).
class PantallaListaCrucesTextos {
  /// Texto orientativo del contador de incubación (~21 días). Nunca es error.
  static String contador(CruceModelo c, DateTime hoy) {
    final dias = c.diasRestantesAl(hoy);
    if (dias == null) return '';
    final fecha = DateFormat('dd MMM').format(c.fechaEclosionEstimada);
    if (dias > 1) return 'Faltan $dias días ≈ $fecha';
    if (dias == 1) return 'Falta 1 día ≈ $fecha';
    if (dias == 0) return 'Eclosión estimada hoy';
    return 'Eclosión estimada vencida (hace ${-dias} d)';
  }
}

class PantallaListaCruces extends StatefulWidget {
  const PantallaListaCruces({super.key});

  @override
  State<PantallaListaCruces> createState() => _PantallaListaCrucesState();
}

class _PantallaListaCrucesState extends State<PantallaListaCruces> {
  final Color _colorTema = const Color(0xFF059669);
  final TextEditingController _buscarCtrl = TextEditingController();
  String _filtroTexto = '';
  
  // Variable para controlar el chip activo
  bool _ordenMasReciente = true; // True = Recientes, False = Antiguos

  /// Filtro por estado: `null` = Todas.
  EstadoCruce? _filtroEstado;

  // La lista se mantiene sola con el stream en tiempo real de CrucesProveedor
  // (ya no hace falta `cargarCruces()` al abrir la pantalla).

  @override
  void dispose() {
    _buscarCtrl.dispose();
    super.dispose();
  }

  void _registrarNacimiento(CruceModelo c) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => PantallaFormularioCruce(cruceEditar: c, registrarNacimiento: true)),
    );
  }

  void _mostrarImagenGrande(BuildContext context, Uint8List bytes) {
    showDialog(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.9),
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: EdgeInsets.zero,
        child: Stack(
          alignment: Alignment.topRight,
          children: [
            Center(
              child: InteractiveViewer(
                panEnabled: true, minScale: 0.5, maxScale: 4,
                child: Image.memory(bytes, fit: BoxFit.contain),
              ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(20.0),
                child: IconButton(icon: const Icon(Icons.close, color: Colors.white, size: 30), onPressed: () => Navigator.pop(ctx)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _confirmarEliminar(BuildContext context, String id, String titulo) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Eliminar Cruce?'),
        content: Text('Se borrará permanentemente el registro de "$titulo".'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar', style: TextStyle(color: Colors.grey))),
          TextButton(
            onPressed: () async {
              // Se capturan antes del await (contexto asíncrono seguro)
              final crucesProv = context.read<CrucesProveedor>();
              final gallosProv = context.read<GallosProveedor>();
              final messenger = ScaffoldMessenger.of(context);
              Navigator.pop(ctx);
              try {
                // Si estaba en postura, la madre vuelve a su etapa previa (mismo lote)
                final resultado = await crucesProv.eliminarCruce(id, obtenerGallo: gallosProv.obtenerGalloPorId);
                messenger.showSnackBar(SnackBar(content: Text([
                  resultado.confirmado
                      ? 'Cruce eliminado'
                      : 'Cruce eliminado sin conexión: se sincronizará al volver el internet',
                  ...resultado.mensajes,
                ].join('\n'))));
              } catch (e) {
                messenger.showSnackBar(SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red));
              }
            }, 
            child: const Text('ELIMINAR', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold))
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final crucesProv = context.watch<CrucesProveedor>();
    final todosLosCruces = crucesProv.cruces;
    final cargando = crucesProv.cargando;
    final hoy = DateTime.now();

    // Totales sobre la lista COMPLETA (no la filtrada)
    final totalPostura = todosLosCruces.where((c) => c.estaEnPostura).length;
    final totalCompletadas = todosLosCruces.length - totalPostura;

    // 1. FILTRADO POR ESTADO Y TEXTO
    final texto = _filtroTexto.toLowerCase();
    var listaFinal = todosLosCruces.where((c) {
      if (_filtroEstado != null && c.estado != _filtroEstado) return false;
      return c.nombrePadre.toLowerCase().contains(texto) ||
             c.nombreMadre.toLowerCase().contains(texto) ||
             c.detalleMarca.toLowerCase().contains(texto);
    }).toList();

    // 2. ORDENAMIENTO (en RAM: Firestore ya no ordena para no excluir cruces antiguos)
    listaFinal.sort((a, b) {
      if (_ordenMasReciente) {
        return b.fechaCruce.compareTo(a.fechaCruce); // Más recientes arriba
      } else {
        return a.fechaCruce.compareTo(b.fechaCruce); // Más antiguos arriba
      }
    });

    return Scaffold(
      backgroundColor: const Color(0xFFF1F5F9),
      appBar: AppBar(
        title: const Text('Historial de Genética'),
        backgroundColor: _colorTema,
      ),
      body: Column(
        children: [
          // TARJETA RESUMEN
          if (!cargando)
            Container(
              key: const Key('resumen-cruces'),
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
              decoration: BoxDecoration(color: _colorTema, borderRadius: const BorderRadius.only(bottomLeft: Radius.circular(30), bottomRight: Radius.circular(30))),
              // Tres indicadores que se reparten el ancho; el texto se reduce
              // (nunca se parte ni se corta) en pantallas angostas.
              child: _acotado(Row(
                children: [
                  Expanded(child: _buildTotal('Cruces', todosLosCruces.length)),
                  Expanded(child: _buildTotal('En postura', totalPostura)),
                  Expanded(child: _buildTotal('Completadas', totalCompletadas)),
                ],
              )),
            ),

          const SizedBox(height: 10),

          // PESTAÑAS / FILTRO POR ESTADO
          // Las tres opciones siempre visibles (sin deslizar), repartiendo el ancho
          _acotado(Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(child: _buildEstadoChip('Todas (${todosLosCruces.length})', null)),
                const SizedBox(width: 6),
                Expanded(child: _buildEstadoChip('En postura ($totalPostura)', EstadoCruce.enPostura)),
                const SizedBox(width: 6),
                Expanded(child: _buildEstadoChip('Completadas ($totalCompletadas)', EstadoCruce.completada)),
              ],
            ),
          )),

          const SizedBox(height: 15),

          // BUSCADOR
          _acotado(Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _buscarCtrl,
              decoration: InputDecoration(
                hintText: 'Buscar por padres o marca...', prefixIcon: const Icon(Icons.search, color: Colors.grey),
                filled: true, fillColor: Colors.white,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(30), borderSide: BorderSide.none),
                contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 0),
              ),
              onChanged: (val) => setState(() => _filtroTexto = val),
            ),
          )),

          // CONTADOR + ORDEN (un solo control que alterna, siempre visible)
          _acotado(Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 12, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    listaFinal.length == 1 ? '1 cruce' : '${listaFinal.length} cruces',
                    key: const Key('contador-cruces'),
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                  ),
                ),
                _buildBotonOrden(),
              ],
            ),
          )),

          const SizedBox(height: 4),

          // LISTA
          Expanded(
            child: _acotado(cargando 
              ? Center(child: CircularProgressIndicator(color: _colorTema))
              : listaFinal.isEmpty 
                ? _buildVacio()
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 5, 16, 20),
                    itemCount: listaFinal.length,
                    itemBuilder: (ctx, i) {
                      final c = listaFinal[i];
                      final fotoBytes = c.fotoBytes; // Memoizada en el modelo: O(1)
                      return Card(
                        elevation: 3,
                        margin: const EdgeInsets.only(bottom: 16),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        child: InkWell(
                          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => PantallaDetalleCruce(cruce: c))),
                          borderRadius: BorderRadius.circular(16),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              children: [
                                Row(
                                  children: [
                                    // FOTO
                                    GestureDetector(
                                      onTap: () {
                                        if (fotoBytes != null) _mostrarImagenGrande(context, fotoBytes);
                                      },
                                      child: Container(
                                        width: 70, height: 70,
                                        decoration: BoxDecoration(color: Colors.grey.shade200, borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.grey.shade300)),
                                        child: fotoBytes != null
                                          ? ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.memory(fotoBytes, fit: BoxFit.cover, gaplessPlayback: true, cacheWidth: 160))
                                          : FaIcon(FontAwesomeIcons.egg, color: _colorTema, size: 30),
                                      ),
                                    ),
                                    const SizedBox(width: 15),
                                    
                                    // INFO
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text('${c.nombrePadre.trim().isEmpty ? 'Sin apodo' : c.nombrePadre} x ${c.nombreMadre.trim().isEmpty ? 'Sin apodo' : c.nombreMadre}', style: GoogleFonts.poppins(fontWeight: FontWeight.bold, fontSize: 15)),
                                          const SizedBox(height: 4),
                                          Row(children: [
                                            FaIcon(FontAwesomeIcons.calendar, size: 12, color: Colors.grey.shade500),
                                            const SizedBox(width: 5),
                                            Flexible(
                                              child: Text(
                                                c.fechaNacimiento != null
                                                    ? 'Pisada ${c.fechaCruceRegistrada ? DateFormat('dd MMM yyyy').format(c.fechaCruce) : 'sin registrar'} · Nació ${DateFormat('dd MMM yyyy').format(c.fechaNacimiento!)}'
                                                    : (c.fechaCruceRegistrada ? DateFormat('dd MMM yyyy').format(c.fechaCruce) : 'Fecha no registrada'),
                                                style: const TextStyle(color: Colors.grey, fontSize: 12),
                                              ),
                                            ),
                                          ]),
                                          const SizedBox(height: 8),
                                          Wrap(
                                            spacing: 6, runSpacing: 6,
                                            children: c.estaEnPostura
                                                ? [
                                                    _buildChip('En postura', Colors.orange.shade800, FontAwesomeIcons.egg),
                                                    if (c.huevosIncubados != null)
                                                      _buildChip('${c.huevosIncubados} huevos', Colors.brown, FontAwesomeIcons.egg),
                                                    _buildChip(PantallaListaCrucesTextos.contador(c, hoy), Colors.teal.shade700, Icons.hourglass_bottom),
                                                  ]
                                                : [
                                                    // Una camada sin datos no se muestra como "0 Vivos"
                                                    c.cantidadPollitos == 0 && c.pollitosMuertos == 0
                                                        ? _buildChip('Sin pollitos registrados', Colors.grey, FontAwesomeIcons.circleQuestion)
                                                        : _buildChip('${c.pollitosVivos} Vivos', Colors.green, FontAwesomeIcons.check),
                                                    if (c.pollitosMachos > 0) _buildChip('${c.pollitosMachos} M', Colors.blue, FontAwesomeIcons.mars),
                                                    if (c.pollitosHembras > 0) _buildChip('${c.pollitosHembras} H', Colors.pink, FontAwesomeIcons.venus),
                                                    if (c.pollitosMuertos > 0) _buildChip('${c.pollitosMuertos} Bajas', Colors.red, FontAwesomeIcons.skull),
                                                  ],
                                          )
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const Divider(height: 25),
                                
                                // 🔥 BOTONES DE ACCIÓN (SOLO ICONOS PEQUEÑOS)
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    // Expanded (no Flexible + Spacer, que le dejaba solo la mitad
                                    // del espacio y cortaba el texto con "..."). Si en pantallas
                                    // muy angostas no cabe en una línea, hace salto de línea.
                                    if (c.estaEnPostura)
                                      Expanded(
                                        child: Align(
                                          alignment: Alignment.centerLeft,
                                          child: TextButton.icon(
                                            key: Key('registrar-nacimiento-${c.id}'),
                                            onPressed: () => _registrarNacimiento(c),
                                            icon: const FaIcon(FontAwesomeIcons.dove, size: 14),
                                            label: const Text('Registrar nacimiento', softWrap: true, maxLines: 2),
                                            style: TextButton.styleFrom(
                                              foregroundColor: _colorTema,
                                              backgroundColor: _colorTema.withValues(alpha: 0.08),
                                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                              textStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                                            ),
                                          ),
                                        ),
                                      ),
                                    // Botón Editar
                                    Tooltip(
                                      message: 'Editar Cruce',
                                      child: IconButton(
                                        icon: const Icon(Icons.edit, size: 22, color: Colors.blue),
                                        // visualDensity compact reduce el espacio extra alrededor del icono
                                        visualDensity: VisualDensity.compact, 
                                        onPressed: () {
                                           Navigator.push(context, MaterialPageRoute(builder: (_) => PantallaFormularioCruce(cruceEditar: c)));
                                        },
                                      ),
                                    ),
                                    const SizedBox(width: 5), // Separación pequeña
                                    // Botón Eliminar
                                    Tooltip(
                                      message: 'Eliminar Cruce',
                                      child: IconButton(
                                        icon: const Icon(Icons.delete, size: 22, color: Colors.red),
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () => _confirmarEliminar(context, c.id, '${c.nombrePadre} x ${c.nombreMadre}'),
                                      ),
                                    ),
                                  ],
                                )
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  )),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        backgroundColor: _colorTema,
        child: const Icon(Icons.add),
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PantallaFormularioCruce())),
      ),
    );
  }

  /// En pantallas anchas el contenido no se estira: queda centrado (máx. 720 px).
  Widget _acotado(Widget hijo) => Center(
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720), child: hijo),
      );

  Widget _buildTotal(String etiqueta, int valor) => Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text('$valor', style: GoogleFonts.poppins(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold)),
          ),
          // Una sola línea que se encoge: "Completadas" nunca se parte
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(etiqueta, maxLines: 1, softWrap: false, style: const TextStyle(color: Colors.white70, fontSize: 12)),
          ),
        ],
      );

  Widget _buildEstadoChip(String label, EstadoCruce? estado) {
    final seleccionado = _filtroEstado == estado;
    return ChoiceChip(
      // FittedBox: el texto se reduce en vez de cortarse o partirse en dos líneas
      label: SizedBox(
        width: double.infinity,
        child: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, softWrap: false)),
      ),
      showCheckmark: false,
      labelPadding: EdgeInsets.zero,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      selected: seleccionado,
      selectedColor: _colorTema.withValues(alpha: 0.2),
      backgroundColor: Colors.white,
      labelStyle: TextStyle(color: seleccionado ? _colorTema : Colors.grey.shade700, fontWeight: FontWeight.bold),
      side: BorderSide(color: seleccionado ? _colorTema : Colors.grey.shade300),
      onSelected: (_) => setState(() => _filtroEstado = estado),
    );
  }

  /// Un solo botón que alterna Más recientes <-> Más antiguos.
  Widget _buildBotonOrden() {
    final reciente = _ordenMasReciente;
    return TextButton.icon(
      key: const Key('boton-orden-cruces'),
      onPressed: () => setState(() => _ordenMasReciente = !_ordenMasReciente),
      icon: Icon(reciente ? Icons.arrow_downward : Icons.arrow_upward, size: 16, color: _colorTema),
      label: Text(
        reciente ? 'Más recientes' : 'Más antiguos',
        style: TextStyle(color: _colorTema, fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _buildChip(String texto, Color color, dynamic icon) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1), // Actualizado a sintaxis moderna
        borderRadius: BorderRadius.circular(20), 
        border: Border.all(color: color.withValues(alpha: 0.3)) // Actualizado a sintaxis moderna
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // AQUÍ ESTÁ LA SOLUCIÓN DEL ICONO
          icon is IconData 
              ? Icon(icon, size: 10, color: color)
              : FaIcon(icon, size: 10, color: color), 
          const SizedBox(width: 4),
          Flexible(child: Text(texto, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: color))),
        ],
      ),
    );
  }

  Widget _buildVacio() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          FaIcon(FontAwesomeIcons.dna, size: 80, color: Colors.grey.shade300),
          const SizedBox(height: 20),
          Text('No se encontraron cruces', style: GoogleFonts.poppins(fontSize: 18, color: Colors.grey)),
        ],
      ),
    );
  }
}
