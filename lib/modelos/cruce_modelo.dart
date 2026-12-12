import 'dart:typed_data';

import 'package:castasoft/modelos/foto_base64.dart';

/// Ciclo de vida de un cruce (Cruces 2.0).
/// - [enPostura]: hubo pisada/encaste y los huevos se están incubando.
/// - [completada]: la camada ya nació (todos los cruces históricos).
enum EstadoCruce {
  enPostura('en_postura', 'En postura'),
  completada('completada', 'Completada');

  const EstadoCruce(this.valor, this.etiqueta);

  /// Valor persistido en Firestore / backups JSON.
  final String valor;

  /// Texto para la UI.
  final String etiqueta;

  /// Retrocompatible: ausente, vacío o desconocido => [completada].
  /// Así los cruces anteriores a Cruces 2.0 se leen como camada ya nacida.
  static EstadoCruce desdeValor(dynamic valor) {
    final texto = valor?.toString().trim().toLowerCase().replaceAll(RegExp(r'[\s_-]'), '') ?? '';
    if (texto == 'enpostura' || texto == 'postura') return EstadoCruce.enPostura;
    return EstadoCruce.completada;
  }
}

class CruceModelo {
  /// Duración orientativa de la incubación de huevos de gallina.
  static const int diasIncubacion = 21;

  /// Valor estable para documentos sin `fechaCruce`. Antes se usaba
  /// `DateTime.now()`: el cruce "ocurría hoy", subía al inicio de las listas y
  /// su firma de deduplicación cambiaba en cada lectura. Con una fecha fija y
  /// antigua queda al final de los órdenes por fecha y la firma es estable.
  static final DateTime fechaSinRegistrar = DateTime(1970);

  final String id;
  final String userId;
  final String padreId;
  final String nombrePadre;
  final String madreId;
  final String nombreMadre;

  /// Fecha de pisada/encaste. Si el documento no la traía (registros muy
  /// antiguos) vale [fechaSinRegistrar] y [fechaCruceRegistrada] es `false`:
  /// usa [fechaCruceConocida] para mostrarla.
  final DateTime fechaCruce;

  /// `false` solo en documentos antiguos guardados sin `fechaCruce`.
  final bool fechaCruceRegistrada;
  final String faseLunar;
  final int cantidadPollitos;
  final int pollitosMuertos;
  final int pollitosVivos;

  // 🔥 NUEVOS CAMPOS
  final int pollitosMachos;
  final int pollitosHembras;

  final String pataMarca;
  final String detalleMarca;
  final String? fotoPath;
  final String? notas;

  // ==================== CRUCES 2.0 (todos opcionales / retrocompatibles) ====================
  /// Estado del ciclo. `fechaCruce` significa siempre la fecha de pisada/encaste.
  final EstadoCruce estado;

  /// Huevos puestos a incubar (opcional). Si existe, nacidos <= huevos.
  final int? huevosIncubados;

  /// Fecha real de nacimiento de la camada (solo al completar).
  final DateTime? fechaNacimiento;

  /// Etapa de vida que tenía la madre antes de pasar a `Postura`, para
  /// restaurarla al terminar (si es `null` se restaura `Madrilla`).
  final String? etapaPreviaMadre;

  /// Bytes de la foto decodificados una sola vez (ver `Gallo.fotoBytes`).
  late final Uint8List? fotoBytes = decodificarFotoBase64(fotoPath);

  CruceModelo({
    required this.id,
    required this.userId,
    required this.padreId,
    required this.nombrePadre,
    required this.madreId,
    required this.nombreMadre,
    required this.fechaCruce,
    this.fechaCruceRegistrada = true,
    required this.faseLunar,
    required this.cantidadPollitos,
    required this.pollitosMuertos,
    required this.pollitosVivos,

    // 🔥 INICIALIZAR EN 0 SI NO SE ENVÍAN
    this.pollitosMachos = 0,
    this.pollitosHembras = 0,

    required this.pataMarca,
    required this.detalleMarca,
    this.fotoPath,
    this.notas,
    this.estado = EstadoCruce.completada,
    this.huevosIncubados,
    this.fechaNacimiento,
    this.etapaPreviaMadre,
  });

