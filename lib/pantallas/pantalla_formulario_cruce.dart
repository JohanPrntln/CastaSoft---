import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:intl/intl.dart';
import 'package:castasoft/componentes/selector_foto.dart';
import 'package:castasoft/componentes/selector_progenitor.dart';

import 'package:castasoft/modelos/ciclo_postura.dart';
import 'package:castasoft/modelos/gallo_modelo.dart';
import 'package:castasoft/modelos/cruce_modelo.dart';
import 'package:castasoft/proveedores/cruces_proveedor.dart';
import 'package:castasoft/proveedores/gallos_proveedor.dart';
import 'package:castasoft/componentes/icono_adaptativo.dart';

class PantallaFormularioCruce extends StatefulWidget {
  final CruceModelo? cruceEditar; 

  /// Abre un cruce `enPostura` directamente en modo "Registrar nacimiento".
  final bool registrarNacimiento;

  /// Reemplaza a `ImagePicker` en pruebas automatizadas.
  final SeleccionarImagen? seleccionarImagen;
  const PantallaFormularioCruce({
    super.key,
    this.cruceEditar,
    this.registrarNacimiento = false,
    this.seleccionarImagen,
  });

  @override
  State<PantallaFormularioCruce> createState() => _PantallaFormularioCruceState();
}

class _PantallaFormularioCruceState extends State<PantallaFormularioCruce> {
  final _formKey = GlobalKey<FormState>();
  // Campos que dependen entre sí: se revalidan juntos en tiempo real (RN-02)
  final _claveMuertos = GlobalKey<FormFieldState<String>>();
  final _claveMachos = GlobalKey<FormFieldState<String>>();
  final _claveHembras = GlobalKey<FormFieldState<String>>();
  final _claveNacidos = GlobalKey<FormFieldState<String>>();
  final _claveFechaNacimiento = GlobalKey<FormFieldState<String>>();
  final Color _colorTema = const Color(0xFF059669);

  // Controladores
  final _ctrlCantidad = TextEditingController();
  final _ctrlMuertos = TextEditingController(text: '0');
  final _ctrlMachos = TextEditingController(text: '0'); 
  final _ctrlHembras = TextEditingController(text: '0'); 

  final _ctrlMarca = TextEditingController();
  final _ctrlNotas = TextEditingController();
  final _ctrlFecha = TextEditingController();
  final _ctrlFechaNacimiento = TextEditingController();
  final _ctrlHuevos = TextEditingController();

  // Variables
  String? _padreId;
  String? _madreId;
  String? _faseLunar;
  
  // 🔥 CAMBIO: Valor por defecto más común
  String _pataMarca = 'Pata Derecha'; 
  
  // 🔥 NUEVA LISTA DE OPCIONES INCLUSIVA
  final List<String> _opcionesIdentificacion = [
    'Pata Derecha',
    'Pata Izquierda',
    'Ambas Patas',
    'Ala Derecha',
    'Ala Izquierda',
    'Placa / Cuello',
    'Sin Marca / Otro'
  ];

  /// Fecha de pisada / encaste (`fechaCruce`).
  DateTime _fechaSeleccionada = DateTime.now();

  /// `false` solo al editar un cruce antiguo guardado sin `fechaCruce`: se
  /// conserva "sin registrar" hasta que el usuario elija una fecha (nunca se
  /// inventa una al guardar).
  bool _fechaCruceRegistrada = true;

  /// Fecha de pisada para validaciones (`null` si no está registrada).
  DateTime? get _fechaCruceConocida => _fechaCruceRegistrada ? _fechaSeleccionada : null;
  DateTime? _fechaNacimiento;

  /// Cruces 2.0: un cruce nuevo empieza "En postura" (incubando).
  EstadoCruce _estado = EstadoCruce.enPostura;
  Uint8List? _fotoNuevaBytes; // Foto recién tomada/elegida (aún sin guardar)
  String? _fotoActualBase64; 
  Uint8List? _fotoActualBytes; // Decodificada una sola vez (memoizada en el modelo)
  bool _guardando = false;
  bool _esEdicion = false;

