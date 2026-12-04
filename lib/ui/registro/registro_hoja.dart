import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/formato.dart';
import '../../core/tema.dart';
import '../../datos/export/exportador_pdf.dart';
import '../../datos/export/impresion.dart';
import '../../datos/local/evidencias.dart';
import '../../datos/local/selector_voucher.dart';
import '../../datos/ocr/lector_voucher.dart';
import '../../dominio/almacen.dart';
import '../../dominio/banco.dart';
import '../../dominio/boleta.dart';
import '../../dominio/carrito.dart';
import '../../dominio/categoria.dart';
import '../../dominio/efectivo.dart';
import '../../dominio/enums.dart';
import '../../dominio/fiado.dart';
import '../../dominio/igv.dart';
import '../../dominio/importe.dart';
import '../../dominio/kardex.dart';
import '../../dominio/lectura_voucher.dart';
import '../../dominio/mercaderia.dart';
import '../../dominio/movimiento.dart';
import '../../dominio/pcge.dart';
import '../../dominio/recibo.dart';
import '../../dominio/reglas_mercaderia.dart';
import '../../dominio/servicio.dart';
import '../../dominio/tablas_sunat.dart';
import '../../estado/estado_caja.dart';
import '../fiado/fiado_componentes.dart';
import 'cobro_componentes.dart';
import 'nueva_categoria.dart';
import 'paso_comprobante.dart';
import 'paso_datos.dart';
import 'paso_efectivo.dart';
import 'linea_producto.dart';
import 'paso_productos.dart';
import 'paso_voucher.dart';
import 'pie_registro.dart';
import 'registro_componentes.dart';

/// Formulario de registro. Se abre ya sabiendo si es entrada o salida: el
/// usuario toca "Entró" o "Salió", nunca un formulario neutro donde después
/// tiene que elegir el signo (§4.1).
///
/// En efectivo, el documento de la contraparte está plegado: una bodega anota
/// monto, categoría y listo. Por banco, todo lo que pide el Formato 1.2 —el
/// voucher, el N° de operación, quién pagó, su vínculo— va en un paso propio,
/// "Voucher", después de los datos.
class RegistroHoja extends StatefulWidget {
  const RegistroHoja({
    super.key,
    required this.tipo,
    this.enDialogo = false,
    this.onAbrirCaja,
    this.original,
    this.lineasOriginales = const [],
    this.lineasIniciales = const [],
    this.categoriaInicialId,
    this.cobro,
    this.clienteFiadoInicial,
  });

  final Tipo tipo;

  /// En un cobro de fiado: de quién es el pago, ya elegido. Lo usa
  /// «Registrar un pago» desde la cuenta del cliente.
  final String? clienteFiadoInicial;

  /// Lo que se cobra desde «Atender». Con él, el formulario es «Cobrar»: la
  /// categoría es Ventas, el total viene calculado y no hay paso Productos.
  final Cobro? cobro;

  /// Lleva a abrir la caja. En efectivo no se registra sin una caja
  /// abierta, y el aviso ofrece ir directo a abrirla.
  final VoidCallback? onAbrirCaja;

  /// En escritorio el formulario va en una ventana centrada, no en una hoja
  /// que sube desde abajo: esa es la forma del celular, y en un monitor de
  /// 1920px ocupa todo el ancho para pedir cuatro datos.
  final bool enDialogo;

  /// Si se corrige un error, el formulario parte de este movimiento y lo
  /// reemplaza sin borrar el original.
  final Movimiento? original;
  final List<LineaAlmacen> lineasOriginales;

  /// Líneas ya preparadas por un pedido del almacenero. Conservan la unidad
  /// de compra cuando corresponda.
  final List<LineaNueva> lineasIniciales;

  /// Categoría sugerida al abrir el registro desde una acción contextual,
  /// como «Registrar compra» dentro del inventario.
  final String? categoriaInicialId;

  /// Devuelve el movimiento guardado, con sus números, o null si se cerró sin
  /// guardar.
  static Future<Movimiento?> abrir(
    BuildContext context,
    Tipo tipo, {
    VoidCallback? onAbrirCaja,
    Movimiento? original,
    List<LineaAlmacen> lineasOriginales = const [],
    List<LineaNueva> lineasIniciales = const [],
    String? categoriaInicialId,
    Cobro? cobro,
    String? clienteFiadoInicial,
  }) {
    final esEscritorio = MediaQuery.sizeOf(context).width >= 900;

    if (!esEscritorio) {
      return showModalBottomSheet<Movimiento>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Tokens.superficie,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        useSafeArea: true,
        builder: (_) => ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.94,
          ),
          child: RegistroHoja(
            tipo: tipo,
            onAbrirCaja: onAbrirCaja,
            original: original,
            lineasOriginales: lineasOriginales,
            lineasIniciales: lineasIniciales,
            categoriaInicialId: categoriaInicialId,
            cobro: cobro,
            clienteFiadoInicial: clienteFiadoInicial,
          ),
        ),
      );
    }

    return showGeneralDialog<Movimiento>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Cerrar',
      barrierColor: Tokens.cromo.withValues(alpha: 0.45),
      transitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (context, _, _) {
        // Ancha: en escritorio sobra pantalla, y a lo ancho el formulario
        // entra en dos columnas sin tener que desplazarse para guardar.
        final pantalla = MediaQuery.sizeOf(context);
        return Center(
          child: SizedBox(
            width: (pantalla.width - 64).clamp(320.0, 880.0),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: (pantalla.height - 48).clamp(360.0, 820.0),
              ),
              child: Material(
                color: Tokens.superficie,
                clipBehavior: Clip.antiAlias,
                elevation: 24,
                shadowColor: const Color(0x552A1A0C),
                borderRadius: BorderRadius.circular(24),
                child: RegistroHoja(
                  tipo: tipo,
                  enDialogo: true,
                  onAbrirCaja: onAbrirCaja,
                  original: original,
                  lineasOriginales: lineasOriginales,
                  lineasIniciales: lineasIniciales,
                  categoriaInicialId: categoriaInicialId,
                  cobro: cobro,
                  clienteFiadoInicial: clienteFiadoInicial,
                ),
              ),
            ),
          ),
        );
      },
      // Entra creciendo apenas: un diálogo que aparece de golpe se siente
      // duro, y uno que crece desde cero se siente lento.
      transitionBuilder: (context, animacion, _, hijo) {
        final curva = CurvedAnimation(
          parent: animacion,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeIn,
        );
        return FadeTransition(
          opacity: curva,
          child: ScaleTransition(
            scale: Tween(begin: 0.96, end: 1.0).animate(curva),
            child: hijo,
          ),
        );
      },
    );
  }

  @override
  State<RegistroHoja> createState() => _RegistroHojaState();
}

/// Los pasos del registro. Sólo aparecen los que hacen falta: en efectivo
/// siempre se anota con cuánto pagó y el vuelto, porque de eso vive el cierre
/// de caja; por banco, el voucher, porque de eso vive el Libro Bancos.
enum _Paso {
  datos('Datos'),
  productos('Productos'),
  voucher('Voucher'),
  pago('Pago en efectivo'),
  comprobante('Comprobante');

  const _Paso(this.etiqueta);
  final String etiqueta;
}

class _RegistroHojaState extends State<RegistroHoja> {
  final _monto = TextEditingController();
  final _concepto = TextEditingController();
  final _serieComprobanteProveedor = TextEditingController();
  final _numeroComprobanteProveedor = TextEditingController();
  final List<LineaProductoBorrador> _lineas = [];

  /// Si el comprobante de lo que sale trae IGV. Null mientras nadie toca
  /// el interruptor: entonces manda [_traeIgvPorDefecto].
  bool? _traeIgvElegido;
  bool _ventaExportacion = false;
  bool _ventaEsServicio = false;
  String _tipoComprobanteProveedor = TablasSunat.factura;
  String? _errorProductos;
  String? _errorComprobanteProveedor;
  bool _intentoProductos = false;
  String? _rutaVoucherOriginal;

  bool get _compraMercaderia => _categoriaId == 'mercaderia';
  bool get _venta => _categoriaId == 'ventas';
  bool get _pideProductos => _compraMercaderia || _venta;
  bool get _salio => widget.tipo == Tipo.salio;

  /// «Cobrar», desde «Atender».
  bool get _enCobro => widget.cobro != null;

  /// En «Cobrar»: boleta, factura o, hasta S/ 5, sin comprobante.
  ComprobanteCobro _comprobanteCobro = ComprobanteCobro.boleta;