  // ==================== GETTERS DERIVADOS (no se persisten) ====================
  bool get estaEnPostura => estado == EstadoCruce.enPostura;
  bool get esCamadaCompleta => estado == EstadoCruce.completada;

  /// Fecha de pisada para mostrar; `null` si el registro antiguo no la tenía.
  DateTime? get fechaCruceConocida => fechaCruceRegistrada ? fechaCruce : null;

  /// Pollitos vivos derivados (nacidos - muertos, nunca negativo). En postura: 0.
  int get vivosCalculados {
    if (!esCamadaCompleta) return 0;
    final vivos = cantidadPollitos - pollitosMuertos;
    return vivos < 0 ? 0 : vivos;
  }

  /// Eclosión estimada (orientativa): fecha de pisada + [diasIncubacion].
  DateTime get fechaEclosionEstimada {
    final base = DateTime(fechaCruce.year, fechaCruce.month, fechaCruce.day);
    return DateTime(base.year, base.month, base.day + diasIncubacion);
  }

  /// Días calendario que faltan para la eclosión estimada respecto de [hoy].
  /// Negativo si ya pasó. `null` si la camada no está en postura (los cruces
  /// completados, incluidos los históricos, nunca muestran contador).
  int? diasRestantesAl(DateTime hoy) {
    if (!estaEnPostura || !fechaCruceRegistrada) return null;
    final dia = DateTime.utc(hoy.year, hoy.month, hoy.day);
    final eclosion = fechaEclosionEstimada;
    return DateTime.utc(eclosion.year, eclosion.month, eclosion.day).difference(dia).inDays;
  }

  int? get diasRestantes => diasRestantesAl(DateTime.now());

  /// Copia con cambios (los campos anulables se reemplazan solo si se pasan).
  CruceModelo copyWith({
    EstadoCruce? estado,
    String? etapaPreviaMadre,
    bool limpiarEtapaPreviaMadre = false,
  }) {
    return CruceModelo(
      id: id,
      userId: userId,
      padreId: padreId,
      nombrePadre: nombrePadre,
      madreId: madreId,
      nombreMadre: nombreMadre,
      fechaCruce: fechaCruce,
      fechaCruceRegistrada: fechaCruceRegistrada,
      faseLunar: faseLunar,
      cantidadPollitos: cantidadPollitos,
      pollitosMuertos: pollitosMuertos,
      pollitosVivos: pollitosVivos,
      pollitosMachos: pollitosMachos,
      pollitosHembras: pollitosHembras,
      pataMarca: pataMarca,
      detalleMarca: detalleMarca,
      fotoPath: fotoPath,
      notas: notas,
      estado: estado ?? this.estado,
      huevosIncubados: huevosIncubados,
      fechaNacimiento: fechaNacimiento,
      etapaPreviaMadre: limpiarEtapaPreviaMadre ? null : (etapaPreviaMadre ?? this.etapaPreviaMadre),
    );
  }

  /// Texto de la ubicación del marcaje. Los valores actuales ya incluyen la
  /// parte del cuerpo ("Pata Derecha", "Ala Izquierda"...); los muy antiguos
  /// solo decían "Izquierda"/"Derecha".
  static String normalizarPataMarca(String valor) {
    switch (valor.trim()) {
      case 'Izquierda':
        return 'Pata Izquierda';
      case 'Derecha':
        return 'Pata Derecha';
      case '':
        return 'Sin Marca / Otro';
      default:
        return valor.trim();
    }
  }

