import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/formato.dart';
import '../../core/tema.dart';
import '../../datos/repositorio/repositorio_movimientos.dart';
import '../../dominio/almacen.dart';
import '../../dominio/importe.dart';
import '../../dominio/mercaderia.dart';
import '../../dominio/reglas_mercaderia.dart';
import '../../dominio/tablas_sunat.dart';
import '../../dominio/precio.dart';
import '../../estado/estado_caja.dart';
import '../widgets/ayuda_precio.dart';

/// Alta y edición de un producto, con lo que hay de él y a cuánto se vende.
///
/// Un producto nuevo entra con su inventario inicial en un solo paso: las
/// unidades que hay y lo que costó cada una quedan en el kardex con fecha de
/// hoy. Después, el stock y el costo sólo cambian con compras, ventas y
/// operaciones, así que al editar un producto con movimientos se muestran
/// pero no se escriben.
class ProductoDialogo extends StatefulWidget {
  const ProductoDialogo({
    super.key,
    this.producto,
    this.nombre,
    this.conStock = true,
  });

  final Mercaderia? producto;

  /// El nombre con que empieza un producto nuevo: lo que se buscó y no estaba.
  final String? nombre;

  /// Si pregunta cuánto hay. Desde una compra no hace falta: la compra misma
  /// trae el stock.
  final bool conStock;

  static Future<Mercaderia?> abrir(
    BuildContext context, {
    Mercaderia? producto,
    String? nombre,
    bool conStock = true,
  }) {
    final movil = MediaQuery.sizeOf(context).width < 600;
    return showDialog<Mercaderia>(
      context: context,
      barrierColor: Tokens.cromo.withValues(alpha: .38),
      builder: (_) => Dialog(
        insetPadding: EdgeInsets.all(movil ? 10 : 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640, maxHeight: 780),
          child: ProductoDialogo(
            producto: producto,
            nombre: nombre,
            conStock: conStock,
          ),
        ),
      ),
    );
  }

  @override
  State<ProductoDialogo> createState() => _ProductoDialogoState();
}

class _ProductoDialogoState extends State<ProductoDialogo> {
  final _nombre = TextEditingController();
  final _codigo = TextEditingController();
  final _tipoOtro = TextEditingController();
  final _unidadOtra = TextEditingController();
  final _cantidad = TextEditingController();
  final _costo = TextEditingController();
  final _precio = TextEditingController();
  final _factorCompra = TextEditingController();

  late String _tipoExistencia;
  late String _unidad;
  late String _unidadFactura;
  String? _unidadCompra;
  bool _activo = true;
  bool _intentoGuardar = false;
  bool _guardando = false;
  String? _errorGeneral;

  /// Los nombres y códigos de los demás productos, para avisar al momento
  /// si se repiten: se arman una vez al abrir.
  late final Set<String> _nombresUsados;
  late final Set<String> _codigosUsados;
  late final bool _tieneMovimientos;

  @override
  void initState() {
    super.initState();
    final estado = context.read<EstadoCaja>();
    final p = widget.producto;
    final demas = estado.productos.where((m) => m.id != p?.id);
    _nombresUsados = {for (final m in demas) Mercaderia.claveDe(m.nombre)};
    _codigosUsados = {for (final m in demas) m.codigo};
    _tieneMovimientos = p != null && estado.tieneMovimientosAlmacen(p.id);

    _nombre.text = p?.nombre ?? Mercaderia.limpiarNombre(widget.nombre ?? '');
    _codigo.text = p?.codigo.isNotEmpty == true
        ? p!.codigo
        : ReglasMercaderia.codigoSugerido(estado.productos);
    _precio.text = p?.precioVenta == null
        ? ''
        : (p!.precioVenta! / 100).toStringAsFixed(2);
    _tipoExistencia = p?.tipoExistencia ?? TablasSunat.mercaderia;
    _tipoOtro.text = p?.tipoOtro ?? '';
    _unidad = p?.unidad ?? TablasSunat.unidadesSueltas;
    _unidadOtra.text = p?.unidadOtra ?? '';
    _unidadCompra = p?.unidadCompra;
    _factorCompra.text = p?.factorCompra == null
        ? ''
        : Cantidad.texto(p!.factorCompra!);
    _unidadFactura =
        p?.codigoUnidadFactura ?? TablasSunat.unidadFacturaDe(_unidad);
    _activo = p?.activo ?? true;
  }