  /// Las líneas de lo que lleva el cliente, sin IGV: se arman una vez.
  List<LineaNueva>? _lineasCobro;

  /// Los servicios de lo que lleva el cliente, sin IGV: se reparten junto
  /// con las líneas.
  List<ServicioVendido> _serviciosCobro = const [];

  int get _sumaServicios => ServicioVendido.total(_serviciosCobro);

  /// El cliente se lo lleva y lo paga después: no entra plata.
  bool get _fiado => _medio == MedioPago.fiado;

  /// «Cobros de fiado»: un pago a cuenta de lo que alguien debe.
  bool get _cobroDeFiado => _categoriaId == Categoria.cobrosFiado.id;

  /// En un cobro de fiado, de qué cuenta se descuenta. Null es una deuda de
  /// antes de la app, que no tiene cuenta aquí.
  String? _clienteFiado;

  /// El monto que se propuso al elegir quién paga: si nadie lo cambió, al
  /// elegir a otro se propone el suyo.
  int? _montoSugerido;

  /// A quién se le anota: el cliente en una venta fiada, la cuenta elegida
  /// en un cobro de fiado.
  String? get _clienteFiadoFinal => _fiado
      ? _limpio(_contraparte)
      : _cobroDeFiado
      ? _clienteFiado
      : null;

  bool get _sinComprobante =>
      _enCobro &&
      _comprobanteCobro == ComprobanteCobro.ninguno &&
      !_ventaExportacion &&
      (_centavos ?? 0) <= Boleta.topeSinComprobanteCentavos;

  /// En «Cobrar» con factura: se piden la razón social y el RUC.
  bool get _pideFactura =>
      _enCobro &&
      !_ventaExportacion &&
      _comprobanteCobro == ComprobanteCobro.factura;

  /// Lo que sale va sin IGV hasta que se diga que la factura lo trae:
  /// muchas compras chicas vienen con boleta o recibo. Sólo una categoría
  /// propia creada con «El monto trae IGV» lo trae de entrada, porque así
  /// lo pidió quien la creó.
  bool get _traeIgvPorDefecto => _categoria?.propia ?? false;

  bool get _traeIgv => _traeIgvElegido ?? _traeIgvPorDefecto;

  bool get _conIgv =>
      _afectoIgv && !(_salio && !_traeIgv) && !(_venta && _ventaExportacion);

  int get _baseParaLineas {
    final monto = _centavos ?? 0;
    return _conIgv ? Igv.desagregar(monto).base : monto;
  }

  List<LineaNueva> get _lineasNuevas {
    final delCobro = _lineasCobro;
    if (delCobro != null) return delCobro;
    final resultado = <LineaNueva>[];
    for (final borrador in _lineas) {
      final linea = borrador.aLinea(compra: _compraMercaderia);
      if (linea != null) resultado.add(linea);
    }
    return resultado;
  }

  int get _sumaLineas => _lineasNuevas.fold(0, (s, l) => s + l.importe);

  int get _montoCalculadoLineas => ReglasMercaderia.montoParaLineas(
    _sumaLineas + _sumaServicios,
    conIgv: _conIgv,
  );

  /// El kardex sin la operación que se corrige. Al registrar algo nuevo es el
  /// del almacén, que ya está armado; al corregir se arma una vez y se
  /// guarda hasta que cambien las líneas. Lo pide cada línea en cada tecla.
  Kardex get _kardexFormulario {
    final estado = context.read<EstadoCaja>();
    final original = widget.original;
    if (original == null) return estado.kardexDelAlmacen;
    final lineas = estado.lineasAlmacen;
    final guardado = _kardexSinOriginal;
    if (guardado != null && identical(guardado.$1, lineas)) return guardado.$2;
    final kardex = Kardex.de(
      lineas.where((l) => l.movimientoId != original.id).toList(),
    );
    _kardexSinOriginal = (lineas, kardex);
    return kardex;
  }

  (List<LineaAlmacen>, Kardex)? _kardexSinOriginal;

  final _contraparte = TextEditingController();
  final _documento = TextEditingController();
  final _transaccion = TextEditingController();
  late final TextEditingController _tesorero;

  late DateTime _fecha;
  late MedioPago _medio;
  String? _categoriaId;

  /// La cuenta del plan contable elegida en "¿En qué exactamente?". Sólo la
  /// piden las categorías "Otros": las demás ya saben su cuenta.
  String? _cuentaElegida;

  /// Lo que salió mal al guardar. Va dentro de la ventana: un aviso abajo en
  /// la app quedaría tapado por ella.
  String? _errorGuardar;

  /// Los errores aparecen recién cuando el usuario ya intentó guardar. Validar
  /// en vivo no es gritarle apenas abre la pantalla.
  bool _intentoGuardar = false;

  /// El paso Productos valida por su cuenta: llegar a él no es haberlo
  /// intentado completar.
  bool _guardando = false;

  // --- Los pasos ---
  int _indicePaso = 0;

  /// Recibo interno para imprimir y firmar. Sirve también en una venta.
  late bool _conRecibo;

  /// Con qué billetes se pagó (en efectivo es un paso fijo).
  Conteo _entregado = Conteo.vacio;

  /// El vuelto que registró manualmente quien atiende. Null = aún no anotado.
  Conteo? _vueltoManual;
  bool _intentoPago = false;

  bool _tesoreroFijo = false;

  // --- El voucher (sólo por banco) ---
  ArchivoVoucher? _voucher;
  bool _leyendo = false;
  LecturaVoucher? _lectura;
  String? _errorLectura;
  String? _bancoTercero;
  Vinculo _vinculo = Vinculo.tercero;
  DocumentoPago _documentoPago = DocumentoPago.factura;
  Situacion _situacion = Situacion.cartera;
  bool _intentoVoucher = false;

  Categoria? get _categoria =>
      _categoriaId == null ? null : Categoria.porId(_categoriaId!);

  /// El IGV se determina automáticamente por la categoría.
  bool get _afectoIgv => _categoria?.afectoIgv ?? false;

  bool get _emiteBoleta =>
      _categoria != null && Boleta.corresponde(_categoria!) && !_sinComprobante;

  /// Desde S/ 700, la boleta lleva nombre y documento del cliente.
  bool get _exigeCliente => _emiteBoleta && Boleta.exigeCliente(_centavos ?? 0);

  bool get _enEfectivo => _medio == MedioPago.efectivo;
  bool get _enBanco => _medio.cuenta == Cuenta.banco;

  List<_Paso> get _pasos => [
    _Paso.datos,
    if (_pideProductos && !_enCobro) _Paso.productos,
    if (_enBanco) _Paso.voucher,
    if (_enEfectivo) _Paso.pago,
    if (_conRecibo) _Paso.comprobante,
  ];

  _Paso get _paso => _pasos[_indicePaso.clamp(0, _pasos.length - 1)];
  bool get _ultimoPaso => _indicePaso >= _pasos.length - 1;

  int get _vueltoEsperado => _entregado.total - (_centavos ?? 0);

  Conteo get _vuelto => _vueltoManual ?? Conteo.vacio;

