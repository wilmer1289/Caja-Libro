import 'dart:typed_data';

/// Cómo se valúa el inventario. SUNAT no deja cambiarlo sin autorización
/// (artículo 62 de la Ley del Impuesto a la Renta), así que se elige una vez.
/// Por ahora la app sólo trabaja con promedio ponderado.
enum MetodoValuacion {
  promedio('Promedio ponderado');

  const MetodoValuacion(this.etiqueta);
  final String etiqueta;

  /// Lo que no se reconoce, o una base de antes de la v9, es promedio.
  static MetodoValuacion desdeBd(String? nombre) {
    for (final m in values) {
      if (m.name == nombre) return m;
    }
    return promedio;
  }
}

/// Los datos del negocio y los saldos con que abre el libro.
///
/// Son los de la hoja DATOS del Excel, más los del encabezado de los formatos
/// oficiales:
///
/// - El **Formato 1.1** pide PERÍODO, RUC y razón social.
/// - El **Formato 1.2** pide además la entidad financiera y el código de la
///   cuenta corriente.
///
/// El saldo inicial no es un detalle: la primera línea del Formato 1.1 es
/// justamente el saldo con que arranca el período. Sin él, el libro empieza
/// en cero y ningún negocio de verdad empieza en cero.
class Negocio {
  const Negocio({
    this.razonSocial = '',
    this.documento = '',
    this.direccion = '',
    this.entidadFinanciera = '',
    this.cuentaCorriente = '',
    this.saldoInicialCaja = 0,
    this.saldoInicialBanco = 0,
    this.inicioPeriodo,
    this.tesorero = '',
    this.metodoValuacion = MetodoValuacion.promedio,
    this.kardexDesde,
    this.vendeAlExterior = false,
    this.margenGanancia = margenPorDefecto,
    this.logo,
  });

  /// "LIBERTAD SA", o el nombre de la bodega.
  final String razonSocial;

  /// RUC de la empresa o DNI de la persona.
  final String documento;

  final String direccion;

  /// Para el Formato 1.2: "BBVA".
  final String entidadFinanciera;
  final String cuentaCorriente;

  /// Con cuánto abre el período, en centavos.
  final int saldoInicialCaja;
  final int saldoInicialBanco;

  /// Primer día del período que cubre el libro. Null mientras no se configuró.
  final DateTime? inicioPeriodo;

  /// Quién está a cargo de la caja: sale en cada recibo y en el acta de
  /// arqueo. Es el valor de arranque; en cada recibo se puede cambiar.
  final String tesorero;

  /// El método del kardex. Sale en el encabezado del Formato 13.1.
  final MetodoValuacion metodoValuacion;

  /// El día del primer inventario inicial: desde ahí corre el kardex. Null
  /// mientras no se puso ninguno.
  final DateTime? kardexDesde;

  /// Si vende al exterior. Sólo entonces «Cobrar» ofrece la venta de
  /// exportación, que no lleva IGV: a una bodega no le sirve verla.
  final bool vendeAlExterior;

  /// La ganancia que se sugiere al poner un precio, en porcentaje sobre el
  /// costo sin IGV: con 20, un costo de S/ 30 sugiere S/ 36 más el IGV.
  final int margenGanancia;

  static const margenPorDefecto = 20;

  /// El logo, en PNG, ya achicado al subirlo. Sale en los papeles en
  /// lugar de las iniciales. Null mientras no se sube uno.
  final Uint8List? logo;

  /// Las ganancias que se pueden elegir para la sugerencia.
  static const margenes = [10, 15, 20, 25, 30, 35, 40, 50, 60, 80, 100];

  static const vacio = Negocio();

  /// Con esto alcanza para emitir el Formato 1.1 y los recibos.
  bool get completo =>
      razonSocial.trim().isNotEmpty &&
      documento.trim().isNotEmpty &&
      inicioPeriodo != null;

  /// El 1.2 pide dos datos más que el 1.1.
  bool get completoParaBanco =>
      completo &&
      entidadFinanciera.trim().isNotEmpty &&
      cuentaCorriente.trim().isNotEmpty;