  /// RN-02 (Coherencia Biológica) y RN-04 (Progenitores Obligatorios).
  /// Devuelve el mensaje de error o `null` si el cruce es válido.
  ///
  /// [cantidadNacidos] son los pollitos NACIDOS (antes se llamaba
  /// `cantidadHuevos`, aunque siempre recibió los nacidos).
  ///
  /// Reglas por [estado] (Cruces 2.0):
  /// - `enPostura`: solo RN-04 y huevos incubados no negativos (aún no hay camada).
  /// - `completada`: RN-02 como siempre + `nacidos <= huevosIncubados` solo si
  ///   [huevosIncubados] existe. [exigirFechaNacimiento] se activa únicamente al
  ///   registrar un nacimiento (nunca al editar un cruce histórico).
  static String? validarReglasNegocio({
    required String? padreId,
    required String? madreId,
    required int cantidadNacidos,
    required int pollitosMuertos,
    required int pollitosMachos,
    required int pollitosHembras,
    EstadoCruce estado = EstadoCruce.completada,
    int? huevosIncubados,
    DateTime? fechaCruce,
    DateTime? fechaNacimiento,
    bool exigirFechaNacimiento = false,
  }) {
    if (padreId == null || padreId.isEmpty || madreId == null || madreId.isEmpty) {
      return 'Selecciona Padre y Madre';
    }
    if (huevosIncubados != null && huevosIncubados < 0) {
      return 'Las cantidades no pueden ser negativas';
    }
    if (estado == EstadoCruce.enPostura) return null;

    if (cantidadNacidos < 0 || pollitosMuertos < 0 || pollitosMachos < 0 || pollitosHembras < 0) {
      return 'Las cantidades no pueden ser negativas';
    }
    if (huevosIncubados != null && cantidadNacidos > huevosIncubados) {
      return mensajeNacidosExcedidos(cantidadNacidos, huevosIncubados);
    }
    if (pollitosMuertos > cantidadNacidos) {
      return mensajeMuertosExcedidos(pollitosMuertos, cantidadNacidos);
    }
    final int vivos = cantidadNacidos - pollitosMuertos;
    final int sexados = pollitosMachos + pollitosHembras;
    if (sexados > vivos) {
      return mensajeSexadoExcedido(sexados, vivos);
    }
    if (exigirFechaNacimiento && fechaNacimiento == null) {
      return mensajeFechaNacimientoRequerida;
    }
    if (fechaNacimiento != null && fechaCruce != null && _soloDia(fechaNacimiento).isBefore(_soloDia(fechaCruce))) {
      return mensajeNacimientoAntesDeCruce;
    }
    return null;
  }

  static DateTime _soloDia(DateTime f) => DateTime(f.year, f.month, f.day);

  static String mensajeNacidosExcedidos(int nacidos, int huevos) =>
      'Los pollitos nacidos ($nacidos) no pueden superar los huevos incubados ($huevos)';

  static const String mensajeFechaNacimientoRequerida = 'Indica la fecha de nacimiento de la camada';
  static const String mensajeNacimientoAntesDeCruce =
      'La fecha de nacimiento no puede ser anterior a la fecha del cruce';

  static String mensajeMuertosExcedidos(int muertos, int nacidos) =>
      'No puedes registrar más bajas ($muertos) que los pollitos nacidos ($nacidos)';

  static String mensajeSexadoExcedido(int suma, int vivos) =>
      'La suma de machos y hembras ($suma) supera los pollitos vivos actuales ($vivos)';

  /// Caracteres permitidos en el detalle de marcaje de la camada.
  static final RegExp caracteresDetalleMarca = RegExp(r'[a-zA-ZáéíóúÁÉÍÓÚñÑüÜ0-9\s#\-,.]');
  static const int maxDetalleMarca = 80;
  static const String mensajeDetalleMarcaInvalido =
      'Ingresa un detalle válido: mínimo 3 caracteres (letras, números, #, -, coma o punto)';

  /// Detalle opcional del marcaje: si se escribe, 3-80 caracteres permitidos y
  /// al menos una letra o número (no solo símbolos). No exige unicidad.
  static String? validarDetalleMarca(String? valor) {
    final texto = valor?.trim() ?? '';
    if (texto.isEmpty) return null;
    final valido = texto.length >= 3 &&
        texto.length <= maxDetalleMarca &&
        texto.split('').every(caracteresDetalleMarca.hasMatch) &&
        RegExp(r'[a-zA-ZáéíóúÁÉÍÓÚñÑüÜ0-9]').hasMatch(texto);
    return valido ? null : mensajeDetalleMarcaInvalido;
  }

  /// Aplica [validarReglasNegocio] sobre esta instancia. Un cruce histórico
  /// (`completada` sin campos nuevos) se valida exactamente como antes.
  String? validar({bool exigirFechaNacimiento = false}) => validarReglasNegocio(
        padreId: padreId,
        madreId: madreId,
        cantidadNacidos: cantidadPollitos,
        pollitosMuertos: pollitosMuertos,
        pollitosMachos: pollitosMachos,
        pollitosHembras: pollitosHembras,
        estado: estado,
        huevosIncubados: huevosIncubados,
        fechaCruce: fechaCruceConocida,
        fechaNacimiento: fechaNacimiento,
        exigirFechaNacimiento: exigirFechaNacimiento,
      );