  @override
  void initState() {
    super.initState();
    final estado = context.read<EstadoCaja>();
    final original = widget.original;
    _fecha = original?.fecha ?? DateTime.now();
    _medio = original?.medio ?? estado.ultimoMedio;
    // El cajero paga los gastos sólo en efectivo.
    if (!estado.permisos.usaMedio(widget.tipo, _medio)) {
      _medio = MedioPago.efectivo;
    }
    final recordadaAntes = widget.tipo == Tipo.entro
        ? estado.ultimaCategoriaIngreso
        : estado.ultimaCategoriaEgreso;
    // Una categoría que este usuario no usa no se propone sola.
    final recordada =
        recordadaAntes != null &&
            estado.permisos.usaCategoria(Categoria.porId(recordadaAntes))
        ? recordadaAntes
        : null;
    _categoriaId = widget.cobro != null
        ? Categoria.ventas.id
        : original?.categoriaId ??
              widget.categoriaInicialId ??
              // Una categoría que ya no se ofrece (las ventas van por
              // «Atender») no se propone sola.
              (recordada != null && !Categoria.porId(recordada).oculta
                  ? recordada
                  : null);
    _monto.text = original == null ? '' : _dinero(original.centavos);
    _concepto.text = original?.concepto ?? '';
    _contraparte.text = original?.contraparte ?? original?.clienteFiado ?? '';
    _documento.text = original?.documentoContraparte ?? '';
    if (original != null && original.categoriaId == Categoria.cobrosFiado.id) {
      _clienteFiado = original.clienteFiado;
    }
    _transaccion.text = original?.numeroTransaccion ?? '';
    _conRecibo = original == null
        ? estado.reciboPorDefecto
        : original.numeroRecibo != null;
    _traeIgvElegido = original?.tieneIgv;
    _ventaExportacion = original?.exportacion ?? false;
    _ventaEsServicio =
        original != null &&
        original.tipo == Tipo.entro &&
        original.mercaderiaId == null &&
        original.costoCentavos == 0;
    _tipoComprobanteProveedor =
        original?.comprobante?.tipo ?? TablasSunat.factura;
    _serieComprobanteProveedor.text = original?.comprobante?.serie ?? '';
    _numeroComprobanteProveedor.text = original?.comprobante?.numero ?? '';
    _rutaVoucherOriginal = original?.rutaFoto;
    _cuentaElegida = original?.cuentaAsociada;
    _vinculo = original?.vinculo ?? Vinculo.tercero;
    _documentoPago = original?.documentoPago ?? DocumentoPago.factura;
    _situacion = original?.situacion ?? Situacion.cartera;
    _bancoTercero = original?.bancoTercero;
    if (original?.detalleEfectivo != null) {
      _entregado = original!.detalleEfectivo!.entregado;
      _vueltoManual = original.detalleEfectivo!.vuelto;
    }
    _tesorero = TextEditingController(
      text: original?.tesorero ?? estado.negocio.tesorero,
    )..addListener(() => setState(() {}));

    final cobro = widget.cobro;
    if (cobro != null) {
      _monto.text = _dinero(cobro.total);
      _ventaEsServicio = cobro.esServicio;
      final sinIgv = cobro.sinIgv;
      _lineasCobro = sinIgv.lineas;
      _serviciosCobro = sinIgv.servicios;
      if (cobro.esServicio && _concepto.text.trim().isEmpty) {
        _concepto.text = ReglasMercaderia.descripcionDe([
          for (final s in cobro.servicios) s.descripcion.trim(),
        ], conServicios: true);
      }
      // Al corregir una venta, el comprobante y la exportación siguen como
      // estaban: el total vuelve a quedar sin IGV si era al exterior.
      if (original != null) {
        _comprobanteCobro = original.sinComprobante
            ? ComprobanteCobro.ninguno
            : original.comprobante?.tipo == TablasSunat.factura
            ? ComprobanteCobro.factura
            : ComprobanteCobro.boleta;
        if (_ventaExportacion && !cobro.esServicio) {
          _monto.text = _dinero(Igv.desagregar(cobro.total).base);
        }
      }
    }

    final deudor = widget.clienteFiadoInicial;
    if (deudor != null && original == null) {
      _elegirDeudor(estado.cuentaFiadoDe(deudor) ?? deudor);
    }

    for (final linea in widget.lineasOriginales) {
      final producto = estado.producto(linea.mercaderiaId);
      _lineas.add(_borradorDesdeLinea(linea, producto));
    }
    if (widget.original == null && widget.lineasIniciales.isNotEmpty) {
      for (final linea in widget.lineasIniciales) {
        final producto = estado.producto(linea.mercaderiaId);
        final cantidad = linea.cantidad;
        final descuento = _compraMercaderia ? 0 : linea.descuento;
        final importe = linea.importe;
        final valor = _compraMercaderia
            ? _dinero(importe)
            : cantidad <= 0
            ? ''
            : _dinero(
                (((BigInt.from(importe + descuento) *
                                BigInt.from(Cantidad.escala)) +
                            BigInt.from(cantidad ~/ 2)) ~/
                        BigInt.from(cantidad))
                    .toInt(),
              );
        _lineas.add(
          LineaProductoBorrador(
            mercaderiaId: linea.mercaderiaId,
            cantidad: Cantidad.texto(cantidad),
            valor: valor,
            descuento: _dinero(descuento),
            precioVenta: _precioDe(producto),
            enUnidadDeCompra:
                linea.enUnidadDeCompra && producto?.tieneUnidadDeCompra == true,
            importeOriginal: _compraMercaderia ? null : importe,
            conservarImporte: !_compraMercaderia,
          ),
        );
      }
    }
    // Los movimientos de la v7/v8 no guardaban cantidades. Se recupera el
    // producto y el importe, dejando la cantidad pendiente para que se complete.
    if (original != null &&
        widget.lineasOriginales.isEmpty &&
        original.mercaderiaId != null) {
      _lineas.add(
        LineaProductoBorrador(
          mercaderiaId: original.mercaderiaId,
          cantidad: '',
          valor: original.tipo == Tipo.salio
              ? _dinero(original.baseCentavos)
              : '',
        ),
      );
    }
    // En una compra con una sola línea, el importe de esa línea parte del
    // monto del formulario. También aplica a pedidos precargados y a una
    // corrección que recupera una única línea del movimiento original.
    if (_compraMercaderia && _lineas.length == 1) {
      _lineas.single.autoImporte = true;
      if (_centavos != null) {
        _lineas.single.valor.text = _dinero(_baseParaLineas);
      }
    }
  }

  String _dinero(int centavos) =>
      '${centavos ~/ 100}.${(centavos % 100).toString().padLeft(2, '0')}';

  /// Elige de quién es un cobro de fiado: una cuenta, un nombre suelto o
  /// null (una deuda de antes). Con una cuenta propone su nombre y lo que
  /// debe, si nadie escribió otro monto.
  void _elegirDeudor(Object? deudor) {
    final cuenta = deudor is CuentaFiado ? deudor : null;
    final nombre = cuenta?.nombre ?? (deudor is String ? deudor : null);
    _clienteFiado = nombre;
    if (nombre == null) return;
    _contraparte.text = nombre;
    if (_documento.text.trim().isEmpty && cuenta?.documento != null) {
      _documento.text = cuenta!.documento!;
    }
    final debe = cuenta == null ? null : _topeCobroDe(cuenta);
    final libre =
        _monto.text.trim().isEmpty ||
        (_montoSugerido != null && _centavos == _montoSugerido);
    if (debe != null && debe > 0 && libre) {
      _monto.text = _dinero(debe);
      _montoSugerido = debe;
    }
  }

  /// Cuánto se le puede cobrar a una cuenta. Al corregir un pago suyo, lo
  /// que ese pago cubría vuelve a deberse.
  int _topeCobroDe(CuentaFiado cuenta) {
    final original = widget.original;
    final suyo =
        original != null &&
        CuentasFiado.esPagoDeFiado(original) &&
        CuentaFiado.claveDe(original.clienteFiado!) == cuenta.clave;
    if (!suyo) return cuenta.debe;
    final resto = cuenta.fiado - (cuenta.pagado - original.centavos);
    return resto < 0 ? 0 : resto;
  }

  /// Lo que no deja seguir en un cobro de fiado: cobrar más de lo que debe.
  String? get _errorCobroFiado {
    final nombre = _clienteFiado;
    final centavos = _centavos;
    if (!_cobroDeFiado || nombre == null || centavos == null) return null;
    final cuenta = context.read<EstadoCaja>().cuentaFiadoDe(nombre);
    final tope = cuenta == null ? 0 : _topeCobroDe(cuenta);
    if (centavos <= tope) return null;
    if (cuenta == null) return 'No hay nada fiado a nombre de $nombre';
    return tope == 0
        ? '${cuenta.nombre} ya está al día: no te debe nada'
        : '${cuenta.nombre} te debe ${Formato.soles(tope / 100)}: no se '
              'cobra más que eso';
  }

  /// El precio de venta con que arranca la línea de una compra: el que ya
  /// tiene el producto.
  String _precioDe(Mercaderia? producto) =>
      _compraMercaderia && producto?.precioVenta != null
      ? _dinero(producto!.precioVenta!)
      : '';

