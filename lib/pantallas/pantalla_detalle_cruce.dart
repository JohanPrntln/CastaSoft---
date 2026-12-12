import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import 'package:castasoft/modelos/cruce_modelo.dart';
import 'package:castasoft/proveedores/cruces_proveedor.dart';
import 'package:castasoft/pantallas/pantalla_formulario_cruce.dart';

class PantallaDetalleCruce extends StatelessWidget {
  /// Id del cruce a mostrar. La versión vigente SIEMPRE se resuelve desde
  /// `CrucesProveedor` por id, para que el detalle no quede obsoleto tras editar.
  final String cruceId;

  /// Instantánea opcional (desde la lista de cruces) solo como respaldo
  /// mientras el proveedor aún no tiene el cruce. Nunca prevalece sobre él.
  final CruceModelo? cruceInicial;

  /// Compatibilidad: abrir desde una instancia (lista de cruces).
  PantallaDetalleCruce({super.key, required CruceModelo cruce})
      : cruceId = cruce.id,
        cruceInicial = cruce;

  /// Abrir solo con el id (historial reproductivo de la ficha del ejemplar).
  const PantallaDetalleCruce.porId({super.key, required this.cruceId}) : cruceInicial = null;

  void _abrirFormulario(BuildContext context, CruceModelo actual, {bool registrarNacimiento = false}) {
    // Ya no se hace `pop` al volver: el stream actualiza este mismo detalle,
    // y si el usuario cancela la edición se queda donde estaba.
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => PantallaFormularioCruce(cruceEditar: actual, registrarNacimiento: registrarNacimiento),
    ));
  }

  // FUNCIÓN PARA EXPANDIR LA FOTO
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
                panEnabled: true,
                minScale: 0.5,
                maxScale: 4,
                child: Image.memory(bytes, fit: BoxFit.contain),
              ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(20.0),
                child: IconButton(
                  icon: const Icon(Icons.close, color: Colors.white, size: 30),
                  onPressed: () => Navigator.pop(ctx),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const colorTema = Color(0xFF059669);
    // Solo se reconstruye si cambia ESTE cruce (las instancias sin cambios se reutilizan)
    final vigente = context.select<CrucesProveedor, CruceModelo?>((p) => p.obtenerCrucePorId(cruceId));
    final cruce = vigente ?? cruceInicial;
    if (cruce == null) {
      final cargados = context.select<CrucesProveedor, bool>((p) => p.datosCargados);
      return _buildSinCruce(cargando: !cargados);
    }
    final fotoBytes = cruce.fotoBytes; // Memoizada en el modelo: O(1)
    final formato = DateFormat('dd MMM yyyy');

    return Scaffold(
      backgroundColor: const Color(0xFFF1F5F9),
      appBar: AppBar(
        title: Text('Detalle de Camada', style: GoogleFonts.poppins()),
        backgroundColor: colorTema,
        actions: [
          IconButton(
            tooltip: 'Editar Cruce',
            icon: const Icon(Icons.edit),
            onPressed: () => _abrirFormulario(context, cruce),
          )
        ],
      ),
      body: SingleChildScrollView(
        child: Column(
          children: [
            // 1. FOTO GRANDE
            GestureDetector(
              onTap: () {
                 if (fotoBytes != null) _mostrarImagenGrande(context, fotoBytes);
              },
              child: Container(
                width: double.infinity,
                height: 250,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  image: fotoBytes != null
                      ? DecorationImage(
                          image: MemoryImage(fotoBytes),
                          fit: BoxFit.cover,
                        )
                      : null,
                ),
                child: fotoBytes == null
                    ? Icon(Icons.camera_alt, size: 60, color: Colors.grey.shade500)
                    : null,
              ),
            ),

            // 2. INFORMACIÓN CLAVE
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${cruce.nombrePadre} x ${cruce.nombreMadre}',
                    style: GoogleFonts.poppins(fontSize: 22, fontWeight: FontWeight.bold, color: Colors.blueGrey.shade900),
                  ),
                  Text(
                    _textoFechas(cruce, formato),
                    style: TextStyle(color: Colors.grey.shade600),
                  ),
                  const SizedBox(height: 8),
                  _chipEstado(cruce),
                  const SizedBox(height: 20),

                  if (cruce.estaEnPostura) ...[
                    _buildTarjetaPostura(context, cruce, formato),
                  ] else ...[
                  // 3. TARJETA DE ESTADÍSTICAS (Actualizada)
                  Card(
                    elevation: 4,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('Pollitos nacidos', style: TextStyle(color: Colors.grey.shade600)),
                              Text('${cruce.cantidadPollitos}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                            ],
                          ),
                          if (cruce.huevosIncubados != null) ...[
                            const SizedBox(height: 6),
                            Row(
                              key: const Key('fila-huevos'),
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text('Huevos incubados', style: TextStyle(color: Colors.grey.shade600)),
                                Text(
                                  cruce.huevosIncubados! > 0
                                      ? '${cruce.huevosIncubados} (${(cruce.cantidadPollitos * 100 / cruce.huevosIncubados!).round()}% eclosión)'
                                      : '${cruce.huevosIncubados}',
                                  style: const TextStyle(fontWeight: FontWeight.bold),
                                ),
                              ],
                            ),
                          ],
                          const Divider(),
                          const SizedBox(height: 10),
                          
                          // VIVOS Y MUERTOS
                          _buildBarraProgreso('Vivos', cruce.pollitosVivos, cruce.cantidadPollitos, Colors.green),
                          const SizedBox(height: 15),
                          _buildBarraProgreso('Bajas (Muertos)', cruce.pollitosMuertos, cruce.cantidadPollitos, Colors.red),
                          
                          const SizedBox(height: 15),
                          const Divider(height: 30),
                          
                          // SEXADO (MACHOS Y HEMBRAS)
                          Text("Distribución de Sexo", style: TextStyle(color: Colors.grey.shade500, fontSize: 12, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(child: _buildDatoCircular('Machos', cruce.pollitosMachos, Colors.blue.shade600, FontAwesomeIcons.mars)),
                              const SizedBox(width: 15),
                              Expanded(child: _buildDatoCircular('Hembras', cruce.pollitosHembras, Colors.pink.shade400, FontAwesomeIcons.venus)),
                            ],
                          )
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 20),

                  // 4. DETALLES DE MARCA (las opciones ya incluyen "Pata"/"Ala")
                  _buildInfoCard(
                    'Identificación',
                    Icons.tag,
                    [
                      _filaInfo('Ubicación:', CruceModelo.normalizarPataMarca(cruce.pataMarca)),
                      _filaInfo('Marca:', cruce.detalleMarca),
                      _filaInfo('Fase Lunar:', cruce.faseLunar),
                    ],
                  ),
                  ],

                  const SizedBox(height: 20),

                  // 5. NOTAS
                  if (cruce.notas != null && cruce.notas!.isNotEmpty)
                    _buildInfoCard('Notas', Icons.note, [
                      Text(cruce.notas!, style: const TextStyle(height: 1.5)),
                    ]),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static String _textoFechas(CruceModelo cruce, DateFormat formato) {
    final pisada = cruce.fechaCruceConocida;
    final textoPisada = pisada != null ? formato.format(pisada) : 'Sin registrar';
    if (cruce.fechaNacimiento != null) {
      return 'Pisada: $textoPisada · Nacimiento: ${formato.format(cruce.fechaNacimiento!)}';
    }
    return pisada != null ? 'Fecha: $textoPisada' : 'Fecha no registrada';
  }

  /// Cruce aún no disponible (primer snapshot pendiente) o ya eliminado.
  Widget _buildSinCruce({required bool cargando}) {
    return Scaffold(
      backgroundColor: const Color(0xFFF1F5F9),
      appBar: AppBar(title: Text('Detalle de Camada', style: GoogleFonts.poppins()), backgroundColor: const Color(0xFF059669)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: cargando
              ? const Column(
                  key: Key('detalle-cruce-cargando'),
                  mainAxisSize: MainAxisSize.min,
                  children: [CircularProgressIndicator(), SizedBox(height: 12), Text('Cargando cruce…')],
                )
              : Text(
                  'Este cruce ya no existe (pudo haber sido eliminado).',
                  key: const Key('detalle-cruce-no-encontrado'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey.shade700),
                ),
        ),
      ),
    );
  }

  Widget _chipEstado(CruceModelo cruce) {
    final enPostura = cruce.estaEnPostura;
    final color = enPostura ? Colors.orange.shade800 : const Color(0xFF059669);
    return Container(
      key: const Key('chip-estado-cruce'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Text(enPostura ? '🥚 En postura' : '🐣 Camada completada',
          style: TextStyle(color: color, fontWeight: FontWeight.bold, fontSize: 12)),
    );
  }

  Widget _buildTarjetaPostura(BuildContext context, CruceModelo cruce, DateFormat formato) {
    final dias = cruce.diasRestantes ?? 0;
    final String contador;
    if (dias > 0) {
      contador = dias == 1 ? 'Falta 1 día' : 'Faltan $dias días';
    } else if (dias == 0) {
      contador = 'Eclosión estimada hoy';
    } else {
      contador = 'Eclosión estimada vencida (hace ${-dias} d)';
    }
    final transcurridos = (CruceModelo.diasIncubacion - dias).clamp(0, CruceModelo.diasIncubacion);
    return Card(
      key: const Key('tarjeta-postura'),
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(contador, style: GoogleFonts.poppins(fontSize: 20, fontWeight: FontWeight.bold, color: Colors.teal.shade800)),
            Text('Eclosión estimada ≈ ${formato.format(cruce.fechaEclosionEstimada)} (orientativo, ${CruceModelo.diasIncubacion} días)',
                style: TextStyle(color: Colors.grey.shade600, fontSize: 12.5)),
            const SizedBox(height: 12),
            _buildBarraProgreso('Incubación (días)', transcurridos, CruceModelo.diasIncubacion, Colors.teal),
            const Divider(height: 30),
            _filaInfo('Huevos:', cruce.huevosIncubados?.toString() ?? 'Sin registrar'),
            _filaInfo('Fase Lunar:', cruce.faseLunar),
            if (cruce.etapaPreviaMadre != null) _filaInfo('Etapa previa madre:', cruce.etapaPreviaMadre!),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                key: const Key('detalle-registrar-nacimiento'),
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF059669), foregroundColor: Colors.white),
                onPressed: () => _abrirFormulario(context, cruce, registrarNacimiento: true),
                icon: const FaIcon(FontAwesomeIcons.dove, size: 16, color: Colors.white),
                label: const Text('Registrar nacimiento'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // WIDGET CIRCULAR PARA SEXO
  Widget _buildDatoCircular(String label, int valor, Color color, dynamic icon) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: [
          icon is IconData 
              ? Icon(icon, color: color, size: 24)
              : FaIcon(icon, color: color, size: 24),
          const SizedBox(height: 5),
          Text('$valor', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: color)),
          Text(label, style: TextStyle(fontSize: 12, color: color)),
        ],
      ),
    );
  }

  Widget _buildBarraProgreso(String label, int valor, int total, Color color) {
    double porcentaje = total == 0 ? 0 : valor / total;
    if (porcentaje < 0) porcentaje = 0;
    if (porcentaje > 1) porcentaje = 1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: TextStyle(color: color, fontWeight: FontWeight.bold)),
            Text('$valor', style: TextStyle(color: color, fontWeight: FontWeight.bold)),
          ],
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: LinearProgressIndicator(
            value: porcentaje,
            backgroundColor: color.withValues(alpha: 0.1),
            color: color,
            minHeight: 10,
          ),
        ),
      ],
    );
  }
  
  Widget _buildInfoCard(String titulo, dynamic icono, List<Widget> hijos) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icono, size: 20, color: const Color(0xFF059669)),
              const SizedBox(width: 10),
              Text(titulo, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            ],
          ),
          const Divider(),
          ...hijos,
        ],
      ),
    );
  }

  Widget _filaInfo(String label, String valor) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 100, child: Text(label, style: const TextStyle(color: Colors.grey, fontWeight: FontWeight.w500))),
          Expanded(child: Text(valor, style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.black87))),
        ],
      ),
    );
  }
}