  @override
  void dispose() {
    _nombre.dispose();
    _codigo.dispose();
    _tipoOtro.dispose();
    _unidadOtra.dispose();
    _cantidad.dispose();
    _costo.dispose();
    _precio.dispose();
    _factorCompra.dispose();
    super.dispose();
  }

  /// Si se escribe lo que hay: producto nuevo, o uno que todavía no pasó
  /// por el almacén.
  bool get _pideStock => widget.conStock && !_tieneMovimientos;

  bool get _otroTipo => _tipoExistencia == TablasSunat.otraExistencia;
  bool get _otraUnidad => _unidad == TablasSunat.otraUnidad;

  /// «und», «kg» o lo especificado con el 99.
  String get _abreviatura {
    if (_otraUnidad) {
      final escrita = Mercaderia.limpiarNombre(_unidadOtra.text);
      return escrita.isEmpty ? 'unid.' : escrita;
    }
    return TablasSunat.unidad(_unidad)?.abreviatura ?? _unidad;
  }

  // --- Lo escrito, ya leído ---

  /// Las unidades que hay, en milésimas; cero si se dejó vacío.
  int? get _cantidadLeida {
    final texto = _cantidad.text.trim();
    return texto.isEmpty ? 0 : Cantidad.leer(texto);
  }

  /// El costo por unidad en millonésimas de sol, para que una caja de 12 a
  /// S/ 25.00 se pueda anotar como S/ 2.083333 por unidad.
  int? get _costoLeido => _leerMillonesimas(_costo.text);

  /// Lo que costó todo lo que hay, en centavos.
  int? get _costoTotal {
    final cantidad = _cantidadLeida;
    final costo = _costoLeido;
    if (cantidad == null || costo == null || cantidad <= 0 || costo <= 0) {
      return null;
    }
    final total =
        (BigInt.from(cantidad) * BigInt.from(costo) + BigInt.from(5000000)) ~/
        BigInt.from(10000000);
    if (total <= BigInt.zero || total > BigInt.from(Importe.maximoCentavos)) {
      return null;
    }
    return total.toInt();
  }

  int? get _precioLeido =>
      _precio.text.trim().isEmpty ? null : Importe.leer(_precio.text);

  /// El precio escrito, sólo si sirve para hacer cuentas.
  int? get _precioValido {
    final precio = _precioLeido;
    return precio == null || precio <= 0 ? null : precio;
  }

  /// Lo que costó cada unidad sin IGV, en centavos: el costo que se escribe
  /// para lo que hay o, si el producto ya se movió, el promedio del kardex.
  double? _costoParaPrecio(EstadoCaja estado) {
    if (_pideStock) {
      final costo = _costoLeido;
      return costo == null || costo <= 0 ? null : costo / 10000;
    }
    final producto = widget.producto;
    if (producto == null) return null;
    final saldo = estado.kardex.saldo(producto.id);
    return ReglasPrecio.costoUnitario(saldo.costo, saldo.cantidad);
  }

  static int? _leerMillonesimas(String texto) {
    final limpio = texto.trim().replaceAll(',', '.');
    if (!RegExp(r'^\d+(?:\.\d{1,6})?$').hasMatch(limpio)) return null;
    final partes = limpio.split('.');
    final soles = int.tryParse(partes[0]);
    if (soles == null || soles > Importe.maximoCentavos ~/ 100) return null;
    final decimales = partes.length == 2
        ? partes[1].padRight(6, '0')
        : '000000';
    return soles * 1000000 + int.parse(decimales);
  }

  // --- Errores ---
  // Los repetidos se avisan mientras se escribe; lo demás, al guardar.

  String? get _errorNombre {
    final nombre = Mercaderia.limpiarNombre(_nombre.text);
    if (nombre.isNotEmpty &&
        _nombresUsados.contains(Mercaderia.claveDe(nombre))) {
      return 'Ya existe un producto con este nombre.';
    }
    if (!_intentoGuardar) return null;
    if (nombre.isEmpty) return 'Escribe el nombre del producto.';
    if (nombre.length > ReglasMercaderia.largoMaximo) {
      return 'Usa ${ReglasMercaderia.largoMaximo} caracteres o menos.';
    }
    return null;
  }