  LineaProductoBorrador _borradorDesdeLinea(
    LineaAlmacen linea,
    Mercaderia? producto,
  ) {
    var cantidad = linea.cantidad;
    var enUnidadDeCompra = false;
    if (_compraMercaderia && producto?.tieneUnidadDeCompra == true) {
      final factor = producto!.factorCompra!;
      final dividendo =
          BigInt.from(linea.cantidad) * BigInt.from(Cantidad.escala);
      final divisor = BigInt.from(factor);
      if (dividendo % divisor == BigInt.zero) {
        cantidad = (dividendo ~/ divisor).toInt();
        enUnidadDeCompra = true;
      }
    }
    final importe = linea.importe ?? 0;
    // Una compra ya no lleva descuento: su línea es lo que se pagó.
    final descuento = _compraMercaderia ? 0 : linea.descuento;
    final valor = _compraMercaderia
        ? _dinero(importe)
        : cantidad <= 0
        ? ''
        : _dinero(
            (((BigInt.from(importe + descuento) *
                            BigInt.from(Cantidad.escala)) +
                        BigInt.from(cantidad ~/ 2)) ~/
                    BigInt.from(cantidad))
                .toInt(),
          );
    return LineaProductoBorrador(
      mercaderiaId: linea.mercaderiaId,
      cantidad: Cantidad.texto(cantidad),
      valor: valor,
      descuento: _dinero(descuento),
      precioVenta: _precioDe(producto),
      enUnidadDeCompra: enUnidadDeCompra,
      importeOriginal: _compraMercaderia ? null : importe,
      conservarImporte: !_compraMercaderia,
    );
  }

  @override
  void dispose() {
    for (final linea in _lineas) {
      linea.dispose();
    }
    _monto.dispose();
    _concepto.dispose();
    _serieComprobanteProveedor.dispose();
    _numeroComprobanteProveedor.dispose();
    _contraparte.dispose();
    _documento.dispose();
    _transaccion.dispose();
    _tesorero.dispose();
    super.dispose();
  }

  /// Convierte lo escrito a centavos enteros. Acepta coma o punto porque en
  /// Perú se escriben las dos. Devuelve null si no es un monto válido.
  int? get _centavos {
    final valor = Importe.leer(_monto.text);
    return valor != null && valor > 0 ? valor : null;
  }

  String? get _errorMonto {
    if (!_intentoGuardar) return null;
    if (_monto.text.trim().isEmpty) return 'Escribe cuánto fue';
    if (_centavos == null) return 'Ese monto no se entiende. Ejemplo: 25.50';
    return null;
  }

  String? get _errorCategoria {
    if (!_intentoGuardar) return null;
    if (_categoriaId == null) return 'Elige en qué va';
    return null;
  }

  String? get _errorCuenta {
    if (!_intentoGuardar) return null;
    if ((_categoria?.pideCuenta ?? false) && _cuentaElegida == null) {
      return 'Elige la cuenta de la lista: es la que va al formato';
    }
    return null;
  }

  /// El cliente se pide donde está su campo: en efectivo en los datos, por
  /// banco en el voucher.
  bool get _intentoCliente => _enBanco ? _intentoVoucher : _intentoGuardar;

  String? get _errorNombre {
    if (!_intentoCliente) return null;
    if (_fiado && _enCobro && _contraparte.text.trim().isEmpty) {
      return 'Para fiar escribe a quién: es la cuenta de lo que te debe';
    }
    if (_pideFactura && _contraparte.text.trim().isEmpty) {
      return 'Para la nota con RUC escribe la razón social del cliente';
    }
    if (!_exigeCliente) return null;
    if (_contraparte.text.trim().isEmpty) {
      return 'Desde S/ 700 el comprobante lleva el nombre del cliente';
    }
    return null;
  }

  String? get _errorDocumento {
    if (!_intentoCliente) return null;
    final doc = _documento.text.trim();
    if (_pideFactura && !RegExp(r'^\d{11}$').hasMatch(doc)) {
      return 'Para la nota con RUC escribe el RUC del cliente: 11 dígitos';
    }
    if (doc.isEmpty) {
      return _exigeCliente
          ? 'Desde S/ 700 el comprobante lleva el DNI o RUC del cliente'
          : null;
    }
    // Una exportación puede identificar al comprador con un documento
    // extranjero. En ventas nacionales, DNI y RUC determinan el comprobante.
    if (!_ventaExportacion &&
        !RegExp(r'^\d{8}$').hasMatch(doc) &&
        !RegExp(r'^\d{11}$').hasMatch(doc)) {
      return 'El DNI tiene 8 dígitos y el RUC 11';
    }
    if (_enCobro &&
        !_ventaExportacion &&
        _comprobanteCobro == ComprobanteCobro.boleta &&
        RegExp(r'^\d{11}$').hasMatch(doc)) {
      return 'Es un RUC: elige «Nota con RUC» arriba';
    }
    return null;
  }

  String? get _errorPago {
    if (!_intentoPago || _paso != _Paso.pago) return null;
    final monto = _centavos ?? 0;
    if (_entregado.estaVacio) {
      return 'Registra los billetes y monedas entregados.';
    }
    if (_entregado.total < monto) {
      return 'Lo entregado (${Formato.soles(_entregado.total / 100)}) no '
          'alcanza para ${Formato.soles(monto / 100)}.';
    }
    if (_vuelto.total != _vueltoEsperado) {
      return 'El vuelto suma ${Formato.soles(_vuelto.total / 100)} y '
          'debería ser ${Formato.soles(_vueltoEsperado / 100)}.';
    }
    return null;
  }

  /// El Formato 1.2 tiene una columna para el N° de la transacción bancaria:
  /// sin él, la operación no se puede ubicar en el estado de cuenta.
  String? get _errorTransaccion {
    if (!_intentoVoucher || !_enBanco) return null;
    return _transaccion.text.trim().isEmpty
        ? 'Escribe el N° de operación que trae el voucher'
        : null;
  }

  /// Hasta S/ 700 el voucher es opcional; desde ahí, obligatorio. Es el mismo
  /// tope desde el que la boleta pide el DNI.
  String? get _errorVoucher {
    if (!_intentoVoucher ||
        !_enBanco ||
        _voucher != null ||
        _rutaVoucherOriginal != null) {
      return null;
    }
    return (_centavos ?? 0) >= Movimiento.umbralVoucherCentavos
        ? 'Desde S/ 700 adjunta el voucher: es la prueba de la operación.'
        : null;
  }

  /// El documento y la situación sólo cuentan donde se preguntan.
  DocumentoPago get _documentoFinal => (_categoria?.cancelaDocumento ?? false)
      ? _documentoPago
      : DocumentoPago.factura;

  Situacion get _situacionFinal =>
      (_categoria?.cancelaDocumento ?? false) && widget.tipo == Tipo.entro
      ? _situacion
      : Situacion.cartera;

  /// El vínculo se elige en el paso del voucher: en efectivo no se ve, así
  /// que no se aplica.
  Vinculo get _vinculoFinal => _enBanco ? _vinculo : Vinculo.tercero;

  /// La cuenta que irá al formato, para mostrarla mientras se elige.
  String get _cuentaDelFormato {
    final c = _categoria;
    if (c == null) return '';
    if (c.pideCuenta) return _cuentaElegida ?? c.cuentaAsociada;
    return ReglasCuenta.para(
      c,
      vinculo: _vinculoFinal,
      documento: _documentoFinal,
      situacion: _situacionFinal,
    );
  }

  /// Ley de Bancarización: desde S/ 2,000 no se registra en efectivo. Antes
  /// era sólo un aviso; ahora no deja guardar hasta cambiar el medio.
  bool get _bloqueaBancarizacion {
    final c = _centavos;
    return c != null &&
        c >= Movimiento.umbralBancarizacionCentavos &&
        _medio == MedioPago.efectivo;
  }

  /// El efectivo entra y sale de la caja del día: con la caja cerrada no
  /// hay dónde ponerlo, y no deja seguir hasta abrirla o cambiar el medio.
  bool get _bloqueaCajaCerrada =>
      _enEfectivo && context.read<EstadoCaja>().cajaAbierta == null;

  void _irAAbrirCaja() {
    Navigator.of(context).pop();
    widget.onAbrirCaja?.call();
  }

  Future<void> _elegirFecha() async {
    final elegida = await showDatePicker(
      context: context,
      initialDate: _fecha,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );
    if (mounted && elegida != null) setState(() => _fecha = elegida);
  }

  void _cambiarTraeIgv(bool valor) => setState(() {
    _traeIgvElegido = valor;
    _seguirMonto();
    _errorProductos = null;
  });

  /// Una compra de una sola línea que nadie tocó a mano sigue al monto:
  /// su importe es el monto sin el IGV, si la factura lo trae.
  void _seguirMonto() {
    if (_compraMercaderia && _lineas.length == 1 && _centavos != null) {
      if (_lineas.single.autoImporte) {
        _lineas.single.valor.text = _dinero(_baseParaLineas);
      }
    }
  }