  // Convertir a Map (Para Firebase / Backup JSON)
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'userId': userId,
      'padreId': padreId,
      'nombrePadre': nombrePadre,
      'madreId': madreId,
      'nombreMadre': nombreMadre,
      // Sin fecha conocida se conserva ausente (nunca se inventa una)
      'fechaCruce': fechaCruceRegistrada ? fechaCruce.toIso8601String() : null,
      'faseLunar': faseLunar,
      'cantidadPollitos': cantidadPollitos,
      'pollitosMuertos': pollitosMuertos,
      'pollitosVivos': pollitosVivos,
      'pollitosMachos': pollitosMachos, // 🔥 Guardar
      'pollitosHembras': pollitosHembras, // 🔥 Guardar
      'pataMarca': pataMarca,
      'detalleMarca': detalleMarca,
      'fotoPath': fotoPath,
      'notas': notas,
      'estado': estado.valor,
      'huevosIncubados': huevosIncubados,
      'fechaNacimiento': fechaNacimiento?.toIso8601String(),
      'etapaPreviaMadre': etapaPreviaMadre,
    };
  }

  // Crear desde Map (parseo seguro: JSON de backups puede traer num/String)
  factory CruceModelo.fromMap(Map<String, dynamic> map) {
    int toInt(dynamic val) {
      if (val is int) return val;
      if (val is num) return val.toInt();
      if (val is String) return int.tryParse(val) ?? 0;
      return 0;
    }

    int? toIntOpcional(dynamic val) {
      if (val == null) return null;
      if (val is int) return val;
      if (val is num) return val.toInt();
      return int.tryParse(val.toString().trim());
    }

    // Acepta ISO-8601 (formato propio), DateTime o Timestamp de Firestore.
    DateTime? toFecha(dynamic val) {
      if (val == null) return null;
      if (val is DateTime) return val;
      if (val is String) return DateTime.tryParse(val);
      try {
        final fecha = (val as dynamic).toDate();
        if (fecha is DateTime) return fecha;
      } catch (_) {/* no es Timestamp */}
      return DateTime.tryParse(val.toString()); // comportamiento previo

    }

    final etapaPrevia = map['etapaPreviaMadre']?.toString().trim();
    final fechaCruce = toFecha(map['fechaCruce']);

    return CruceModelo(
      id: map['id']?.toString() ?? '',
      userId: map['userId']?.toString() ?? '',
      padreId: map['padreId']?.toString() ?? '',
      nombrePadre: map['nombrePadre']?.toString() ?? 'Desconocido',
      madreId: map['madreId']?.toString() ?? '',
      nombreMadre: map['nombreMadre']?.toString() ?? 'Desconocida',
      fechaCruce: fechaCruce ?? fechaSinRegistrar,
      fechaCruceRegistrada: fechaCruce != null,
      faseLunar: map['faseLunar']?.toString() ?? 'Creciente',
      cantidadPollitos: toInt(map['cantidadPollitos']),
      pollitosMuertos: toInt(map['pollitosMuertos']),
      pollitosVivos: toInt(map['pollitosVivos']),
      pollitosMachos: toInt(map['pollitosMachos']), // 🔥 Recuperar
      pollitosHembras: toInt(map['pollitosHembras']), // 🔥 Recuperar
      pataMarca: map['pataMarca']?.toString() ?? 'Sin Marca / Otro',
      detalleMarca: map['detalleMarca']?.toString() ?? '',
      fotoPath: map['fotoPath']?.toString(),
      notas: map['notas']?.toString(),
      // Cruces 2.0: ausentes en registros históricos => defaults seguros
      estado: EstadoCruce.desdeValor(map['estado']),
      huevosIncubados: toIntOpcional(map['huevosIncubados']),
      fechaNacimiento: toFecha(map['fechaNacimiento']),
      etapaPreviaMadre: (etapaPrevia == null || etapaPrevia.isEmpty) ? null : etapaPrevia,
    );
  }
}
