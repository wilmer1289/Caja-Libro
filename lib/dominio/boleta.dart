import 'almacen.dart';
import 'boleta_dia.dart';
import 'categoria.dart';
import 'enums.dart';
import 'igv.dart';
import 'mercaderia.dart';
import 'monto_en_letras.dart';
import 'movimiento.dart';
import 'negocio.dart';
import 'recibo.dart';
import 'reglas_mercaderia.dart';
import 'servicio.dart';
import 'tablas_sunat.dart';

/// Una línea del comprobante: cantidad, unidad, descripción y valores.
class ItemComprobante {
  const ItemComprobante({
    required this.cantidad,
    required this.unidad,
    required this.descripcion,
    required this.valorVenta,
    this.descuento = 0,
    this.codigo = '',
  });

  /// En milésimas (ver `Cantidad`).
  final int cantidad;

  /// El código de la factura electrónica (catálogo 03): NIU, KGM, ZZ…
  final String unidad;
  final String descripcion;
  final String codigo;

  /// Valor de venta de la línea, sin IGV y con el descuento ya restado.
  final int valorVenta;

  /// El descuento de la línea, sin IGV.
  final int descuento;

  /// En soles por unidad, sin IGV y antes del descuento.
  double get valorUnitario => cantidad == 0
      ? 0
      : (valorVenta + descuento) / 100 / (cantidad / Cantidad.escala);

  /// Las líneas de una venta guardada, con los datos de cada producto.
  static List<ItemComprobante> de(
    Iterable<LineaAlmacen> lineas,
    Mercaderia? Function(String id) producto,
  ) => [
    for (final l in lineas)
      _item(
        producto(l.mercaderiaId),
        l.mercaderiaId,
        l.cantidad,
        l.importe ?? 0,
        l.descuento,
      ),
  ];

  /// Las líneas de una venta que todavía no se guarda, para verla antes.
  static List<ItemComprobante> deNuevas(
    Iterable<LineaNueva> lineas,
    Mercaderia? Function(String id) producto,
  ) => [
    for (final l in lineas)
      _item(
        producto(l.mercaderiaId),
        l.mercaderiaId,
        l.cantidad,
        l.importe,
        l.descuento,
      ),
  ];

  /// Los servicios de una venta: uno por línea, como una unidad de
  /// servicio (ZZ).
  static List<ItemComprobante> deServicios(
    Iterable<ServicioVendido> servicios,
  ) => [
    for (final s in servicios)
      ItemComprobante(
        cantidad: Cantidad.escala,
        unidad: unidadServicio,
        descripcion: s.descripcion,
        valorVenta: s.importe,
      ),
  ];

  /// La unidad de los servicios en la factura (catálogo 03).
  static const unidadServicio = 'ZZ';

  static ItemComprobante _item(
    Mercaderia? p,
    String id,
    int cantidad,
    int importe,
    int descuento,
  ) => ItemComprobante(
    cantidad: cantidad,
    unidad: p?.codigoUnidadFactura ?? TablasSunat.unidadFacturaSuelta,
    descripcion: p?.nombre ?? id,
    codigo: p?.codigo ?? '',
    valorVenta: importe,
    descuento: descuento,
  );
}

/// El papel de una venta o de un adelanto de cliente.
///
/// Por dentro, la venta lleva el tipo de comprobante que le corresponde:
/// factura (01, serie F001) si el cliente tiene RUC o es una exportación, y
/// boleta (03, serie B001) en los demás casos. La app la numera sola al
/// guardar.
///
/// Pero la app todavía no manda nada a SUNAT (eso llega con el PSE), así
/// que lo que se imprime es una **nota de venta**: le sirve al cliente como
/// constancia, pero no es comprobante de pago. Decidido con Wilmer el
/// 2026-12-03: ponerle «boleta electrónica» a un papel que SUNAT no
/// recibió le podía traer problemas al negocio.
///
/// Las ventas de antes del inventario se emitieron como boleta de control
/// interno: esas se siguen mostrando así, con su número de siempre.
class Boleta {
  const Boleta({
    required this.negocio,
    required this.movimiento,
    this.items = const [],
    this.medios,
    this.nota,
  });

  /// La boleta del día: una sola línea con el total de las ventas de hasta
  /// S/ 5 que se hicieron sin comprobante. `medios` dice cómo se pagaron.
  factory Boleta.delDia(
    Negocio negocio,
    BoletaDia boleta, {
    String medios = 'Varios',
  }) {
    final movimiento = Movimiento(
      id: boleta.id,
      numero: 0,
      tipo: Tipo.entro,
      centavos: boleta.centavos,
      categoriaId: Categoria.ventas.id,
      concepto: boleta.descripcion,
      medio: MedioPago.efectivo,
      fecha: boleta.fecha,
      creadoEn: boleta.emitidaEn,
      actualizadoEn: boleta.emitidaEn,
      igvCentavos: boleta.igvCentavos,
      docTipo: TablasSunat.boleta,
      docSerie: boleta.serie,
      docNumero: '${boleta.numero}',
      sync: EstadoSync.local,
    );
    return Boleta(
      negocio: negocio,
      movimiento: movimiento,
      items: [
        ItemComprobante(
          cantidad: Cantidad.escala,
          unidad: TablasSunat.unidadFacturaSuelta,
          descripcion: boleta.descripcion,
          valorVenta: boleta.baseCentavos,
        ),
      ],
      medios: medios,
      nota:
          'Boleta del día: resume las ventas de hasta S/ 5.00 que no '
          'llevaron comprobante.',
    );
  }