  String? get _errorCodigo {
    final escrito = Mercaderia.limpiarCodigo(_codigo.text);
    if (escrito.isNotEmpty && _codigosUsados.contains(escrito)) {
      return 'Ya existe un producto con este código.';
    }
    if (!_intentoGuardar) return null;
    try {
      ReglasMercaderia.validarCodigo(_codigo.text);
      return null;
    } on ArgumentError catch (e) {
      return '${e.message}';
    }
  }

  String? get _errorTipoOtro =>
      _intentoGuardar && _otroTipo && _tipoOtro.text.trim().isEmpty
      ? 'Escribe qué tipo de existencia es.'
      : null;

  String? get _errorUnidadOtra =>
      _intentoGuardar && _otraUnidad && _unidadOtra.text.trim().isEmpty
      ? 'Escribe cuál es la unidad.'
      : null;

  String? get _errorCantidad {
    if (!_intentoGuardar || !_pideStock) return null;
    final cantidad = _cantidadLeida;
    if (cantidad == null) return 'Escribe un número, como 12 o 2.5.';
    if (cantidad > 0 &&
        TablasSunat.unidadEntera(_unidad) &&
        !Cantidad.esEntera(cantidad)) {
      return 'En $_abreviatura va sin decimales.';
    }
    return null;
  }

  String? get _errorCosto {
    if (!_intentoGuardar || !_pideStock) return null;
    final cantidad = _cantidadLeida;
    if (cantidad == null || cantidad == 0) return null;
    if (_costo.text.trim().isEmpty) return 'Escribe cuánto costó cada uno.';
    final costo = _costoLeido;
    if (costo == null || costo <= 0) return 'Escribe un costo mayor que cero.';
    if (_costoTotal == null) return 'Revisa el costo: el total no es válido.';
    return null;
  }

  String? get _errorPrecio {
    if (!_intentoGuardar || _precio.text.trim().isEmpty) return null;
    final precio = _precioLeido;
    return precio == null || precio <= 0
        ? 'Escribe un precio mayor que cero.'
        : null;
  }

  String? get _errorFactor {
    if (!_intentoGuardar || _unidadCompra == null) return null;
    final factor = Cantidad.leer(_factorCompra.text);
    if (factor == null || factor <= 0) {
      return 'Escribe cuánto trae cada ${TablasSunat.unidad(_unidadCompra!)!.abreviatura}.';
    }
    if (TablasSunat.unidadEntera(_unidad) && !Cantidad.esEntera(factor)) {
      return 'El factor debe ser entero para esta unidad de stock.';
    }
    return null;
  }

  bool get _hayErrores =>
      _errorNombre != null ||
      _errorCodigo != null ||
      _errorTipoOtro != null ||
      _errorUnidadOtra != null ||
      _errorCantidad != null ||
      _errorCosto != null ||
      _errorPrecio != null ||
      _errorFactor != null;

  // --- Guardar ---