  int saldoInicialDe(bool esCaja) =>
      esCaja ? saldoInicialCaja : saldoInicialBanco;

  Negocio copiarCon({
    String? razonSocial,
    String? documento,
    String? direccion,
    String? entidadFinanciera,
    String? cuentaCorriente,
    int? saldoInicialCaja,
    int? saldoInicialBanco,
    DateTime? inicioPeriodo,
    String? tesorero,
    MetodoValuacion? metodoValuacion,
    DateTime? kardexDesde,
    bool? vendeAlExterior,
    int? margenGanancia,
    Uint8List? logo,
    bool quitarLogo = false,
  }) {
    return Negocio(
      razonSocial: razonSocial ?? this.razonSocial,
      documento: documento ?? this.documento,
      direccion: direccion ?? this.direccion,
      entidadFinanciera: entidadFinanciera ?? this.entidadFinanciera,
      cuentaCorriente: cuentaCorriente ?? this.cuentaCorriente,
      saldoInicialCaja: saldoInicialCaja ?? this.saldoInicialCaja,
      saldoInicialBanco: saldoInicialBanco ?? this.saldoInicialBanco,
      inicioPeriodo: inicioPeriodo ?? this.inicioPeriodo,
      tesorero: tesorero ?? this.tesorero,
      metodoValuacion: metodoValuacion ?? this.metodoValuacion,
      kardexDesde: kardexDesde ?? this.kardexDesde,
      vendeAlExterior: vendeAlExterior ?? this.vendeAlExterior,
      margenGanancia: margenGanancia ?? this.margenGanancia,
      logo: quitarLogo ? null : logo ?? this.logo,
    );
  }

  Map<String, Object?> aMapa() => {
    'id': 1,
    'razon_social': razonSocial,
    'documento': documento,
    'direccion': direccion,
    'entidad_financiera': entidadFinanciera,
    'cuenta_corriente': cuentaCorriente,
    'saldo_inicial_caja': saldoInicialCaja,
    'saldo_inicial_banco': saldoInicialBanco,
    'inicio_periodo': inicioPeriodo?.millisecondsSinceEpoch,
    'tesorero': tesorero,
    'metodo_valuacion': metodoValuacion.name,
    'kardex_desde': kardexDesde?.millisecondsSinceEpoch,
    'vende_exterior': vendeAlExterior ? 1 : 0,
    'margen_ganancia': margenGanancia,
    'logo': logo,
  };

  factory Negocio.desdeMapa(Map<String, Object?> m) => Negocio(
    razonSocial: (m['razon_social'] as String?) ?? '',
    documento: (m['documento'] as String?) ?? '',
    direccion: (m['direccion'] as String?) ?? '',
    entidadFinanciera: (m['entidad_financiera'] as String?) ?? '',
    cuentaCorriente: (m['cuenta_corriente'] as String?) ?? '',
    saldoInicialCaja: (m['saldo_inicial_caja'] as int?) ?? 0,
    saldoInicialBanco: (m['saldo_inicial_banco'] as int?) ?? 0,
    inicioPeriodo: m['inicio_periodo'] == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(m['inicio_periodo']! as int),
    tesorero: (m['tesorero'] as String?) ?? '',
    metodoValuacion: MetodoValuacion.desdeBd(m['metodo_valuacion'] as String?),
    kardexDesde: m['kardex_desde'] == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(m['kardex_desde']! as int),
    vendeAlExterior: m['vende_exterior'] == 1,
    margenGanancia: (m['margen_ganancia'] as int?) ?? margenPorDefecto,
    logo: _bytes(m['logo']),
  );

  /// SQLite devuelve el BLOB como `Uint8List`; vacío es lo mismo que nada.
  static Uint8List? _bytes(Object? valor) => switch (valor) {
    final Uint8List b when b.isNotEmpty => b,
    final List<int> b when b.isNotEmpty => Uint8List.fromList(b),
    _ => null,
  };
}