  final Negocio negocio;
  final Movimiento movimiento;

  /// Los productos y servicios de la venta. Sin ellos, el comprobante lleva
  /// una sola línea con la descripción del movimiento (una venta de antes
  /// del inventario).
  final List<ItemComprobante> items;

  /// Cómo se pagó, cuando no es un solo medio: en la boleta del día.
  final String? medios;

  /// Una línea más al pie del documento.
  final String? nota;

  /// Desde este monto, el comprobante lleva el nombre y el documento del
  /// cliente. Por debajo es opcional y sale "Clientes varios".
  static const umbralIdentificacionCentavos = 70000; // S/ 700.00

  /// Hasta este monto, si el cliente no la pide, la venta puede quedar sin
  /// boleta (Reglamento de Comprobantes de Pago, artículo 4).
  static const topeSinComprobanteCentavos = 500; // S/ 5.00

  /// La serie de la boleta de control interno de antes del inventario.
  static const serie = 'B001';

  /// Qué movimientos llevan comprobante.
  static bool corresponde(Categoria categoria) =>
      categoria.tipo == Tipo.entro &&
      (categoria.id == Categoria.ventas.id ||
          categoria.id == Categoria.anticipos.id);

  static bool exigeCliente(int centavos) =>
      centavos >= umbralIdentificacionCentavos;

  /// Una venta de antes del inventario: ya se emitió como boleta interna.
  bool get deControlInterno =>
      movimiento.comprobante == null &&
      movimiento.numeroBoleta != null &&
      movimiento.numero > 0;

  /// El comprobante que le corresponde: el guardado o, antes de guardar,
  /// el que le tocará según el documento del cliente.
  Comprobante get _comprobante {
    final guardado = movimiento.comprobante;
    if (guardado != null) return guardado;
    try {
      return ReglasMercaderia.comprobanteDeVenta(
        documentoCliente: movimiento.documentoContraparte,
        exportacion: movimiento.exportacion,
      );
    } on ArgumentError {
      return const Comprobante(
        tipo: TablasSunat.boleta,
        serie: ReglasMercaderia.serieBoleta,
      );
    }
  }

  /// Si le corresponde factura: el cliente dio su RUC o es exportación.
  bool get esFactura =>
      !deControlInterno && _comprobante.tipo == TablasSunat.factura;

  /// "Nota de venta", o "Boleta de venta" la de control interno.
  String get nombre => deControlInterno ? 'Boleta de venta' : 'Nota de venta';

  /// Lo que va en el recuadro del documento.
  String get titulo => deControlInterno ? 'BOLETA DE VENTA' : 'NOTA DE VENTA';

  String get subtitulo =>
      deControlInterno ? 'DE CONTROL INTERNO' : 'NO ES COMPROBANTE DE PAGO';

  /// Si ya tiene número (se asigna al guardar).
  bool get numerado => deControlInterno
      ? movimiento.numeroBoleta != null
      : (movimiento.docNumero ?? '').isNotEmpty;

  /// "F001-00000012", con ceros como en un talonario de verdad.
  String get numero {
    if (deControlInterno) {
      return '$serie-'
          '${(movimiento.numeroBoleta ?? 0).toString().padLeft(8, '0')}';
    }
    final doc = _comprobante;
    final correlativo = int.tryParse(doc.numero)?.toString() ?? doc.numero;
    return '${doc.serie}-${correlativo.padLeft(8, '0')}';
  }

  /// Como va en el recuadro: "F001 - 00000012".
  String get numeroImpreso => numero.replaceFirst('-', ' - ');

  String get cliente {
    final nombre = (movimiento.contraparte ?? '').trim();
    return nombre.isEmpty ? 'Clientes varios' : nombre;
  }

  String get documentoCliente => (movimiento.documentoContraparte ?? '').trim();

  /// "RUC" con 11 dígitos, "DNI" con 8.
  String get tipoDocumento => documentoCliente.length == 11 ? 'RUC' : 'DNI';

  String get descripcion => movimiento.descripcionFormato;

  /// Valor de venta e IGV. Si el movimiento no está afecto, todo es valor de
  /// venta y el IGV es cero.
  ({int base, int igv}) get desglose => movimiento.tieneIgv
      ? (base: movimiento.baseCentavos, igv: movimiento.igvCentavos)
      : (base: movimiento.centavos, igv: 0);

  /// La suma de los descuentos de las líneas, sin IGV.
  int get descuentos => items.fold(0, (t, i) => t + i.descuento);

  /// Cómo se llama el valor de venta en los totales.
  String get rotuloBase => movimiento.exportacion
      ? 'EXPORTACIÓN'
      : desglose.igv > 0
      ? 'OP. GRAVADA'
      : 'OP. INAFECTA';

  int get total => movimiento.centavos;

  String get montoEnLetras => MontoEnLetras.soles(total);

  String get medioDetallado => medioConDetalle(movimiento);

  /// Lo que va en «MEDIO DE PAGO».
  String get medioDePago => medios ?? movimiento.medio.etiqueta;

  /// CONTADO, o CRÉDITO si el cliente se la llevó fiada.
  String get formaDePago => movimiento.esFiado ? 'CRÉDITO' : 'CONTADO';

  /// Tasa que se imprime junto al IGV.
  static int get tasaIgvPorcentaje => (Igv.tasa * 100).round();
}
