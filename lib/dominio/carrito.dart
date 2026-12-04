import 'almacen.dart';
import 'igv.dart';
import 'importe.dart';
import 'mercaderia.dart';
import 'movimiento.dart';
import 'servicio.dart';

/// Un producto de lo que lleva el cliente en «Atender».
///
/// Todo va como lo ve el cliente: el precio con IGV, y el descuento también.
/// El IGV se separa recién al cobrar, una sola vez para toda la venta (ver
/// [Carrito.lineasSinIgv]).
class LineaCarrito {
  const LineaCarrito({
    required this.producto,
    required this.cantidad,
    required this.precio,
    this.descuento = 0,
  });

  final Mercaderia producto;

  /// En milésimas de la unidad del stock (ver [Cantidad]).
  final int cantidad;

  /// Por unidad, con IGV, en centavos: el precio del producto al agregarlo.
  final int precio;

  /// De toda la línea, con IGV, en centavos.
  final int descuento;

  /// Cantidad por precio, redondeado al céntimo.
  int get bruto =>
      ((BigInt.from(precio) * BigInt.from(cantidad) +
                  BigInt.from(Cantidad.escala ~/ 2)) ~/
              BigInt.from(Cantidad.escala))
          .toInt();

  /// Lo que paga el cliente por esta línea.
  int get total => bruto - descuento;

  LineaCarrito copiarCon({int? cantidad, int? descuento}) => LineaCarrito(
    producto: producto,
    cantidad: cantidad ?? this.cantidad,
    precio: precio,
    descuento: descuento ?? this.descuento,
  );
}

/// Un servicio de lo que lleva el cliente: un delivery, una instalación.
/// No sale del almacén, pero va en la misma venta y en la misma boleta que
/// los productos.
class ServicioCarrito {
  const ServicioCarrito({required this.descripcion, required this.monto});

  final String descripcion;

  /// Lo que paga el cliente por él, con IGV, en centavos.
  final int monto;
}

/// Las cuentas de lo que lleva el cliente.
class Carrito {
  /// Lo que paga el cliente por los productos, con IGV.
  static int total(Iterable<LineaCarrito> lineas) =>
      lineas.fold(0, (suma, l) => suma + l.total);

  /// Lo que paga el cliente por los servicios, con IGV.
  static int totalServicios(Iterable<ServicioCarrito> servicios) =>
      servicios.fold(0, (suma, s) => suma + s.monto);

  /// Cuántas cosas lleva: 2 paquetes y 1.5 kg son 2 líneas.
  static int productos(Iterable<LineaCarrito> lineas) => lineas.length;

  /// «3 productos», «1 producto y 1 servicio», «2 servicios».
  static String resumen(int productos, int servicios) {
    String de(int n, String uno, String varios) =>
        n == 1 ? '1 $uno' : '$n $varios';
    if (servicios == 0) return de(productos, 'producto', 'productos');
    if (productos == 0) return de(servicios, 'servicio', 'servicios');
    return '${de(productos, 'producto', 'productos')} y '
        '${de(servicios, 'servicio', 'servicios')}';
  }

  /// Lo que falta para poder cobrar, o null si se puede.
  static String? problema(
    List<LineaCarrito> lineas, {
    List<ServicioCarrito> servicios = const [],
  }) {
    if (lineas.isEmpty && servicios.isEmpty) {
      return 'Agrega al menos un producto o un servicio.';
    }
    for (final s in servicios) {
      if (s.descripcion.trim().isEmpty) return 'Un servicio no tiene nombre.';
      if (s.monto <= 0) return 'Revisa cuánto cobras por ${s.descripcion}.';
    }
    for (final l in lineas) {
      if (!l.producto.tienePrecio) {
        return '${l.producto.nombre} no tiene precio de venta.';
      }
      if (l.cantidad <= 0) {
        return 'Revisa la cantidad de ${l.producto.nombre}.';
      }
      if (l.descuento < 0 || l.descuento >= l.bruto) {
        return 'El descuento de ${l.producto.nombre} tiene que ser menor que '
            'lo que cuesta.';
      }
    }
    final suma = total(lineas) + totalServicios(servicios);
    if (suma <= 0 || suma > Importe.maximoCentavos) {
      return 'El total no es válido.';
    }
    return null;
  }

  /// Lo que llevaba el cliente en una venta ya guardada, para corregirla
  /// en «Atender»: cada producto con su precio por unidad y su descuento,
  /// con IGV, sacados de su línea del kardex. Por el redondeo, el total
  /// puede quedar a un céntimo del original. Un producto que ya no existe
  /// no vuelve.
  static List<LineaCarrito> desdeVenta(
    Iterable<LineaAlmacen> lineas,
    Mercaderia? Function(String id) producto,
  ) => [
    for (final l in lineas)
      if (producto(l.mercaderiaId) case final p? when l.cantidad > 0)
        LineaCarrito(
          producto: p,
          cantidad: l.cantidad,
          precio:
              ((BigInt.from(Igv.agregar((l.importe ?? 0) + l.descuento)) *
                              BigInt.from(Cantidad.escala) +
                          BigInt.from(l.cantidad ~/ 2)) ~/
                      BigInt.from(l.cantidad))
                  .toInt(),
          descuento: Igv.agregar(l.descuento),
        ),
  ];