  Future<void> _guardar() async {
    if (_guardando) return;
    setState(() {
      _intentoGuardar = true;
      _errorGeneral = null;
    });
    if (_hayErrores) return;

    setState(() => _guardando = true);
    final estado = context.read<EstadoCaja>();
    final cantidad = _pideStock ? (_cantidadLeida ?? 0) : 0;
    final costoTotal = cantidad > 0 ? _costoTotal : null;
    final factor = _unidadCompra == null
        ? null
        : Cantidad.leer(_factorCompra.text);
    final anterior = widget.producto;
    var productoGuardado = false;
    try {
      final Mercaderia guardado;
      if (anterior == null) {
        // El producto y su inventario inicial, juntos o ninguno.
        guardado = await estado.crearProducto(
          ProductoPorImportar(
            nombre: _nombre.text,
            codigo: _codigo.text,
            tipoExistencia: _tipoExistencia,
            tipoOtro: _tipoOtro.text,
            unidad: _unidad,
            unidadOtra: _unidadOtra.text,
            precioVenta: _precioLeido,
            cantidad: cantidad,
            costoTotal: costoTotal,
            unidadCompra: _unidadCompra,
            factorCompra: factor,
            unidadFactura: _unidadFactura,
          ),
        );
      } else {
        guardado = await estado.guardarProducto(
          id: anterior.id,
          nombre: _nombre.text,
          codigo: _codigo.text,
          tipoExistencia: _tipoExistencia,
          tipoOtro: _tipoOtro.text,
          unidad: _unidad,
          unidadOtra: _unidadOtra.text,
          stockMinimo: anterior.stockMinimo,
          precioVenta: _precioLeido,
          activo: _activo,
          unidadCompra: _unidadCompra,
          factorCompra: factor,
          unidadFactura: _unidadFactura,
        );
        productoGuardado = true;
        if (cantidad > 0) {
          await estado.registrarEnAlmacen(
            operacion: OperacionAlmacen.saldoInicial,
            mercaderiaId: guardado.id,
            fecha: DateTime.now(),
            cantidad: cantidad,
            costoTotal: costoTotal,
          );
        }
      }
      if (mounted) Navigator.of(context).pop(guardado);
    } catch (e) {
      if (mounted) {
        setState(() => _errorGeneral = _mensaje(e, productoGuardado));
      }
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  /// Si el producto se guardó pero lo que hay no, se dice así: lo primero
  /// ya quedó.
  static String _mensaje(Object error, bool productoGuardado) {
    final texto = error is ArgumentError
        ? '${error.message}'
        : 'No se pudo guardar. $error';
    return productoGuardado
        ? 'Los cambios del producto se guardaron, pero no lo que hay: $texto'
        : texto;
  }

  // --- Pantalla ---

  Widget _campo({
    required String etiqueta,
    required TextEditingController controller,
    String? ayuda,
    String? pista,
    String? error,
    String? prefijo,
    String? sufijo,
    TextInputType? teclado,
    List<TextInputFormatter>? formatters,
    bool autofoco = false,
  }) {
    return TextField(
      controller: controller,
      keyboardType: teclado,
      inputFormatters: formatters,
      autofocus: autofoco,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        labelText: etiqueta,
        helperText: ayuda,
        helperMaxLines: 2,
        hintText: pista,
        errorText: error,
        errorMaxLines: 2,
        prefixText: prefijo,
        suffixText: sufijo,
        isDense: true,
      ),
    );
  }

  static final _soloNumeros = [
    FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
  ];

  /// El total del inventario inicial, bajo el costo.
  String get _ayudaCosto {
    final total = _costoTotal;
    if (total == null) return 'Lo que te costó cada uno.';
    return 'Total ${Formato.soles(total / 100)}';
  }

  /// El precio que paga el cliente, con la ayuda del mínimo y la ganancia
  /// debajo. Va en su propia fila: junto a otros dos campos no entraba.
  Widget _campoPrecio(EstadoCaja estado) {
    // El precio lo pone sólo el administrador: el almacenero lo ve, nada más.
    if (!estado.permisos.ponePrecio) {
      final precio = _precioLeido;
      return Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: Tokens.fondo,
          borderRadius: BorderRadius.circular(Tokens.radio),
        ),
        child: Row(
          children: [
            const Icon(Icons.sell_outlined, size: 18, color: Tokens.texto2),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                precio == null
                    ? 'Sin precio de venta: lo pone el administrador, y '
                          'mientras tanto no se vende.'
                    : 'Precio de venta ${Formato.soles(precio / 100)}, con '
                          'IGV. Lo cambia el administrador.',
                style: const TextStyle(
                  fontSize: 12.5,
                  height: 1.4,
                  color: Tokens.texto2,
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _campo(
          etiqueta: 'Precio de venta (con IGV)',
          controller: _precio,
          prefijo: 'S/ ',
          error: _errorPrecio,
          teclado: const TextInputType.numberWithOptions(decimal: true),
          formatters: _soloNumeros,
        ),
        AyudaPrecio(
          costo: _costoParaPrecio(estado),
          precio: _precioValido,
          unidad: _abreviatura,
          avisarSinPrecio: true,
          onUsar: (centavos) => setState(
            () => _precio.text = (centavos / 100).toStringAsFixed(2),
          ),
        ),
      ],
    );
  }

  /// Lo que hay y cuánto costó, para el inventario inicial.
  Widget _filaStock(double ancho) {
    final cantidad = _campo(
      etiqueta: 'Unidades que hay',
      controller: _cantidad,
      sufijo: _abreviatura,
      pista: '0',
      ayuda: 'Lo que tienes hoy.',
      error: _errorCantidad,
      teclado: const TextInputType.numberWithOptions(decimal: true),
      formatters: _soloNumeros,
    );
    final costo = _campo(
      etiqueta: 'Costo unitario (sin IGV)',
      controller: _costo,
      prefijo: 'S/ ',
      ayuda: _ayudaCosto,
      error: _errorCosto,
      teclado: const TextInputType.numberWithOptions(decimal: true),
      formatters: _soloNumeros,
    );
    final campos = [cantidad, costo];
    if (ancho < 480) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < campos.length; i++) ...[
            if (i > 0) const SizedBox(height: 12),
            campos[i],
          ],
        ],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < campos.length; i++) ...[
          if (i > 0) const SizedBox(width: 12),
          Expanded(child: campos[i]),
        ],
      ],
    );
  }

  /// Al editar un producto que ya se movió: lo que hay, sin poder cambiarlo.
  Widget _stockActual(EstadoCaja estado) {
    final saldo = estado.kardex.saldo(widget.producto!.id);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
      decoration: BoxDecoration(
        color: Tokens.fondo,
        borderRadius: BorderRadius.circular(Tokens.radio),
        border: Border.all(color: Tokens.borde),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 1),
            child: Icon(
              Icons.inventory_outlined,
              size: 18,
              color: Tokens.texto2,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: 'Hay ${Cantidad.texto(saldo.cantidad)} $_abreviatura',
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: Tokens.texto,
                    ),
                  ),
                  TextSpan(
                    text:
                        ' · costo promedio ${Formato.soles(saldo.costoUnitario)}',
                  ),
                  const TextSpan(
                    text:
                        '\nEl stock y el costo cambian con las compras, las '
                        'ventas y las operaciones del inventario.',
                    style: TextStyle(fontSize: 12, height: 1.5),
                  ),
                ],
              ),
              style: const TextStyle(
                fontSize: 13,
                height: 1.35,
                color: Tokens.texto2,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ancho = MediaQuery.sizeOf(context).width;
    final estado = context.watch<EstadoCaja>();
    final nuevo = widget.producto == null;

    return Material(
      color: Tokens.superficie,
      borderRadius: BorderRadius.circular(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 18, 14, 14),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: Tokens.marcaSuave,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.inventory_2_outlined,
                    color: Tokens.marcaOscura,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    nuevo ? 'Nuevo producto' : 'Editar producto',
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                      color: Tokens.texto,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Cerrar',
                  onPressed: _guardando
                      ? null
                      : () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: Tokens.borde),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 18, 22, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _campo(
                    etiqueta: 'Nombre del producto',
                    controller: _nombre,
                    ayuda: 'Nombre con el que aparecerá al registrar.',
                    error: _errorNombre,
                    autofoco: nuevo && _nombre.text.isEmpty,
                  ),
                  const SizedBox(height: 12),
                  _campo(
                    etiqueta: 'Código',
                    controller: _codigo,
                    ayuda: 'Sugerido automáticamente; puedes modificarlo.',
                    error: _errorCodigo,
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    initialValue: _tipoExistencia,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Tipo de existencia',
                      isDense: true,
                    ),
                    items: [
                      for (final tipo in TablasSunat.tiposDeExistencia)
                        DropdownMenuItem(
                          value: tipo.codigo,
                          child: Text(
                            '${tipo.codigo} · ${tipo.descripcion}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) => setState(() {
                      if (v != null) _tipoExistencia = v;
                    }),
                  ),
                  if (_otroTipo) ...[
                    const SizedBox(height: 10),
                    _campo(
                      etiqueta: 'Especifica el tipo de existencia',
                      controller: _tipoOtro,
                      pista: 'Ej.: Envases retornables',
                      error: _errorTipoOtro,
                      autofoco: _tipoOtro.text.isEmpty,
                    ),
                  ],
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: _unidad,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Unidad de stock',
                      isDense: true,
                    ),
                    items: [
                      for (final unidad in TablasSunat.unidades)
                        DropdownMenuItem(
                          value: unidad.codigo,
                          child: Text(
                            unidad.codigo == TablasSunat.otraUnidad
                                ? '${unidad.codigo} · ${unidad.descripcion}'
                                : '${unidad.codigo} · ${unidad.abreviatura} · ${unidad.descripcion}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: _tieneMovimientos
                        ? null
                        : (v) => setState(() {
                            if (v != null) {
                              _unidad = v;
                              if (_unidadCompra == v) _unidadCompra = null;
                              _unidadFactura = TablasSunat.unidadFacturaDe(v);
                            }
                          }),
                  ),
                  if (_tieneMovimientos)
                    const Padding(
                      padding: EdgeInsets.only(top: 5),
                      child: Text(
                        'La unidad no se puede cambiar porque el producto ya tiene movimientos.',
                        style: TextStyle(fontSize: 11.5, color: Tokens.texto2),
                      ),
                    ),
                  if (_otraUnidad) ...[
                    const SizedBox(height: 10),
                    _campo(
                      etiqueta: 'Especifica la unidad',
                      controller: _unidadOtra,
                      pista: 'Ej.: docena, par, rollo',
                      ayuda: 'Así se verá junto a las cantidades.',
                      error: _errorUnidadOtra,
                      autofoco: _unidadOtra.text.isEmpty && !_tieneMovimientos,
                    ),
                  ],
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String?>(
                    initialValue: _unidadCompra,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Unidad en que se compra (opcional)',
                      isDense: true,
                    ),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('La misma unidad del stock'),
                      ),
                      for (final unidad in TablasSunat.unidades)
                        if (unidad.codigo != _unidad &&
                            unidad.codigo != TablasSunat.otraUnidad)
                          DropdownMenuItem<String?>(
                            value: unidad.codigo,
                            child: Text(
                              '${unidad.abreviatura} · ${unidad.descripcion}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                    ],
                    onChanged: (v) => setState(() {
                      _unidadCompra = v;
                      _factorCompra.clear();
                    }),
                  ),
                  if (_unidadCompra != null) ...[
                    const SizedBox(height: 12),
                    _campo(
                      etiqueta:
                          'Cuánto trae cada ${TablasSunat.unidad(_unidadCompra!)!.abreviatura}',
                      controller: _factorCompra,
                      ayuda: 'Ejemplo: 12 cajas equivalen a 144 unidades si cada caja trae 12.',
                      error: _errorFactor,
                      teclado: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      formatters: _soloNumeros,
                    ),
                  ],
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: _unidadFactura,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Unidad de factura electrónica',
                      isDense: true,
                    ),
                    items: [
                      for (final unidad in TablasSunat.unidadesFactura)
                        DropdownMenuItem(
                          value: unidad.codigo,
                          child: Text(
                            '${unidad.codigo} · ${unidad.descripcion}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (v) => setState(() {
                      if (v != null) _unidadFactura = v;
                    }),
                  ),
                  const SizedBox(height: 18),
                  if (!nuevo && _tieneMovimientos && widget.conStock) ...[
                    _stockActual(estado),
                    const SizedBox(height: 14),
                  ],
                  if (_pideStock) ...[
                    _filaStock(ancho),
                    const SizedBox(height: 8),
                    const Text(
                      'Si escribes unidades, entran hoy al kardex como '
                      'inventario inicial. Te avisaremos para reponer cuando '
                      'quede el 20 % o menos.',
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.4,
                        color: Tokens.texto2,
                      ),
                    ),
                    const SizedBox(height: 18),
                  ],
                  _campoPrecio(estado),
                  if (!nuevo) ...[
                    const SizedBox(height: 8),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Producto activo'),
                      subtitle: const Text(
                        'Si lo desactivas, deja de aparecer al registrar; su historial se conserva.',
                      ),
                      value: _activo,
                      onChanged: (v) => setState(() => _activo = v),
                    ),
                  ],
                  if (_errorGeneral != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: Tokens.salioSuave,
                        borderRadius: BorderRadius.circular(Tokens.radio),
                      ),
                      child: Text(
                        _errorGeneral!,
                        style: const TextStyle(
                          color: Tokens.salio,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const Divider(height: 1, color: Tokens.borde),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
            child: Row(
              children: [
                const Spacer(),
                OutlinedButton(
                  onPressed: _guardando
                      ? null
                      : () => Navigator.of(context).pop(),
                  child: const Text('Cancelar'),
                ),
                const SizedBox(width: 10),
                FilledButton.icon(
                  onPressed: _guardando ? null : _guardar,
                  icon: _guardando
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.check_rounded, size: 18),
                  label: Text(nuevo ? 'Agregar producto' : 'Guardar cambios'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