  void _elegirCategoria(Categoria c) {
    setState(() {
      _categoriaId = c.id;
      for (final linea in _lineas) {
        linea.dispose();
      }
      _lineas.clear();
      _ventaEsServicio = false;
      _ventaExportacion = false;
      _errorProductos = null;
      _errorComprobanteProveedor = null;
      _intentoProductos = false;
      _serieComprobanteProveedor.clear();
      _numeroComprobanteProveedor.clear();
      _tipoComprobanteProveedor = TablasSunat.factura;
      // La cuenta elegida es de "Otros": con otra categoría ya no aplica.
      if (!c.pideCuenta) _cuentaElegida = null;
      if (c.id != Categoria.cobrosFiado.id) {
        _clienteFiado = null;
        _montoSugerido = null;
      }
    });
  }

  Future<void> _agregarCategoria() async {
    final nueva = await NuevaCategoriaDialogo.abrir(context, widget.tipo);
    if (nueva != null && mounted) _elegirCategoria(nueva);
  }

  /// Lo del primer paso está completo y se puede seguir.
  bool _datosValidos() {
    setState(() {
      _intentoGuardar = true;
      _errorGuardar = null;
    });
    return _centavos != null &&
        _categoriaId != null &&
        _errorCuenta == null &&
        _errorNombre == null &&
        _errorDocumento == null &&
        _errorCobroFiado == null &&
        !_bloqueaBancarizacion &&
        !_bloqueaCajaCerrada;
  }

  String? _validarComprobanteProveedor() {
    if (!_compraMercaderia) return null;
    final serie = _serieComprobanteProveedor.text.trim();
    final numero = _numeroComprobanteProveedor.text.trim();
    if (serie.isEmpty && numero.isEmpty) return null;
    return Comprobante(
      tipo: _tipoComprobanteProveedor,
      serie: serie,
      numero: numero,
    ).limpio.problema;
  }

  Comprobante? get _comprobanteProveedor {
    if (!_compraMercaderia) return null;
    final serie = _serieComprobanteProveedor.text.trim();
    final numero = _numeroComprobanteProveedor.text.trim();
    if (serie.isEmpty && numero.isEmpty) return null;
    return Comprobante(
      tipo: _tipoComprobanteProveedor,
      serie: serie,
      numero: numero,
    ).limpio;
  }

  bool _productosValidos() {
    setState(() {
      _intentoProductos = true;
      _errorGuardar = null;
      _errorProductos = null;
      _errorComprobanteProveedor = _validarComprobanteProveedor();
    });
    if (!_pideProductos) return true;
    if (_errorComprobanteProveedor != null) {
      _errorProductos = _errorComprobanteProveedor;
      return false;
    }
    if (_venta && _ventaEsServicio) {
      return true;
    }
    // En «Cobrar» las líneas vienen armadas de «Atender»: no hay borradores.
    if (_lineas.isEmpty && !_enCobro) {
      _errorProductos = 'Agrega al menos un producto para continuar.';
      return false;
    }
    if (_compraMercaderia) {
      for (final borrador in _lineas) {
        if (!borrador.precioVentaInvalido) continue;
        final nombre =
            context
                .read<EstadoCaja>()
                .producto(borrador.mercaderiaId ?? '')
                ?.nombre ??
            'un producto';
        _errorProductos =
            'Revisa el precio de venta de $nombre: escribe un precio mayor '
            'que cero, o déjalo vacío.';
        return false;
      }
    }
    final nuevas = _lineasNuevas;
    if (!_enCobro && nuevas.length != _lineas.length) {
      _errorProductos = 'Completa el producto, la cantidad, el importe o el precio de cada línea.';
      return false;
    }
    final estado = context.read<EstadoCaja>();
    try {
      final normalizadas = ReglasMercaderia.validarLineas(
        categoriaId: _categoriaId!,
        lineas: nuevas,
        baseCentavos: _sumaLineas,
        productos: {for (final p in estado.productosActivos) p.id: p},
      );
      if (_centavos == null ||
          _sumaLineas + _sumaServicios != _baseParaLineas) {
        _errorProductos =
            'Las líneas suman ${Formato.soles(_montoCalculadoLineas / 100)}. '
            'Ajusta el monto con el botón "Usar ${Formato.soles(_montoCalculadoLineas / 100)} como monto".';
        return false;
      }
      if (_venta) {
        final motor = _kardexFormulario;
        for (final linea in normalizadas) {
          final producto = estado.producto(linea.mercaderiaId);
          if (producto == null) {
            _errorProductos = 'Uno de los productos ya no está disponible.';
            return false;
          }
          // Sin precio no se vende, por ningún camino.
          if (!producto.tienePrecio) {
            _errorProductos =
                '${producto.nombre} no tiene precio de venta: ponle uno en '
                'Inventario para poder venderlo.';
            return false;
          }
          final disponible = estado.stockDisponible(
            linea.mercaderiaId,
            fecha: _fecha,
            excluirId: widget.original?.id,
          );
          if (linea.cantidad > disponible) {
            _errorProductos =
                'No hay suficiente ${producto.nombre}: hay '
                '${Cantidad.texto(disponible)} ${producto.abreviaturaUnidad}.';
            return false;
          }
          motor.costoDeSalida(linea.mercaderiaId, linea.cantidad, _fecha);
        }
      }
      return true;
    } on ArgumentError catch (e) {
      _errorProductos = '${e.message}';
      return false;
    } on StateError catch (e) {
      _errorProductos = e.message;
      return false;
    }
  }

  void _agregarLinea() {
    setState(() {
      final borrador = LineaProductoBorrador();
      if (_compraMercaderia && _lineas.isEmpty) {
        borrador.autoImporte = true;
        if (_centavos != null) {
          borrador.valor.text = _dinero(_baseParaLineas);
        }
      }
      _lineas.add(borrador);
      _errorProductos = null;
    });
  }

  void _quitarLinea(int indice) {
    setState(() {
      _lineas.removeAt(indice).dispose();
      if (_compraMercaderia && _lineas.length == 1) {
        final unica = _lineas.single;
        unica.autoImporte = true;
        if (_centavos != null) {
          unica.valor.text = _dinero(_baseParaLineas);
        }
      }
      _errorProductos = null;
    });
  }

  void _cambioLinea(int indice) {
    setState(() => _errorProductos = null);
  }

  void _seleccionarProducto(int indice, String? id) {
    final linea = _lineas[indice];
    final producto = id == null
        ? null
        : context.read<EstadoCaja>().producto(id);
    setState(() {
      linea.mercaderiaId = id;
      linea.enUnidadDeCompra =
          _compraMercaderia && (producto?.tieneUnidadDeCompra ?? false);
      linea.conservarImporte = false;
      // La línea de una venta va sin IGV; el precio del producto lo trae.
      if (_venta && producto?.precioVenta != null) {
        linea.valor.text = _dinero(Igv.desagregar(producto!.precioVenta!).base);
      } else if (_compraMercaderia && _lineas.length == 1) {
        linea.autoImporte = true;
        if (_centavos != null) {
          linea.valor.text = _dinero(_baseParaLineas);
        }
      }
      if (_compraMercaderia) linea.precioVenta.text = _precioDe(producto);
      _errorProductos = null;
    });
  }

  /// Después de guardar una compra, el precio de venta que se cambió en una
  /// línea queda como el nuevo precio del producto. Devuelve un aviso si
  /// alguno no se pudo guardar: la compra ya quedó.
  Future<String?> _guardarPrecios(EstadoCaja estado) async {
    if (!_compraMercaderia) return null;
    final fallidos = <String>[];
    for (final borrador in _lineas) {
      final id = borrador.mercaderiaId;
      if (id == null || borrador.precioVentaInvalido) continue;
      final producto = estado.producto(id);
      final precio = borrador.precioVentaCentavos;
      if (producto == null || producto.precioVenta == precio) continue;
      try {
        await estado.cambiarPrecio(id, precio);
      } catch (_) {
        fallidos.add(producto.nombre);
      }
    }
    return fallidos.isEmpty
        ? null
        : 'La compra quedó guardada, pero no el precio de '
              '${fallidos.join(', ')}.';
  }

  /// En «Cobrar», la exportación no lleva IGV: el total baja a lo que
  /// suman las líneas sin él.
  void _cambiarExportacion(bool valor) => setState(() {
    _ventaExportacion = valor;
    final cobro = widget.cobro;
    if (cobro != null && !cobro.esServicio) {
      _monto.text = _dinero(
        valor ? Igv.desagregar(cobro.total).base : cobro.total,
      );
    }
    _errorProductos = null;
  });

  void _usarMontoCalculado() {
    if (_montoCalculadoLineas <= 0) return;
    setState(() {
      _monto.text = _dinero(_montoCalculadoLineas);
      _errorProductos = null;
    });
  }