  /// Los servicios de una venta ya guardada, con IGV. Una venta de un solo
  /// servicio de antes (sin la lista) vuelve como un servicio por el total.
  static List<ServicioCarrito> serviciosDeVenta(
    Movimiento venta, {
    bool sinProductos = false,
  }) {
    if (venta.servicios.isNotEmpty) {
      return [
        for (final s in venta.servicios)
          ServicioCarrito(
            descripcion: s.descripcion,
            monto: Igv.agregar(s.importe),
          ),
      ];
    }
    if (sinProductos &&
        venta.mercaderiaId == null &&
        venta.costoCentavos == 0) {
      final nombre = venta.concepto.trim().isNotEmpty
          ? venta.concepto.trim()
          : (venta.mercaderiaNombre ?? '').trim().isNotEmpty
          ? venta.mercaderiaNombre!.trim()
          : 'Servicio';
      return [
        ServicioCarrito(
          descripcion: nombre,
          monto: venta.exportacion
              ? Igv.agregar(venta.centavos)
              : venta.centavos,
        ),
      ];
    }
    return const [];
  }

  /// Las líneas como las guarda el kardex: importes sin IGV que suman
  /// **exactamente** el valor de venta del total, `Igv.desagregar(total)`.
  ///
  /// Separar el IGV de cada línea por su cuenta y sumar después se puede ir
  /// de un céntimo, y entonces las líneas no cuadran con la venta. Por eso
  /// el valor de venta se reparte en proporción a lo que paga cada línea, y
  /// los céntimos del redondeo van a las de mayor resto.
  static List<LineaNueva> lineasSinIgv(List<LineaCarrito> lineas) =>
      repartir(lineas).lineas;

  /// Como [lineasSinIgv], con los servicios: productos y servicios se
  /// reparten juntos el valor de venta del total, así que las líneas del
  /// kardex más los servicios suman exacto lo que va a la cuenta de ventas.
  static ({List<LineaNueva> lineas, List<ServicioVendido> servicios}) repartir(
    List<LineaCarrito> lineas, [
    List<ServicioCarrito> servicios = const [],
  ]) {
    final totales = [
      for (final l in lineas) l.total,
      for (final s in servicios) s.monto,
    ];
    final total = totales.fold(0, (suma, t) => suma + t);
    if (total <= 0) return (lineas: const [], servicios: const []);
    final base = Igv.desagregar(total).base;
    final grandeTotal = BigInt.from(total);
    final cocientes = <int>[];
    final restos = <BigInt>[];
    var repartido = 0;
    for (final t in totales) {
      final parte = BigInt.from(t) * BigInt.from(base);
      final cociente = (parte ~/ grandeTotal).toInt();
      cocientes.add(cociente);
      restos.add(parte % grandeTotal);
      repartido += cociente;
    }
    final orden = List<int>.generate(totales.length, (i) => i)
      ..sort((a, b) {
        final porResto = restos[b].compareTo(restos[a]);
        return porResto != 0 ? porResto : a.compareTo(b);
      });
    for (var k = 0; k < base - repartido; k++) {
      cocientes[orden[k % orden.length]]++;
    }
    return (
      lineas: [
        for (var i = 0; i < lineas.length; i++)
          LineaNueva(
            mercaderiaId: lineas[i].producto.id,
            cantidad: lineas[i].cantidad,
            importe: cocientes[i],
            descuento:
                (BigInt.from(lineas[i].descuento) *
                        BigInt.from(base) ~/
                        grandeTotal)
                    .toInt(),
          ),
      ],
      servicios: [
        for (var j = 0; j < servicios.length; j++)
          ServicioVendido(
            descripcion: servicios[j].descripcion.trim(),
            importe: cocientes[lineas.length + j],
          ),
      ],
    );
  }
}

/// Lo que se manda a «Cobrar»: lo que lleva el cliente en «Atender», con
/// sus productos y sus servicios.
class Cobro {
  const Cobro({this.lineas = const [], this.servicios = const []});

  const Cobro.productos(this.lineas) : servicios = const [];

  /// Un servicio solo: no descuenta nada del inventario.
  factory Cobro.servicio({required String descripcion, required int monto}) =>
      Cobro(
        servicios: [ServicioCarrito(descripcion: descripcion, monto: monto)],
      );

  final List<LineaCarrito> lineas;

  /// Delivery, instalación, una inyección: lo que no sale del almacén.
  final List<ServicioCarrito> servicios;

  /// Sólo servicios: nada sale del almacén.
  bool get esServicio => lineas.isEmpty && servicios.isNotEmpty;

  /// Lo que paga el cliente, con IGV.
  int get total => Carrito.total(lineas) + Carrito.totalServicios(servicios);

  /// «3 productos», «1 producto y 1 servicio» o «Servicio: Delivery».
  String get resumen {
    if (esServicio && servicios.length == 1) {
      return 'Servicio: ${servicios.single.descripcion}';
    }
    return Carrito.resumen(lineas.length, servicios.length);
  }

  /// Lo que se guarda: las líneas del kardex y los servicios, sin IGV.
  ({List<LineaNueva> lineas, List<ServicioVendido> servicios}) get sinIgv =>
      Carrito.repartir(lineas, servicios);
}