  static final DateFormat _formatoFecha = DateFormat('dd/MM/yyyy');

  bool get _enPostura => _estado == EstadoCruce.enPostura;

  /// Cruce que se estaba incubando (o nuevo): se puede elegir el modo.
  /// Un cruce histórico ya completado se edita exactamente como antes.
  bool get _puedeElegirEstado => !_esEdicion || widget.cruceEditar!.estaEnPostura;

  /// Registrar el nacimiento de una camada (nuevo o desde postura): solo aquí
  /// se exige la fecha de nacimiento. Nunca al editar un cruce histórico.
  bool get _completandoCamada => !_enPostura && _puedeElegirEstado;

  @override
  void initState() {
    super.initState();
    if (widget.cruceEditar != null) {
      _cargarDatosEdicion();
    } else {
      _ctrlFecha.text = _formatoFecha.format(_fechaSeleccionada);
    }
  }

  @override
  void dispose() {
    for (final c in [
      _ctrlCantidad, _ctrlMuertos, _ctrlMachos, _ctrlHembras, _ctrlMarca, _ctrlNotas, _ctrlFecha,
      _ctrlFechaNacimiento, _ctrlHuevos,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  void _cambiarEstado(EstadoCruce estado) {
    setState(() {
      _estado = estado;
      // Al registrar el nacimiento se propone hoy (editable)
      if (_completandoCamada && _fechaNacimiento == null) {
        _asignarFechaNacimiento(_hoyNoAntesDe(_fechaSeleccionada));
      }
    });
  }

  static DateTime _soloDia(DateTime f) => DateTime(f.year, f.month, f.day);

  static DateTime _hoyNoAntesDe(DateTime minimo) {
    final hoy = _soloDia(DateTime.now());
    return hoy.isBefore(_soloDia(minimo)) ? _soloDia(minimo) : hoy;
  }

  void _asignarFechaNacimiento(DateTime? fecha) {
    _fechaNacimiento = fecha;
    _ctrlFechaNacimiento.text = fecha == null ? '' : _formatoFecha.format(fecha);
  }

  /// `showDatePicker` sin asserts con datos históricos: `firstDate` nunca es
  /// posterior a la fecha guardada (cruces de antes de 2020) y `lastDate`
  /// nunca anterior (relojes desfasados / datos futuros).
  Future<DateTime?> _elegirFecha(DateTime? actual, {DateTime? minimo}) {
    final hoy = _soloDia(DateTime.now());
    final inicial = _soloDia(actual ?? hoy);
    var primera = _soloDia(minimo ?? DateTime(2020));
    if (inicial.isBefore(primera)) primera = inicial;
    final ultima = inicial.isAfter(hoy) ? inicial : hoy;
    return showDatePicker(context: context, initialDate: inicial, firstDate: primera, lastDate: ultima);
  }

  void _cargarDatosEdicion() {
    _esEdicion = true;
    final c = widget.cruceEditar!;
    _padreId = c.padreId;
    _madreId = c.madreId;
    _fechaCruceRegistrada = c.fechaCruceRegistrada;
    _fechaSeleccionada = c.fechaCruceConocida ?? _soloDia(DateTime.now());
    _ctrlFecha.text = c.fechaCruceRegistrada ? _formatoFecha.format(c.fechaCruce) : '';
    _estado = (widget.registrarNacimiento && c.estaEnPostura) ? EstadoCruce.completada : c.estado;
    _ctrlHuevos.text = c.huevosIncubados?.toString() ?? '';
    _asignarFechaNacimiento(c.fechaNacimiento);
    if (_completandoCamada && _fechaNacimiento == null) {
      _asignarFechaNacimiento(_hoyNoAntesDe(_fechaSeleccionada));
    }
    // Valores antiguos ('Llena', 'Nueva'...) se mapean a las 8 fases oficiales
    _faseLunar = Gallo.normalizarFaseLunar(c.faseLunar);
    // Una postura aún no tiene camada: los nacidos se llenan al registrarla
    _ctrlCantidad.text = c.estaEnPostura ? '' : c.cantidadPollitos.toString();
    _ctrlMuertos.text = c.pollitosMuertos.toString();
    _ctrlMachos.text = c.pollitosMachos.toString();
    _ctrlHembras.text = c.pollitosHembras.toString();
    
    // Si la marca guardada no está en la nueva lista, la agregamos temporalmente o la mandamos a 'Sin Marca'
    if (_opcionesIdentificacion.contains(c.pataMarca)) {
      _pataMarca = c.pataMarca;
    } else {
      // Manejo de compatibilidad con versiones viejas (que decían solo 'Izquierda' o 'Derecha')
      if (c.pataMarca == 'Izquierda') {
        _pataMarca = 'Pata Izquierda';
      } else if (c.pataMarca == 'Derecha') {
        _pataMarca = 'Pata Derecha';
      } else {
        _pataMarca = 'Sin Marca / Otro';
      }
    }

    _ctrlMarca.text = c.detalleMarca;
    _ctrlNotas.text = c.notas ?? '';
    _fotoActualBase64 = c.fotoPath;
    _fotoActualBytes = c.fotoBytes;
  }

  // 🔥 NUEVO: Función para borrar la foto
  void _borrarFoto() {
    setState(() {
      _fotoNuevaBytes = null;
      _fotoActualBase64 = null;
      _fotoActualBytes = null;
    });
  }

  Future<void> _guardar() async {
    if (!_formKey.currentState!.validate()) return;

    // En postura aún no hay camada: los conteos se guardan en 0
    final int total = _enPostura ? 0 : _nacidos;
    final int muertos = _enPostura ? 0 : _muertos;
    final int machos = _enPostura ? 0 : _entero(_ctrlMachos);
    final int hembras = _enPostura ? 0 : _entero(_ctrlHembras);
    final int? huevos = _huevos;
    final DateTime? fechaNacimiento = _enPostura ? null : _fechaNacimiento;

    // RN-02 (coherencia biológica) + RN-04 (progenitores obligatorios)
    final String? errorReglas = CruceModelo.validarReglasNegocio(
      padreId: _padreId,
      madreId: _madreId,
      cantidadNacidos: total,
      pollitosMuertos: muertos,
      pollitosMachos: machos,
      pollitosHembras: hembras,
      estado: _estado,
      huevosIncubados: huevos,
      fechaCruce: _fechaCruceConocida,
      fechaNacimiento: fechaNacimiento,
      exigirFechaNacimiento: _completandoCamada,
    );
    if (errorReglas != null) {
      _mostrarError(errorReglas);
      return;
    }

    final int vivos = total - muertos;

    // Se capturan ANTES de cualquier await (contexto asíncrono seguro)
    final gallosProv = context.read<GallosProveedor>();
    final crucesProv = context.read<CrucesProveedor>();
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final eraPostura = widget.cruceEditar?.estaEnPostura ?? false;

    setState(() => _guardando = true);

    try {
      // RN-03: nombres desnormalizados (se conservan aunque se borre el ancestro)
      final String nombreP = gallosProv.obtenerGalloPorId(_padreId!)?.nombreMostrar
          ?? (_esEdicion ? widget.cruceEditar!.nombrePadre : 'Desconocido');
      final String nombreM = gallosProv.obtenerGalloPorId(_madreId!)?.nombreMostrar
          ?? (_esEdicion ? widget.cruceEditar!.nombreMadre : 'Desconocida');

      String? fotoFinal;
      // Lógica: Si hay imagen nueva, úsala. Si no hay nueva pero hay vieja, usa vieja. Si ambas son null (porque se borró), manda null.
      if (_fotoNuevaBytes != null) {
        fotoFinal = 'base64,${base64Encode(_fotoNuevaBytes!)}';
      } else {
        fotoFinal = _fotoActualBase64;
      }

      final cruceModelo = CruceModelo(
        id: _esEdicion ? widget.cruceEditar!.id : const Uuid().v4(),
        // El proveedor reinyecta el UID activo (RN-05)
        userId: _esEdicion ? widget.cruceEditar!.userId : FirebaseAuth.instance.currentUser?.uid ?? '',
        padreId: _padreId!,
        nombrePadre: nombreP,
        madreId: _madreId!,
        nombreMadre: nombreM,
        fechaCruce: _fechaSeleccionada,
        fechaCruceRegistrada: _fechaCruceRegistrada,
        faseLunar: _faseLunar ?? 'Luna creciente',
        cantidadPollitos: total,
        pollitosMuertos: muertos,
        pollitosVivos: vivos, 
        pollitosMachos: machos,
        pollitosHembras: hembras,
        pataMarca: _pataMarca,
        detalleMarca: _ctrlMarca.text.trim(),
        fotoPath: fotoFinal,
        notas: _ctrlNotas.text.trim(),
        estado: _estado,
        huevosIncubados: huevos,
        fechaNacimiento: fechaNacimiento,
        // El proveedor la recalcula según las reglas de etapa de la madre
        etapaPreviaMadre: widget.cruceEditar?.etapaPreviaMadre,
      );

      // Sin red responde en <= 2.5 s con `confirmado == false` (cola offline).
      // El cruce y el cambio de etapa de la madre van en un solo lote atómico.
      final resultado = _esEdicion
          ? await crucesProv.actualizarCruce(cruceModelo, obtenerGallo: gallosProv.obtenerGalloPorId)
          : await crucesProv.agregarCruce(cruceModelo, obtenerGallo: gallosProv.obtenerGalloPorId);

      final String accion;
      if (eraPostura && !_enPostura) {
        accion = 'Nacimiento registrado';
      } else if (_esEdicion) {
        accion = 'Cruce actualizado';
      } else {
        accion = _enPostura ? 'Postura registrada' : 'Cruce registrado';
      }
      final textoBase = resultado.confirmado
          ? accion
          : '$accion sin conexión: se sincronizará al volver el internet';
      messenger.showSnackBar(SnackBar(
        content: Text([textoBase, ...resultado.mensajes].join('\n')),
        backgroundColor: resultado.confirmado ? Colors.green : Colors.orange.shade800,
        duration: Duration(seconds: resultado.mensajes.isEmpty ? 4 : 6),
      ));
      if (mounted) navigator.pop();
    } catch (e) {
      if (mounted) _mostrarError('Error: $e');
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  static int _entero(TextEditingController c) => int.tryParse(c.text.trim()) ?? 0;

  int get _nacidos => _entero(_ctrlCantidad);
  int? get _huevos => _ctrlHuevos.text.trim().isEmpty ? null : int.tryParse(_ctrlHuevos.text.trim());
  int get _muertos => _entero(_ctrlMuertos);
  int get _vivos => (_nacidos - _muertos).clamp(0, 999);
  int get _sexados => _entero(_ctrlMachos) + _entero(_ctrlHembras);

  void _revalidarConteos() {
    setState(() {});
    for (final clave in [_claveNacidos, _claveMuertos, _claveMachos, _claveHembras]) {
      clave.currentState?.validate();
    }
  }

  String? _validarNacidos(String? v) {
    if (v == null || v.trim().isEmpty) return 'Requerido';
    final huevos = _huevos;
    if (huevos != null && _nacidos > huevos) return CruceModelo.mensajeNacidosExcedidos(_nacidos, huevos);
    return null;
  }

  String? _validarFechaNacimiento(String? _) {
    if (_fechaNacimiento == null) return _completandoCamada ? 'Requerido' : null;
    final pisada = _fechaCruceConocida;
    if (pisada != null && _soloDia(_fechaNacimiento!).isBefore(_soloDia(pisada))) {
      return CruceModelo.mensajeNacimientoAntesDeCruce;
    }
    return null;
  }

  String? _validarMuertos(String? v) {
    if (v == null || v.trim().isEmpty) return 'Requerido';
    if (_muertos > _nacidos) return CruceModelo.mensajeMuertosExcedidos(_muertos, _nacidos);
    return null;
  }

  // Sexado diferido: 0 machos y 0 hembras (o una suma menor a los vivos) es válido
  String? _validarSexado(String? _) =>
      _sexados > _vivos ? CruceModelo.mensajeSexadoExcedido(_sexados, _vivos) : null;

  String? _validarDetalleMarca(String? v) {
    // Retrocompatibilidad: un detalle antiguo sin cambios no bloquea la edición
    if (_esEdicion && (v ?? '').trim() == widget.cruceEditar!.detalleMarca.trim()) return null;
    return CruceModelo.validarDetalleMarca(v);
  }

  Widget _buildResumenCamada() {
    final muertosValidos = _muertos <= _nacidos;
    final sexadoValido = muertosValidos && _sexados <= _vivos;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        if (muertosValidos)
          Chip(
            key: const Key('chip-vivos'),
            avatar: const Icon(Icons.favorite, size: 16, color: Color(0xFF059669)),
            label: Text('Pollitos vivos actuales: $_vivos'),
          ),
        if (sexadoValido)
          Chip(
            key: const Key('chip-pendientes'),
            avatar: const Icon(Icons.help_outline, size: 16, color: Colors.orange),
            label: Text('Pendientes por definir sexo: ${_vivos - _sexados}'),
          ),
      ],
    );
  }

  double get _anchoPantalla => MediaQuery.sizeOf(context).width;

  /// Texto de opción de desplegable: hasta 2 líneas, sin ocultar el nombre.
  Widget _textoOpcion(String texto) => Text(
        texto,
        maxLines: 2,
        softWrap: true,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: _anchoPantalla < 400 ? 13.5 : 14),
      );

  /// Dos campos en fila; en pantallas más angostas que [corte] se apilan.
  Widget _par(Widget a, Widget b, {required double corte}) {
    if (_anchoPantalla < corte) {
      return Column(children: [a, const SizedBox(height: 12), b]);
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [Expanded(child: a), const SizedBox(width: 12), Expanded(child: b)],
    );
  }

  void _mostrarError(String mensaje) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Row(children: [const Icon(Icons.error_outline, color: Colors.white), const SizedBox(width: 10), Expanded(child: Text(mensaje))]),
      backgroundColor: Colors.red.shade700,
      behavior: SnackBarBehavior.floating,
    ));
  }

  /// Fecha de pisada + luna (comunes a ambos modos).
  Widget _filaFechaLuna() => _par(
        TextFormField(
          key: const Key('campo-fecha-cruce'),
          controller: _ctrlFecha,
          readOnly: true,
          decoration: _inputDeco(
              _fechaCruceRegistrada ? 'Fecha del cruce (pisada) *' : 'Fecha del cruce (pisada) · sin registrar',
              FontAwesomeIcons.calendar),
          onTap: () async {
            final d = await _elegirFecha(_fechaSeleccionada);
            if (d != null && mounted) {
              setState(() {
                _fechaCruceRegistrada = true;
                _fechaSeleccionada = d;
                _ctrlFecha.text = _formatoFecha.format(d);
              });
              _claveFechaNacimiento.currentState?.validate();
            }
          },
        ),
        DropdownButtonFormField<String>(
          key: ValueKey('luna-$_faseLunar'),
          isExpanded: true,
          initialValue: _faseLunar,
          items: Gallo.opcionesFaseLunar(_faseLunar)
              .map((l) => DropdownMenuItem(value: l, child: _textoOpcion(l)))
              .toList(),
          onChanged: (v) => setState(() => _faseLunar = v),
          decoration: _inputDeco('Luna', FontAwesomeIcons.moon),
        ),
        corte: 420,
      );

  Widget _campoHuevos() => TextFormField(
        key: const Key('campo-huevos'),
        controller: _ctrlHuevos,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        maxLength: 3,
        decoration: _inputDeco('Huevos incubados', FontAwesomeIcons.egg)
            .copyWith(helperText: 'Opcional'),
        onChanged: (_) => _revalidarConteos(),
      );

  Widget _campoFechaNacimiento() => TextFormField(
        key: _claveFechaNacimiento,
        controller: _ctrlFechaNacimiento,
        readOnly: true,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        validator: _validarFechaNacimiento,
        decoration: _inputDeco(
          _completandoCamada ? 'Fecha de nacimiento *' : 'Fecha de nacimiento',
          FontAwesomeIcons.calendarCheck,
        ),
        onTap: () async {
          final d = await _elegirFecha(_fechaNacimiento ?? _hoyNoAntesDe(_fechaSeleccionada),
              minimo: _fechaCruceConocida);
          if (d != null && mounted) {
            setState(() => _asignarFechaNacimiento(d));
            _claveFechaNacimiento.currentState?.validate();
          }
        },
      );

  Widget _selectorEstado() {
    return _buildCard('📋 Estado del Cruce', [
      SizedBox(
        width: double.infinity,
        child: SegmentedButton<EstadoCruce>(
          key: const Key('selector-estado'),
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: EstadoCruce.enPostura, icon: FaIcon(FontAwesomeIcons.egg, size: 14), label: Text('En postura')),
            ButtonSegment(value: EstadoCruce.completada, icon: FaIcon(FontAwesomeIcons.dove, size: 14), label: Text('Camada nacida')),
          ],
          selected: {_estado},
          onSelectionChanged: (s) => _cambiarEstado(s.first),
        ),
      ),
      const SizedBox(height: 8),
      Text(
        _enPostura
            ? 'Registra la pisada ahora; cuando nazcan los pollitos usa "Registrar nacimiento".'
            : 'Registra la camada ya nacida con sus conteos.',
        style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
      ),
    ]);
  }

  Widget _avisoInformativo(String texto, {Key? key, Color color = Colors.orange}) => Container(
        key: key,
        width: double.infinity,
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.info_outline, size: 18, color: color),
            const SizedBox(width: 8),
            Expanded(child: Text(texto, style: const TextStyle(fontSize: 12.5))),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final gallos = context.watch<GallosProveedor>().gallos;
    // Re-pisada: aviso informativo, nunca bloquea. `select` solo reconstruye
    // el formulario si cambia el texto del aviso, no ante cualquier cruce.
    final avisoPosturas = context.select<CrucesProveedor, String?>((p) => _enPostura
        ? ReglasEtapaMadre.avisoPosturasActivas(p.cruces, _madreId, excluirId: widget.cruceEditar?.id)
        : null);
    final eclosion = DateTime(_fechaSeleccionada.year, _fechaSeleccionada.month,
        _fechaSeleccionada.day + CruceModelo.diasIncubacion);
    final registrandoNacimiento = widget.cruceEditar?.estaEnPostura == true && !_enPostura;

    return Scaffold(
      appBar: AppBar(
        title: Text(registrandoNacimiento
            ? 'Registrar Nacimiento'
            : (_esEdicion ? 'Editar Cruce' : 'Nuevo Cruce Genético')),
        backgroundColor: _colorTema,
      ),
      body: _guardando 
        ? Center(child: CircularProgressIndicator(color: _colorTema))
        : SingleChildScrollView(
            padding: EdgeInsets.all(_anchoPantalla < 480 ? 12 : 20),
            child: Form(
              key: _formKey,
              child: Column(
                children: [
                  const Align(
                    alignment: Alignment.centerRight,
                    child: Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: Text('* Campos obligatorios',
                          style: TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: Colors.grey)),
                    ),
                  ),
                  if (_puedeElegirEstado) ...[
                    _selectorEstado(),
                    const SizedBox(height: 20),
                  ],
                  _buildCard('🧬 Los Padres', [
                    // Selector modal con buscador en RAM (ver selector_progenitor.dart)
                    CampoProgenitor(
                      key: const ValueKey('campo-padre'),
                      rol: RolProgenitor.padre,
                      gallos: gallos,
                      valorId: _padreId,
                      nombreGuardado: widget.cruceEditar?.nombrePadre,
                      decoration: _inputDeco('Padre (Padrote) *', FontAwesomeIcons.mars),
                      onChanged: (id) => setState(() => _padreId = id),
                      validator: (v) => (v == null || v.isEmpty) ? 'Selecciona el padre' : null,
                    ),
                    const SizedBox(height: 15),
                    CampoProgenitor(
                      key: const ValueKey('campo-madre'),
                      rol: RolProgenitor.madre,
                      gallos: gallos,
                      valorId: _madreId,
                      nombreGuardado: widget.cruceEditar?.nombreMadre,
                      decoration: _inputDeco('Madre (Madrilla) *', FontAwesomeIcons.venus),
                      onChanged: (id) => setState(() => _madreId = id),
                      validator: (v) => (v == null || v.isEmpty) ? 'Selecciona la madre' : null,
                    ),
                    if (avisoPosturas != null)
                      _avisoInformativo(avisoPosturas, key: const Key('aviso-repisada')),
                  ]),

                  const SizedBox(height: 20),

                  if (_enPostura)
                    _buildCard('🥚 Postura e Incubación', [
                      _filaFechaLuna(),
                      const SizedBox(height: 15),
                      _campoHuevos(),
                      _avisoInformativo(
                        'Eclosión estimada ≈ ${DateFormat('dd MMM yyyy').format(eclosion)} '
                        '(${CruceModelo.diasIncubacion} días desde la pisada, orientativo).',
                        key: const Key('info-eclosion'),
                        color: _colorTema,
                      ),
                    ])
                  else ...[
                  _buildCard('🐣 Estadísticas de la Camada', [
                    _filaFechaLuna(),
                    const SizedBox(height: 15),
                    _par(_campoFechaNacimiento(), _campoHuevos(), corte: 420),
                    const SizedBox(height: 15),
                    
                    _par(
                          TextFormField(
                            key: _claveNacidos,
                            controller: _ctrlCantidad,
                            keyboardType: TextInputType.number,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                            maxLength: 3,
                            autovalidateMode: AutovalidateMode.onUserInteraction,
                            decoration: _inputDeco('Pollitos Nacidos *', FontAwesomeIcons.dove),
                            validator: _validarNacidos,
                            onChanged: (_) => _revalidarConteos(),
                          ),
                          TextFormField(
                            key: _claveMuertos,
                            controller: _ctrlMuertos,
                            keyboardType: TextInputType.number,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                            maxLength: 3,
                            style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold),
                            autovalidateMode: AutovalidateMode.onUserInteraction,
                            decoration: _inputDeco('Bajas / Muertos *', FontAwesomeIcons.skull),
                            validator: _validarMuertos,
                            onChanged: (_) => _revalidarConteos(),
                          ),
                          corte: 360,
                    ),
                    
                    const SizedBox(height: 15),
                    const Divider(),
                    const SizedBox(height: 10),
                    const Text('Clasificación por Sexo', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.grey, fontSize: 13)),
                    const SizedBox(height: 10),
                    _buildResumenCamada(),
                    const SizedBox(height: 10),

                    _par(
                          TextFormField(
                            key: _claveMachos,
                            controller: _ctrlMachos,
                            keyboardType: TextInputType.number,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                            maxLength: 3,
                            style: TextStyle(color: Colors.blue.shade700, fontWeight: FontWeight.bold),
                            autovalidateMode: AutovalidateMode.onUserInteraction,
                            decoration: _inputDeco('Machos', FontAwesomeIcons.mars),
                            validator: _validarSexado,
                            onChanged: (_) => _revalidarConteos(),
                          ),
                          TextFormField(
                            key: _claveHembras,
                            controller: _ctrlHembras,
                            keyboardType: TextInputType.number,
                            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                            maxLength: 3,
                            style: TextStyle(color: Colors.pink.shade700, fontWeight: FontWeight.bold),
                            autovalidateMode: AutovalidateMode.onUserInteraction,
                            decoration: _inputDeco('Hembras', FontAwesomeIcons.venus),
                            validator: _validarSexado,
                            onChanged: (_) => _revalidarConteos(),
                          ),
                          corte: 360,
                    ),
                  ]),

                  const SizedBox(height: 20),

                  _buildCard('Marcaje e Identificación de la Camada (Pollitos)', [
                      DropdownButtonFormField<String>(
                        key: ValueKey('marca-$_pataMarca'),
                        initialValue: _pataMarca,
                        isExpanded: true, // Para que los textos largos no se corten
                        items: _opcionesIdentificacion.map((l) => DropdownMenuItem(value: l, child: _textoOpcion(l))).toList(),
                        onChanged: (v) => setState(() => _pataMarca = v!),
                        decoration: _inputDeco('Ubicación de la marca en los pollitos', FontAwesomeIcons.locationDot),
                      ),
                      const SizedBox(height: 15),
                      TextFormField(
                        key: const Key('campo-detalle-marca'),
                        controller: _ctrlMarca,
                        maxLines: 2,
                        maxLength: CruceModelo.maxDetalleMarca,
                        inputFormatters: [FilteringTextInputFormatter.allow(CruceModelo.caracteresDetalleMarca)],
                        autovalidateMode: AutovalidateMode.onUserInteraction,
                        validator: _validarDetalleMarca,
                        decoration: _inputDeco(
                          'Detalle de placa, color de cintillo, marca del lote o placa/anillo',
                          FontAwesomeIcons.tag,
                        ).copyWith(
                          hintText: 'Ej: Cintillo verde, Placas #201 a #205, Marca en ala...',
                        ),
                      ),
                  ]),
                  ],

                  const SizedBox(height: 20),

                  _buildCard('📝 Notas', [
                      TextFormField(
                        controller: _ctrlNotas,
                        maxLines: 3,
                        maxLength: 300,
                        decoration: _inputDeco('Observaciones adicionales', Icons.note),
                      ),
                  ]),

                  const SizedBox(height: 20),

                  // 🔥 AQUÍ ESTÁ EL CAMBIO DE LA FOTO
                  _buildFotoPreview(),

                  const SizedBox(height: 30),

                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(backgroundColor: _colorTema),
                      onPressed: _guardando ? null : _guardar,
                      child: Text(
                          registrandoNacimiento
                              ? 'REGISTRAR NACIMIENTO'
                              : (_esEdicion ? 'ACTUALIZAR DATOS' : (_enPostura ? 'GUARDAR POSTURA' : 'GUARDAR CRUCE')),
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    ),
                  )
                ],
              ),
            ),
          ),
    );
  }

  Widget _buildFotoPreview() {
    return SelectorFoto(
      bytes: _fotoNuevaBytes ?? _fotoActualBytes,
      // Foto corrupta/ilegible: igual se permite cambiarla o quitarla
      hayFotoGuardada: _fotoActualBase64 != null,
      calidad: 25,
      color: _colorTema,
      seleccionar: widget.seleccionarImagen,
      onSeleccionada: (bytes) => setState(() => _fotoNuevaBytes = bytes),
      onQuitada: _borrarFoto,
    );
  }

  Widget _buildCard(String titulo, List<Widget> hijos) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: EdgeInsets.all(_anchoPantalla < 480 ? 12 : 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(titulo, style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.bold, color: _colorTema)),
            const Divider(),
            ...hijos
          ],
        ),
      ),
    );
  }

  InputDecoration _inputDeco(String label, dynamic icon) {
    // Etiquetas, ejemplos y errores pueden ocupar varias líneas en celulares
    return InputDecoration(
      label: Text(label, maxLines: 2, softWrap: true, overflow: TextOverflow.ellipsis),
      labelStyle: TextStyle(fontSize: _anchoPantalla < 400 ? 12.5 : 13),
      hintMaxLines: 3,
      errorMaxLines: 3,
      helperMaxLines: 2,
      prefixIcon: icon != null 
          ? IconoAdaptativo.prefijo(icon, size: 18, color: const Color(0xFF1E3A8A))
          : null,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 15),
    );
  }
}