  bool _voucherValido() {
    setState(() {
      _intentoVoucher = true;
      _errorGuardar = null;
    });
    return _errorTransaccion == null &&
        _errorVoucher == null &&
        _errorNombre == null &&
        _errorDocumento == null;
  }

  /// Toma la foto o elige el archivo, lo adjunta y, si el equipo puede, lo
  /// lee para llenar lo que falte.
  Future<void> _adjuntar({required bool camara}) async {
    final selector = SelectorVoucher.instancia;
    ArchivoVoucher? archivo;
    try {
      archivo = camara
          ? await selector.tomarFoto()
          : await selector.elegirArchivo();
    } on FormatException catch (e) {
      if (mounted) setState(() => _errorLectura = e.message);
      return;
    } catch (e) {
      if (mounted) {
        setState(() => _errorLectura = 'No se pudo abrir el voucher: $e');
      }
      return;
    }
    if (archivo == null || !mounted) return;

    final puedeLeer = LectorVoucher.disponible;
    setState(() {
      _voucher = archivo;
      _lectura = null;
      _errorLectura = null;
      _leyendo = puedeLeer;
    });
    if (!puedeLeer) return;

    try {
      final lectura = await LectorVoucher.leer(archivo);
      if (!mounted) return;
      setState(() {
        _lectura = lectura;
        _aplicarLectura(lectura);
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _errorLectura =
              'El voucher quedó adjunto, pero no se pudo leer. Escribe los '
              'datos a mano.',
        );
      }
    } finally {
      if (mounted) setState(() => _leyendo = false);
    }
  }

  /// Llena sólo lo que está vacío: lo que el usuario ya escribió manda.
  void _aplicarLectura(LecturaVoucher? lectura) {
    if (lectura == null) return;
    if (_transaccion.text.trim().isEmpty && lectura.numeroOperacion != null) {
      _transaccion.text = lectura.numeroOperacion!;
    }
    if (_contraparte.text.trim().isEmpty && lectura.nombre != null) {
      _contraparte.text = lectura.nombre!;
    }
    // En un pago por transferencia el voucher es del banco del negocio, no
    // del otro: ahí el banco leído no dice nada del tercero.
    final banco = lectura.banco;
    if (_bancoTercero == null &&
        banco != null &&
        EntidadesBancarias.para(_medio).contains(banco) &&
        (_medio == MedioPago.yape || widget.tipo == Tipo.entro)) {
      _bancoTercero = banco;
    }
  }

  void _usarMontoLeido() {
    final centavos = _lectura?.centavos;
    if (centavos == null) return;
    setState(() => _monto.text = (centavos / 100).toStringAsFixed(2));
  }

  void _usarFechaLeida() {
    final fecha = _lectura?.fecha;
    if (fecha == null || fecha.isAfter(DateTime.now())) return;
    setState(() => _fecha = fecha);
  }

  void _continuar() {
    if (_paso == _Paso.datos && !_datosValidos()) return;
    if (_paso == _Paso.productos && !_productosValidos()) return;
    if (_paso == _Paso.voucher && !_voucherValido()) return;
    if (_paso == _Paso.pago) {
      setState(() => _intentoPago = true);
      if (_errorPago != null) return;
    }
    setState(() => _indicePaso++);
  }

  void _atras() => setState(() => _indicePaso--);

  /// El movimiento tal como quedaría, sin números todavía. Es lo que muestra
  /// la vista previa del recibo.
  int? _costoTotalVenta() {
    if (!_venta) return null;
    if (_ventaEsServicio) return 0;
    if (_lineasNuevas.isEmpty) return null;
    try {
      return _lineasNuevas.fold<int>(
        0,
        (s, linea) =>
            s +
            _kardexFormulario.costoDeSalida(
              linea.mercaderiaId,
              linea.cantidad,
              _fecha,
            ),
      );
    } on StateError {
      // El paso Productos mostrará el stock insuficiente; la vista previa no
      // debe impedir que el usuario vea y corrija ese error.
      return null;
    }
  }

  Movimiento _provisional() {
    final centavos = _centavos ?? 0;
    final categoria = _categoria ?? Categoria.otrosEgresos;
    final cuenta = categoria.pideCuenta ? _cuentaElegida : null;
    final ahora = DateTime.now();
    final estado = context.read<EstadoCaja>();
    final nombres = [
      for (final linea in _lineasNuevas)
        estado.producto(linea.mercaderiaId)?.nombre ?? linea.mercaderiaId,
    ];
    final costoVenta = _costoTotalVenta();
    final doc = _comprobanteProveedor;
    return Movimiento(
      id: '',
      numero: 0,
      tipo: widget.tipo,
      centavos: centavos,
      categoriaId: categoria.id,
      concepto: _conceptoFinal(cuenta),
      medio: _medio,
      fecha: _fecha,
      creadoEn: ahora,
      actualizadoEn: ahora,
      cuentaAsociada: cuenta,
      igvCentavos: _conIgv ? Igv.desagregar(centavos).igv : 0,
      contraparte: _limpio(_contraparte),
      documentoContraparte: _limpio(_documento),
      tesorero: _tesorero.text.trim(),
      detalleEfectivo: _detalleFinal(),
      mercaderiaId: _lineasNuevas.length == 1
          ? _lineasNuevas.single.mercaderiaId
          : null,
      mercaderiaNombre: nombres.isNotEmpty || _serviciosCobro.isNotEmpty
          ? ReglasMercaderia.descripcionDe([
              ...nombres,
              for (final s in _serviciosCobro) s.descripcion,
            ], conServicios: _serviciosCobro.isNotEmpty)
          : null,
      costoCentavos: costoVenta,
      docTipo: doc?.tipo,
      docSerie: doc?.serie,
      docNumero: doc?.numero,
      exportacion: _venta && _ventaExportacion,
      sinComprobante: _sinComprobante,
      servicios: _serviciosCobro,
      clienteFiado: _clienteFiadoFinal,
      sync: EstadoSync.local,
    );
  }

  static String? _limpio(TextEditingController c) {
    final t = c.text.trim();
    return t.isEmpty ? null : t;
  }

  /// En "Otros" sin detalle, el nombre de la cuenta hace de detalle: en la
  /// lista se lee "Alquileres" en vez de un "Otros" que no dice nada.
  String _conceptoFinal(String? cuenta) {
    final detalle = _concepto.text.trim();
    return detalle.isEmpty && cuenta != null
        ? Pcge.instancia.denominacion(cuenta)
        : detalle;
  }

  DetalleEfectivo? _detalleFinal() => _enEfectivo
      ? DetalleEfectivo(entregado: _entregado, vuelto: _vuelto)
      : null;

  bool get _hayComprobanteParaImprimir => _conRecibo || _emiteBoleta;

  /// `imprimir` dice qué papeles mandar a la impresora después de guardar;
  /// null es guardar sin imprimir.
  Future<void> _guardar({QueImprimir? imprimir}) async {
    if (_guardando) return;
    if (!_datosValidos()) {
      // Si falla algo del primer paso estando en otro, se vuelve a él.
      if (_indicePaso != 0) setState(() => _indicePaso = 0);
      return;
    }
    if (!_productosValidos()) {
      final paso = _pasos.indexOf(_Paso.productos);
      if (paso < 0) {
        // «Cobrar» no tiene el paso de productos: el aviso va en el pie.
        setState(() => _errorGuardar = _errorProductos);
      } else if (_indicePaso != paso) {
        setState(() => _indicePaso = paso);
      }
      return;
    }
    if (_enBanco && !_voucherValido()) {
      setState(() => _indicePaso = _pasos.indexOf(_Paso.voucher));
      return;
    }
    if (_enEfectivo) {
      setState(() => _intentoPago = true);
      final monto = _centavos!;
      if (_entregado.estaVacio ||
          _entregado.total < monto ||
          _vuelto.total != _entregado.total - monto) {
        setState(() => _indicePaso = _pasos.indexOf(_Paso.pago));
        return;
      }
    }

    setState(() => _guardando = true);

    final estado = context.read<EstadoCaja>();
    final navegador = Navigator.of(context);
    final mensajero = ScaffoldMessenger.of(context);
    final categoria = _categoria!;
    final cuenta = categoria.pideCuenta ? _cuentaElegida : null;

    try {
      // El voucher se guarda primero: el movimiento lleva su nombre.
      final voucher = _enBanco ? _voucher : null;
      final rutaVoucher = voucher == null
          ? (_enBanco ? _rutaVoucherOriginal : null)
          : await AlmacenEvidencias.instancia.guardar(voucher);
      final nuevo = widget.original == null
          ? await estado.registrar(
              tipo: widget.tipo,
              centavos: _centavos!,
              categoriaId: categoria.id,
              concepto: _conceptoFinal(cuenta),
              cuentaAsociada: cuenta,
              medio: _medio,
              fecha: _fecha,
              contraparte: _limpio(_contraparte),
              documentoContraparte: _limpio(_documento),
              numeroTransaccion: _enBanco ? _limpio(_transaccion) : null,
              bancoTercero: _enBanco ? _bancoTercero : null,
              vinculo: _vinculoFinal,
              documentoPago: _documentoFinal,
              situacion: _situacionFinal,
              rutaFoto: rutaVoucher,
              conIgv: _afectoIgv,
              conRecibo: _conRecibo && !_fiado,
              tesorero: _tesorero.text,
              detalleEfectivo: _detalleFinal(),
              mercaderiaId: null,
              costoCentavos: null,
              lineas: _lineasNuevas,
              comprobante: _comprobanteProveedor,
              exportacion: _venta && _ventaExportacion,
              sinIgv: _salio && !_traeIgv,
              sinComprobante: _sinComprobante,
              servicios: _serviciosCobro,
              clienteFiado: _clienteFiadoFinal,
            )
          : await estado.corregir(
              widget.original!,
              tipo: widget.tipo,
              centavos: _centavos!,
              categoriaId: categoria.id,
              concepto: _conceptoFinal(cuenta),
              cuentaAsociada: cuenta,
              medio: _medio,
              fecha: _fecha,
              contraparte: _limpio(_contraparte),
              documentoContraparte: _limpio(_documento),
              numeroTransaccion: _enBanco ? _limpio(_transaccion) : null,
              bancoTercero: _enBanco ? _bancoTercero : null,
              vinculo: _vinculoFinal,
              documentoPago: _documentoFinal,
              situacion: _situacionFinal,
              rutaFoto: rutaVoucher,
              conIgv: _afectoIgv,
              conRecibo: _conRecibo && !_fiado,
              tesorero: _tesorero.text,
              detalleEfectivo: _detalleFinal(),
              mercaderiaId: null,
              costoCentavos: null,
              lineas: _lineasNuevas,
              comprobante: _comprobanteProveedor,
              exportacion: _venta && _ventaExportacion,
              sinIgv: _salio && !_traeIgv,
              sinComprobante: _sinComprobante,
              servicios: _serviciosCobro,
              clienteFiado: _clienteFiadoFinal,
            );
      if (_conRecibo && _tesoreroFijo) {
        await estado.usarTesorero(_tesorero.text);
      }
      final avisoPrecios = await _guardarPrecios(estado);

      // Recién ahora, con los números asignados, se imprime si se pulsó
      // explícitamente el ícono de impresora.
      String? avisoImpresion;
      if (imprimir != null && _hayComprobanteParaImprimir) {
        final negocio = estado.negocio;
        final imprimeRecibo = imprimir != QueImprimir.boleta;
        final imprimeBoleta = imprimir != QueImprimir.recibo;
        try {
          if (_conRecibo && imprimeRecibo) {
            final recibo = Recibo(negocio: negocio, movimiento: nuevo);
            await Impresion.imprimir(
              await ExportadorPdf.recibo(recibo),
              ExportadorPdf.nombreRecibo(recibo),
            );
          }
          if (_emiteBoleta && imprimeBoleta && nuevo.numeroBoleta != null) {
            final boleta = Boleta(
              negocio: negocio,
              movimiento: nuevo,
              items: estado.itemsDeBoleta(nuevo),
            );
            await Impresion.imprimir(
              await ExportadorPdf.boleta(boleta),
              ExportadorPdf.nombreBoleta(boleta),
            );
          }
        } catch (e) {
          avisoImpresion = 'Quedó guardado, pero no se pudo imprimir: $e';
        }
      }

      if (!mounted) return;
      navegador.pop(nuevo);
      if (widget.original != null) {
        mensajero.showSnackBar(
          SnackBar(
            content: Text(
              _enCobro
                  ? 'Venta anulada y vuelta a registrar.'
                  : 'Movimiento anulado y vuelto a registrar.',
            ),
          ),
        );
      }
      if (avisoImpresion != null) {
        mensajero.showSnackBar(SnackBar(content: Text(avisoImpresion)));
      }
      if (avisoPrecios != null) {
        mensajero.showSnackBar(SnackBar(content: Text(avisoPrecios)));
      }
    } on ArgumentError catch (e) {
      if (mounted) setState(() => _errorGuardar = '${e.message}');
    } catch (e) {
      if (mounted) setState(() => _errorGuardar = 'No se pudo guardar. $e');
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final entro = widget.tipo == Tipo.entro;
    final color = entro ? Tokens.entro : Tokens.salio;
    final centavos = _centavos;
    final estado = context.watch<EstadoCaja>();

    final pasoDatos = PasoDatos(
      tipo: widget.tipo,
      enDialogo: widget.enDialogo,
      monto: _monto,
      centavos: centavos,
      mostrarIgv: _conIgv,
      traeIgv: _salio && _afectoIgv ? _traeIgv : null,
      onTraeIgv: _cambiarTraeIgv,
      errorMonto: _errorMonto,
      categoria: _categoria,
      categoriaId: _categoriaId,
      errorCategoria: _errorCategoria,
      cuentaElegida: _cuentaElegida,
      errorCuenta: _errorCuenta,
      medio: _medio,
      fecha: _fecha,
      concepto: _concepto,
      contraparte: _contraparte,
      documento: _documento,
      exigeCliente: _exigeCliente,
      errorNombre: _errorNombre,
      errorDocumento: _errorDocumento,
      conRecibo: _conRecibo,
      enEfectivo: _enEfectivo,
      // En «Cobrar» el comprobante se elige a la vista: la nota de que se
      // asigna solo ya no hace falta.
      emiteBoleta: _emiteBoleta && !_enCobro,
      pideFactura: _pideFactura,
      // Al fiar, el nombre hace falta aunque no lleve comprobante.
      mostrarCliente: !_sinComprobante || _fiado,
      conFiado: _enCobro,
      soloEfectivo: !estado.permisos.usaMedio(widget.tipo, MedioPago.yape),
      fiado: _fiado && _enCobro,
      cuentasFiado: _enCobro ? estado.cuentasFiado : const [],
      mostrarComprobantes: !_fiado,
      hintDocumento: !_enCobro
          ? null
          : _pideFactura
          ? 'Va impreso en la nota de venta, con su RUC'
          : _sinComprobante
          ? 'Queda en su cuenta de fiado'
          : 'Va impreso en la nota de venta',
      debajoDeCategoria: _cobroDeFiado && !_enCobro
          ? SelectorDeudor(
              cuentas: estado.cuentasFiado,
              elegido: _clienteFiado,
              error: _intentoGuardar ? _errorCobroFiado : null,
              onElegir: (cuenta) => setState(() => _elegirDeudor(cuenta)),
            )
          : null,
      encabezado: widget.cobro == null
          ? null
          : TotalCobro(
              cobro: widget.cobro!,
              centavos: centavos ?? 0,
              exportacion: _ventaExportacion,
              bloqueaBancarizacion: _bloqueaBancarizacion,
            ),
      opciones: widget.cobro == null
          ? null
          : OpcionesCobro(
              comprobante: _comprobanteCobro,
              onComprobante: (valor) => setState(() {
                _comprobanteCobro = valor;
              }),
              centavos: centavos ?? 0,
              totalConIgv: widget.cobro!.total,
              puedeExportar:
                  estado.negocio.vendeAlExterior || _ventaExportacion,
              exportacion: _ventaExportacion,
              onExportacion: _cambiarExportacion,
              esServicio: widget.cobro!.esServicio,
            ),
      bloqueaBancarizacion: _bloqueaBancarizacion,
      bloqueaCajaCerrada: _bloqueaCajaCerrada,
      onMontoChanged: (_) => setState(() {
        _seguirMonto();
        _errorProductos = null;
      }),
      onMontoSubmitted: (_) => _ultimoPaso ? _guardar() : _continuar(),
      onContraparteChanged: (_) => setState(() {}),
      onDocumentoChanged: (_) => setState(() {}),
      onElegirCategoria: _elegirCategoria,
      onAgregarCategoria:
          widget.tipo == Tipo.salio && estado.permisos.creaCategorias
          ? _agregarCategoria
          : null,
      onElegirCuenta: (cuenta) => setState(() => _cuentaElegida = cuenta),
      onElegirMedio: (medio) => setState(() {
        _medio = medio;
        // Lo fiado no lleva recibo: no entró plata.
        if (medio == MedioPago.fiado) _conRecibo = false;
      }),
      onElegirFecha: estado.permisos.cambiaFecha ? _elegirFecha : null,
      onCambiarRecibo: (valor) => setState(() {
        _conRecibo = valor;
        _indicePaso = 0;
      }),
    );

    final pasoProductos = PasoProductos(
      compra: _compraMercaderia,
      venta: _venta,
      esServicio: _ventaEsServicio,
      traeIgv: _traeIgv,
      exportacion: _ventaExportacion,
      lineas: _lineas,
      productos: estado.productosActivos,
      fecha: _fecha,
      montoCentavos: centavos,
      sumaLineas: _sumaLineas,
      montoCalculado: _montoCalculadoLineas,
      cuadra: centavos != null && _sumaLineas == _baseParaLineas,
      intento: _intentoProductos,
      error: _errorProductos,
      tipoComprobante: _tipoComprobanteProveedor,
      serieComprobante: _serieComprobanteProveedor,
      numeroComprobante: _numeroComprobanteProveedor,
      errorComprobante: _errorComprobanteProveedor,
      stockDisponible: (id) => estado.stockDisponible(
        id,
        fecha: _fecha,
        excluirId: widget.original?.id,
      ),
      ultimaFecha: (id) =>
          estado.ultimaFechaDe(id, excluirId: widget.original?.id),
      costoDeSalida: (id, cantidad) {
        try {
          return _kardexFormulario.costoDeSalida(id, cantidad, _fecha);
        } on StateError {
          return null;
        }
      },
      onAgregarLinea: _agregarLinea,
      onQuitarLinea: _quitarLinea,
      onCambioLinea: _cambioLinea,
      onSeleccionarProducto: _seleccionarProducto,
      onServicio: (valor) => setState(() {
        _ventaEsServicio = valor;
        if (valor) {
          for (final linea in _lineas) {
            linea.dispose();
          }
          _lineas.clear();
          _ventaExportacion = false;
        }
        _errorProductos = null;
      }),
      onTraeIgv: _cambiarTraeIgv,
      onExportacion: (valor) => setState(() {
        _ventaExportacion = valor;
        _errorProductos = null;
      }),
      onUsarMonto: _usarMontoCalculado,
      onTipoComprobante: (valor) => setState(() {
        if (valor != null) _tipoComprobanteProveedor = valor;
        _errorComprobanteProveedor = _validarComprobanteProveedor();
        _errorProductos = null;
      }),
      onSerieComprobante: (_) => setState(() {
        _errorComprobanteProveedor = _validarComprobanteProveedor();
      }),
      onNumeroComprobante: (_) => setState(() {
        _errorComprobanteProveedor = _validarComprobanteProveedor();
      }),
    );

    final pasoPago = PasoEfectivo(
      tipo: widget.tipo,
      monto: centavos ?? 0,
      entregado: _entregado,
      vuelto: _vuelto,
      onEntregado: (conteo) => setState(() {
        _entregado = conteo;
        _vueltoManual = null;
      }),
      onVuelto: (conteo) => setState(() => _vueltoManual = conteo),
      error: _errorPago,
    );

    final pasoVoucher = PasoVoucher(
      tipo: widget.tipo,
      medio: _medio,
      categoria: _categoria,
      centavos: centavos ?? 0,
      fecha: _fecha,
      enDialogo: widget.enDialogo,
      cuenta: _cuentaDelFormato,
      bancoNegocio: estado.negocio.entidadFinanciera,
      transaccion: _transaccion,
      contraparte: _contraparte,
      documento: _documento,
      bancoTercero: _bancoTercero,
      vinculo: _vinculo,
      documentoPago: _documentoPago,
      situacion: _situacion,
      archivo: _voucher,
      leyendo: _leyendo,
      lectura: _lectura,
      errorLectura: _errorLectura,
      errorTransaccion: _errorTransaccion,
      errorVoucher: _errorVoucher,
      errorNombre: _errorNombre,
      errorDocumento: _errorDocumento,
      exigeCliente: _exigeCliente,
      pideFactura: _pideFactura,
      duplicado: _enBanco
          ? estado.conNumeroDeOperacion(_transaccion.text)
          : null,
      onTomarFoto: () => _adjuntar(camara: true),
      onElegirArchivo: () => _adjuntar(camara: false),
      onQuitarArchivo: () => setState(() {
        _voucher = null;
        _rutaVoucherOriginal = null;
        _lectura = null;
        _errorLectura = null;
      }),
      onBanco: (banco) => setState(() => _bancoTercero = banco),
      onVinculo: (vinculo) => setState(() => _vinculo = vinculo),
      onDocumentoPago: (documento) =>
          setState(() => _documentoPago = documento),
      onSituacion: (situacion) => setState(() => _situacion = situacion),
      onUsarMonto: _usarMontoLeido,
      onUsarFecha: _usarFechaLeida,
      onCambio: (_) => setState(() {}),
    );

    final pasoComprobante = PasoComprobante(
      movimiento: _provisional(),
      negocio: context.watch<EstadoCaja>().negocio,
      conBoleta: _emiteBoleta,
      itemsBoleta: [
        ...ItemComprobante.deNuevas(
          _lineasNuevas,
          context.read<EstadoCaja>().producto,
        ),
        ...ItemComprobante.deServicios(_serviciosCobro),
      ],
      tesorero: _tesorero,
      tesoreroFijo: _tesoreroFijo,
      onTesoreroFijo: (valor) => setState(() => _tesoreroFijo = valor),
    );

    final cuerpo = switch (_paso) {
      _Paso.datos => pasoDatos,
      _Paso.productos => pasoProductos,
      _Paso.voucher => pasoVoucher,
      _Paso.pago => pasoPago,
      _Paso.comprobante => pasoComprobante,
    };

    final cabecera = CabeceraRegistro(
      entro: entro,
      color: color,
      enDialogo: widget.enDialogo,
      onCerrar: () => Navigator.of(context).pop(),
      titulo: widget.cobro == null ? null : 'Cobrar',
      bajada: widget.cobro?.resumen,
      icono: widget.cobro == null ? null : Icons.point_of_sale_rounded,
    );

    if (widget.enDialogo) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          cabecera,
          if (_pasos.length > 1)
            IndicadorPasos(
              pasos: [for (final paso in _pasos) paso.etiqueta],
              actual: _indicePaso,
              color: color,
            ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(28, 22, 28, 22),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: KeyedSubtree(key: ValueKey(_paso), child: cuerpo),
              ),
            ),
          ),
          _pie(color),
        ],
      );
    }

    final contenido = Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Center(
            child: Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: Tokens.bordeFuerte,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 14),
          cabecera,
          if (_pasos.length > 1) ...[
            const SizedBox(height: 10),
            IndicadorPasos(
              pasos: [for (final paso in _pasos) paso.etiqueta],
              actual: _indicePaso,
              color: color,
              compacto: true,
            ),
          ],
          const SizedBox(height: 18),
          cuerpo,
          if (_errorGuardar != null) ...[
            const SizedBox(height: 14),
            AvisoRegistro(_errorGuardar!, bloquea: true),
          ],
        ],
      ),
    );

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: SingleChildScrollView(child: contenido)),
          _pie(color, compacto: true),
        ],
      ),
    );
  }

  /// Pie de acciones consistente en celular y escritorio.
  /// En el último paso permite guardar o guardar e imprimir.
  Widget _pie(Color color, {bool compacto = false}) {
    return PieRegistro(
      color: color,
      ultimoPaso: _ultimoPaso,
      hayBoleta: _emiteBoleta,
      hayRecibo: _conRecibo,
      guardando: _guardando,
      bloqueaBancarizacion: _bloqueaBancarizacion,
      bloqueaCajaCerrada: _bloqueaCajaCerrada,
      errorGuardar: _errorGuardar,
      compacto: compacto,
      onAtras: _indicePaso == 0 ? () => Navigator.of(context).pop() : _atras,
      onContinuar: _continuar,
      onGuardar: () => _guardar(),
      onGuardarEImprimir: (que) => _guardar(imprimir: que),
      onAbrirCaja: widget.onAbrirCaja == null ? null : _irAAbrirCaja,
      etiquetaGuardar: !_enCobro
          ? 'Guardar'
          : _fiado
          ? 'Anotar fiado'
          : 'Cobrar',
    );
  }
}
