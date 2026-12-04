import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/busqueda.dart';
import '../../core/formato.dart';
import '../../core/tema.dart';
import '../../dominio/almacen.dart';
import '../../dominio/categoria.dart';
import '../../dominio/enums.dart';
import '../../dominio/kardex.dart';
import '../../dominio/mercaderia.dart';
import '../../estado/estado_caja.dart';
import '../registro/registro_hoja.dart';
import 'importar_productos.dart';
import 'inventario_inicial.dart';
import 'producto_dialogo.dart';

/// Catálogo con saldos calculados directamente desde el kardex.
class ProductosSeccion extends StatefulWidget {
  const ProductosSeccion({super.key});

  @override
  State<ProductosSeccion> createState() => _ProductosSeccionState();
}

class _ProductosSeccionState extends State<ProductosSeccion> {
  final _buscar = TextEditingController();
  String _filtroEstado = 'Todos';

  /// Lo escrito, ya sin tildes. Se toma un momento después de la última
  /// letra: escribir «arroz» rápido filtra una vez, no cinco.
  List<String> _palabras = const [];
  Timer? _espera;

  @override
  void dispose() {
    _espera?.cancel();
    _buscar.dispose();
    super.dispose();
  }

  void _alEscribir(String _) {
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 200), () {
      if (mounted) setState(() => _palabras = palabrasDe(_buscar.text));
    });
  }

  void _limpiarBusqueda() {
    _espera?.cancel();
    _buscar.clear();
    setState(() => _palabras = const []);
  }

  Future<void> _nuevoProducto() async {
    await ProductoDialogo.abrir(context);
  }

  Future<void> _editar(Mercaderia producto) async {
    await ProductoDialogo.abrir(context, producto: producto);
  }

  Future<void> _inventarioInicial(Mercaderia producto) async {
    if (!producto.activo) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Activa el producto para registrar o corregir su inventario.',
          ),
        ),
      );
      return;
    }
    await InventarioInicialDialogo.abrir(context, producto);
  }

  Future<void> _importar() async {
    await ImportarProductosDialogo.abrir(context);
  }

  Future<void> _registrarCompra() async {
    await RegistroHoja.abrir(
      context,
      Tipo.salio,
      categoriaInicialId: Categoria.mercaderia.id,
    );
  }

  Future<void> _cambiarEstado(Mercaderia producto) async {
    final activar = !producto.activo;
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(activar ? 'Activar producto' : 'Desactivar producto'),
        content: Text(
          activar
              ? '${producto.nombre} volverá a aparecer al registrar compras y ventas.'
              : '${producto.nombre} dejará de aparecer al registrar. Su historial y su kardex se conservarán.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(activar ? 'Activar' : 'Desactivar'),
          ),
        ],
      ),
    );
    if (confirmar != true || !mounted) return;
    try {
      await context.read<EstadoCaja>().guardarProducto(
        id: producto.id,
        nombre: producto.nombre,
        codigo: producto.codigo,
        tipoExistencia: producto.tipoExistencia,
        unidad: producto.unidad,
        stockMinimo: producto.stockMinimo,
        precioVenta: producto.precioVenta,
        activo: activar,
        unidadCompra: producto.unidadCompra,
        factorCompra: producto.factorCompra,
        unidadFactura: producto.codigoUnidadFactura,
        tipoOtro: producto.tipoOtro,
        unidadOtra: producto.unidadOtra,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('No se pudo cambiar el estado. $e')),
      );
    }
  }

  // Lo que ya se filtró, para no repetirlo en cada redibujo: se rehace sólo
  // si cambia el catálogo, el kardex, lo escrito o el filtro.
  List<Mercaderia>? _catalogo;
  List<String> _claves = const [];
  (List<Mercaderia>, Kardex, List<String>, String, List<Mercaderia>)? _ultimo;

  List<Mercaderia> _filtrados(EstadoCaja estado) {
    final productos = estado.productos;
    final kardex = estado.kardex;
    final ultimo = _ultimo;
    if (ultimo != null &&
        identical(ultimo.$1, productos) &&
        identical(ultimo.$2, kardex) &&
        identical(ultimo.$3, _palabras) &&
        ultimo.$4 == _filtroEstado) {
      return ultimo.$5;
    }
    if (!identical(_catalogo, productos)) {
      _catalogo = productos;
      _claves = [
        for (final p in productos) paraBuscar('${p.codigo} ${p.nombre}'),
      ];
    }
    final lista = <Mercaderia>[
      for (var i = 0; i < productos.length; i++)
        if (_pasaFiltro(estado, productos[i]) &&
            coincide(_claves[i], _palabras))
          productos[i],
    ];
    _ultimo = (productos, kardex, _palabras, _filtroEstado, lista);
    return lista;
  }

  static const _filtros = [
    'Todos',
    'Activos',
    'Inactivos',
    _porReponer,
    _sinStock,
    _sinPrecio,
    _precioBajo,
  ];
  static const _porReponer = 'Por reponer';
  static const _sinStock = 'Sin stock';
  static const _sinPrecio = 'Sin precio';
  static const _precioBajo = 'Precio bajo';

  /// «Por reponer» y «Sin stock» miran sólo los activos, como el aviso del
  /// encabezado: un producto que ya no se vende no se repone.
  bool _pasaFiltro(EstadoCaja estado, Mercaderia p) => switch (_filtroEstado) {
    'Activos' => p.activo,
    'Inactivos' => !p.activo,
    _porReponer => estado.porReponer(p.id),
    _sinStock => p.activo && estado.kardex.saldo(p.id).cantidad <= 0,
    _sinPrecio => p.activo && !p.tienePrecio,
    _precioBajo => estado.tienePrecioBajo(p.id),
    _ => true,
  };

  @override
  Widget build(BuildContext context) {
    final estado = context.watch<EstadoCaja>();
    final permisos = estado.permisos;
    final productos = _filtrados(estado);
    final valorTotal = estado.kardex.valorTotal();
    final alertas = estado.alertasInventario;
    final sinStock = alertas.where((a) => a.cantidad <= 0).length;
    final sinPrecio = estado.sinPrecio.length;
    final precioBajo = estado.precioBajo.length;
    final pantalla = MediaQuery.sizeOf(context);
    // En una ventana baja la cabecera no deja lugar a la tabla: ahí todo se
    // desliza junto, como en el celular.
    final escritorio = pantalla.width >= 760 && pantalla.height >= 640;

    final cabecera = Padding(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, medidas) {
              final compacto = medidas.maxWidth < 900;
              final acciones = Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: compacto ? WrapAlignment.start : WrapAlignment.end,
                children: [
                  // Las compras pagan plata y el Excel trae precios: las dos
                  // cosas son del administrador.
                  if (permisos.registraCompras)
                    OutlinedButton.icon(
                      onPressed: _registrarCompra,
                      icon: const Icon(
                        Icons.add_shopping_cart_outlined,
                        size: 17,
                      ),
                      label: const Text('Registrar compra'),
                    ),
                  if (permisos.importaProductos)
                    OutlinedButton.icon(
                      onPressed: _importar,
                      icon: const Icon(Icons.upload_file_outlined, size: 17),
                      label: const Text('Importar Excel'),
                    ),
                  FilledButton.icon(
                    onPressed: _nuevoProducto,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Nuevo producto'),
                  ),
                ],
              );
              if (compacto) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Productos',
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                        color: Tokens.texto,
                      ),
                    ),
                    const SizedBox(height: 10),
                    acciones,
                  ],
                );
              }
              return Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Productos',
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                        color: Tokens.texto,
                      ),
                    ),
                  ),
                  acciones,
                ],
              );
            },
          ),
          const SizedBox(height: 14),
          _ResumenInventario(
            valorCentavos: valorTotal,
            productos: estado.productos.length,
            porReponer: alertas.length,
            sinPrecio: sinPrecio,
          ),
          const SizedBox(height: 14),
          // Sólo el campo se redibuja con cada letra (para la ×); la
          // lista espera a que termines de escribir.
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _buscar,
            builder: (context, valor, _) => TextField(
              controller: _buscar,
              onChanged: _alEscribir,
              decoration: InputDecoration(
                hintText: 'Buscar por código o descripción',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: valor.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Limpiar búsqueda',
                        onPressed: _limpiarBusqueda,
                        icon: const Icon(Icons.close_rounded),
                      ),
                isDense: true,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              for (final filtro in _filtros)
                ChoiceChip(
                  label: Text(switch (filtro) {
                    _porReponer => '$filtro · ${alertas.length}',
                    _sinStock => '$filtro · $sinStock',
                    _sinPrecio => '$filtro · $sinPrecio',
                    _precioBajo => '$filtro · $precioBajo',
                    _ => filtro,
                  }),
                  // Elegido lleva el visto, como los demás: el chip
                  // dibuja el visto encima del ícono y queda una mancha.
                  avatar: _filtroEstado == filtro
                      ? null
                      : switch (filtro) {
                          _porReponer => const Icon(
                            Icons.warning_amber_rounded,
                            size: 16,
                            color: Tokens.salio,
                          ),
                          _sinStock => const Icon(
                            Icons.remove_shopping_cart_outlined,
                            size: 16,
                            color: Tokens.salio,
                          ),
                          _sinPrecio => const Icon(
                            Icons.sell_outlined,
                            size: 16,
                            color: Tokens.salio,
                          ),
                          _precioBajo => const Icon(
                            Icons.trending_down_rounded,
                            size: 16,
                            color: _ambar,
                          ),
                          _ => null,
                        },
                  selected: _filtroEstado == filtro,
                  onSelected: (_) => setState(() => _filtroEstado = filtro),
                ),
            ],
          ),
        ],
      ),
    );
    final vacio = _VacioProductos(hayProductos: estado.productos.isNotEmpty);

    // En el celular la cabecera ocupa casi toda la pantalla: ahí se
    // desliza junto con la lista en vez de quedarse fija encima.
    if (!escritorio) {
      return CustomScrollView(
        slivers: [
          SliverToBoxAdapter(child: cabecera),
          const SliverToBoxAdapter(
            child: Divider(height: 1, color: Tokens.borde),
          ),
          if (productos.isEmpty)
            SliverFillRemaining(hasScrollBody: false, child: vacio)
          else
            _ListaProductos(
              productos: productos,
              estado: estado,
              onEditar: _editar,
              onInventario: _inventarioInicial,
              onCambiarEstado: _cambiarEstado,
            ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        cabecera,
        const Divider(height: 1, color: Tokens.borde),
        Expanded(
          child: productos.isEmpty
              ? vacio
              : _TablaProductos(
                  productos: productos,
                  estado: estado,
                  onEditar: _editar,
                  onInventario: _inventarioInicial,
                  onCambiarEstado: _cambiarEstado,
                ),
        ),
      ],
    );
  }
}

/// El tono de «Precio bajo»: avisa sin ser un error.
const _ambar = Color(0xFFB7791F);

class _ResumenInventario extends StatelessWidget {
  const _ResumenInventario({
    required this.valorCentavos,
    required this.productos,
    required this.porReponer,
    required this.sinPrecio,
  });

  final int valorCentavos;
  final int productos;
  final int porReponer;
  final int sinPrecio;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, medidas) {
        final compacto = medidas.maxWidth < 560;
        final elementos = [
          _DatoResumen(
            titulo: 'Valor total del inventario',
            valor: Formato.soles(valorCentavos / 100),
            icono: Icons.account_balance_wallet_outlined,
          ),
          _DatoResumen(
            titulo: 'Productos',
            valor: '$productos',
            icono: Icons.inventory_2_outlined,
          ),
          _DatoResumen(
            titulo: 'Por reponer',
            valor: '$porReponer',
            icono: Icons.warning_amber_rounded,
            advertencia: porReponer > 0,
          ),
          _DatoResumen(
            titulo: 'Sin precio',
            valor: '$sinPrecio',
            icono: Icons.sell_outlined,
            advertencia: sinPrecio > 0,
          ),
        ];
        return compacto
            ? Column(
                children: [
                  for (var i = 0; i < elementos.length; i++) ...[
                    if (i > 0) const SizedBox(height: 8),
                    elementos[i],
                  ],
                ],
              )
            : Row(
                children: [
                  for (var i = 0; i < elementos.length; i++) ...[
                    if (i > 0) const SizedBox(width: 9),
                    Expanded(child: elementos[i]),
                  ],
                ],
              );
      },
    );
  }
}

class _DatoResumen extends StatelessWidget {
  const _DatoResumen({
    required this.titulo,
    required this.valor,
    required this.icono,
    this.advertencia = false,
  });

  final String titulo;
  final String valor;
  final IconData icono;
  final bool advertencia;

  @override
  Widget build(BuildContext context) {
    final color = advertencia ? Tokens.salio : Tokens.marcaOscura;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        color: Tokens.superficie,
        borderRadius: BorderRadius.circular(Tokens.radio),
        border: Border.all(color: Tokens.borde),
      ),
      child: Row(
        children: [
          Icon(icono, size: 19, color: color),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  titulo,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: Tokens.texto2),
                ),
                const SizedBox(height: 2),
                Text(
                  valor,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: Tokens.texto,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// La tabla del escritorio. Es una lista perezosa: con 10,000 productos
/// dibuja sólo las filas que se ven, no las 10,000.
class _TablaProductos extends StatefulWidget {
  const _TablaProductos({
    required this.productos,
    required this.estado,
    required this.onEditar,
    required this.onInventario,
    required this.onCambiarEstado,
  });

  final List<Mercaderia> productos;
  final EstadoCaja estado;
  final ValueChanged<Mercaderia> onEditar;
  final ValueChanged<Mercaderia> onInventario;
  final ValueChanged<Mercaderia> onCambiarEstado;

  /// Código, producto, unidad, stock, costo promedio, precio de venta,
  /// valor, estado y acciones. El producto se queda con el ancho que sobre.
  static const anchos = <double>[88, 190, 64, 96, 120, 116, 120, 92, 52];
  static final minimo = anchos.fold<double>(0, (t, a) => t + a);
  static const alto = 52.0;
  static const margen = 12.0;

  @override
  State<_TablaProductos> createState() => _TablaProductosState();
}

class _TablaProductosState extends State<_TablaProductos> {
  final _vertical = ScrollController();
  final _horizontal = ScrollController();

  @override
  void dispose() {
    _vertical.dispose();
    _horizontal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, medidas) {
        final disponible = medidas.maxWidth - _TablaProductos.margen * 2;
        final cabe = disponible >= _TablaProductos.minimo;
        final ancho = cabe ? disponible : _TablaProductos.minimo;
        final anchos = [..._TablaProductos.anchos];
        anchos[1] += ancho - _TablaProductos.minimo;
        final kardex = widget.estado.kardex;
        final tabla = SizedBox(
          width: ancho,
          child: Column(
            children: [
              _CabeceraProductos(anchos: anchos),
              Expanded(
                child: Scrollbar(
                  controller: _vertical,
                  thumbVisibility: true,
                  child: ListView.builder(
                    controller: _vertical,
                    padding: const EdgeInsets.only(bottom: 20),
                    itemExtent: _TablaProductos.alto,
                    itemCount: widget.productos.length,
                    itemBuilder: (context, i) {
                      final producto = widget.productos[i];
                      return _FilaProducto(
                        producto: producto,
                        saldo: kardex.saldo(producto.id),
                        porReponer: widget.estado.porReponer(producto.id),
                        precioBajo: widget.estado.tienePrecioBajo(producto.id),
                        anchos: anchos,
                        tieneMovimientos: widget.estado.tieneMovimientosAlmacen(
                          producto.id,
                        ),
                        onEditar: () => widget.onEditar(producto),
                        onInventario: () => widget.onInventario(producto),
                        onCambiarEstado: () => widget.onCambiarEstado(producto),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        );
        return Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: _TablaProductos.margen,
          ),
          child: cabe
              ? tabla
              : Scrollbar(
                  controller: _horizontal,
                  child: SingleChildScrollView(
                    controller: _horizontal,
                    scrollDirection: Axis.horizontal,
                    child: tabla,
                  ),
                ),
        );
      },
    );
  }
}

class _CabeceraProductos extends StatelessWidget {
  const _CabeceraProductos({required this.anchos});

  final List<double> anchos;

  static const _titulos = [
    'Código',
    'Producto',
    'Unidad',
    'Stock',
    'Costo promedio',
    'Precio venta',
    'Valor',
    'Estado',
    '',
  ];
  static const _derecha = {3, 4, 5, 6};

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 42,
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: Tokens.bordeFuerte)),
      ),
      child: Row(
        children: [
          for (var i = 0; i < _titulos.length; i++)
            _Celda(
              ancho: anchos[i],
              derecha: _derecha.contains(i),
              child: Text(
                _titulos[i],
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Tokens.texto2,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _FilaProducto extends StatelessWidget {
  const _FilaProducto({
    required this.producto,
    required this.saldo,
    required this.porReponer,
    required this.precioBajo,
    required this.anchos,
    required this.tieneMovimientos,
    required this.onEditar,
    required this.onInventario,
    required this.onCambiarEstado,
  });

  final Mercaderia producto;
  final SaldoAlmacen saldo;
  final bool porReponer;
  final bool precioBajo;
  final List<double> anchos;
  final bool tieneMovimientos;
  final VoidCallback onEditar;
  final VoidCallback onInventario;
  final VoidCallback onCambiarEstado;

  static const _numeros = TextStyle(
    fontSize: 13,
    color: Tokens.texto,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  @override
  Widget build(BuildContext context) {
    final bajo = porReponer;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onEditar,
        child: Container(
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: Tokens.borde)),
          ),
          child: Row(
            children: [
              _Celda(
                ancho: anchos[0],
                child: Text(
                  producto.codigo,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Tokens.texto2,
                  ),
                ),
              ),
              _Celda(
                ancho: anchos[1],
                child: Text(
                  producto.nombre,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: Tokens.texto,
                  ),
                ),
              ),
              _Celda(
                ancho: anchos[2],
                child: Text(
                  producto.abreviaturaUnidad,
                  style: const TextStyle(fontSize: 12.5, color: Tokens.texto2),
                ),
              ),
              _Celda(
                ancho: anchos[3],
                derecha: true,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (bajo) ...[
                      const Icon(
                        Icons.warning_amber_rounded,
                        size: 15,
                        color: Tokens.salio,
                      ),
                      const SizedBox(width: 4),
                    ],
                    Flexible(
                      child: Text(
                        Cantidad.texto(saldo.cantidad),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _numeros.copyWith(
                          color: bajo ? Tokens.salio : Tokens.texto,
                          fontWeight: bajo ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              _Celda(
                ancho: anchos[4],
                derecha: true,
                child: Text(
                  Formato.soles(saldo.costoUnitario),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _numeros,
                ),
              ),
              _Celda(
                ancho: anchos[5],
                derecha: true,
                child: _PrecioProducto(
                  precio: producto.precioVenta,
                  bajo: precioBajo,
                ),
              ),
              _Celda(
                ancho: anchos[6],
                derecha: true,
                child: Text(
                  Formato.soles(saldo.costo / 100),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _numeros.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              _Celda(
                ancho: anchos[7],
                child: _EstadoProducto(activo: producto.activo),
              ),
              SizedBox(
                width: anchos[8],
                child: _AccionesProducto(
                  producto: producto,
                  tieneMovimientos: tieneMovimientos,
                  onEditar: onEditar,
                  onInventario: onInventario,
                  onCambiarEstado: onCambiarEstado,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// El precio de venta en la tabla: con su aviso si ya no cubre el costo,
/// o «Falta precio» si todavía no tiene.
class _PrecioProducto extends StatelessWidget {
  const _PrecioProducto({required this.precio, required this.bajo});

  final int? precio;
  final bool bajo;

  @override
  Widget build(BuildContext context) {
    final precio = this.precio;
    if (precio == null) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: Tokens.salioSuave,
          borderRadius: BorderRadius.circular(20),
        ),
        child: const Text(
          'Falta precio',
          maxLines: 1,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            color: Tokens.salio,
          ),
        ),
      );
    }
    final texto = Text(
      Formato.soles(precio / 100),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: 13,
        color: bajo ? _ambar : Tokens.texto,
        fontWeight: bajo ? FontWeight.w700 : FontWeight.w500,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    if (!bajo) return texto;
    return Tooltip(
      message: 'Ya no cubre el costo promedio más el IGV',
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.trending_down_rounded, size: 15, color: _ambar),
          const SizedBox(width: 4),
          Flexible(child: texto),
        ],
      ),
    );
  }
}

class _Celda extends StatelessWidget {
  const _Celda({
    required this.ancho,
    required this.child,
    this.derecha = false,
  });

  final double ancho;
  final Widget child;
  final bool derecha;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: ancho,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Align(
          alignment: derecha ? Alignment.centerRight : Alignment.centerLeft,
          child: child,
        ),
      ),
    );
  }
}

/// Las tarjetas del celular. Es un sliver: se desliza junto con la
/// cabecera de la sección y sólo arma las tarjetas que se ven.
class _ListaProductos extends StatelessWidget {
  const _ListaProductos({
    required this.productos,
    required this.estado,
    required this.onEditar,
    required this.onInventario,
    required this.onCambiarEstado,
  });

  final List<Mercaderia> productos;
  final EstadoCaja estado;
  final ValueChanged<Mercaderia> onEditar;
  final ValueChanged<Mercaderia> onInventario;
  final ValueChanged<Mercaderia> onCambiarEstado;

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
      sliver: SliverList.separated(
        itemCount: productos.length,
        separatorBuilder: (_, _) => const SizedBox(height: 9),
        itemBuilder: (context, i) {
          final producto = productos[i];
          final saldo = estado.kardex.saldo(producto.id);
          final bajo = estado.porReponer(producto.id);
          final precioBajo = estado.tienePrecioBajo(producto.id);
          final precio = producto.precioVenta;
          final tieneMovimientos = estado.tieneMovimientosAlmacen(producto.id);
          return Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Tokens.superficie,
              borderRadius: BorderRadius.circular(Tokens.radioGrande),
              border: Border.all(color: Tokens.borde),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            producto.nombre,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: Tokens.texto,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '${producto.codigo} · ${producto.abreviaturaUnidad}',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: Tokens.texto2,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _EstadoProducto(activo: producto.activo),
                    _AccionesProducto(
                      producto: producto,
                      tieneMovimientos: tieneMovimientos,
                      onEditar: () => onEditar(producto),
                      onInventario: () => onInventario(producto),
                      onCambiarEstado: () => onCambiarEstado(producto),
                    ),
                  ],
                ),
                const Divider(height: 20, color: Tokens.borde),
                Wrap(
                  spacing: 18,
                  runSpacing: 10,
                  children: [
                    _DatoProducto(
                      titulo: 'Stock',
                      valor:
                          '${Cantidad.texto(saldo.cantidad)} ${producto.abreviaturaUnidad}',
                      advertencia: bajo,
                    ),
                    _DatoProducto(
                      titulo: 'Costo promedio',
                      valor: Formato.soles(saldo.costoUnitario),
                    ),
                    _DatoProducto(
                      titulo: precioBajo
                          ? 'Precio venta · no cubre el costo'
                          : 'Precio venta',
                      valor: precio == null
                          ? 'Falta precio'
                          : Formato.soles(precio / 100),
                      advertencia: precio == null || precioBajo,
                    ),
                    _DatoProducto(
                      titulo: 'Valor',
                      valor: Formato.soles(saldo.costo / 100),
                    ),
                  ],
                ),
                if (context
                    .read<EstadoCaja>()
                    .permisos
                    .cargaInventarioInicial) ...[
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => onInventario(producto),
                      icon: Icon(
                        tieneMovimientos
                            ? Icons.edit_note_rounded
                            : Icons.playlist_add_rounded,
                        size: 18,
                      ),
                      label: Text(
                        tieneMovimientos
                            ? 'Corregir inventario'
                            : 'Inventario inicial',
                      ),
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _DatoProducto extends StatelessWidget {
  const _DatoProducto({
    required this.titulo,
    required this.valor,
    this.advertencia = false,
  });

  final String titulo;
  final String valor;
  final bool advertencia;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 142,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            titulo,
            style: const TextStyle(fontSize: 11, color: Tokens.texto2),
          ),
          const SizedBox(height: 2),
          Text(
            valor,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: advertencia ? Tokens.salio : Tokens.texto,
            ),
          ),
        ],
      ),
    );
  }
}

class _EstadoProducto extends StatelessWidget {
  const _EstadoProducto({required this.activo});

  final bool activo;

  @override
  Widget build(BuildContext context) {
    final color = activo ? Tokens.entro : Tokens.texto2;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        activo ? 'Activo' : 'Inactivo',
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

class _AccionesProducto extends StatelessWidget {
  const _AccionesProducto({
    required this.producto,
    required this.tieneMovimientos,
    required this.onEditar,
    required this.onInventario,
    required this.onCambiarEstado,
  });

  final Mercaderia producto;
  final bool tieneMovimientos;
  final VoidCallback onEditar;
  final VoidCallback onInventario;
  final VoidCallback onCambiarEstado;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      tooltip: 'Acciones del producto',
      onSelected: (accion) {
        switch (accion) {
          case 'editar':
            onEditar();
            break;
          case 'inventario':
            onInventario();
            break;
          case 'estado':
            onCambiarEstado();
            break;
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'editar', child: Text('Editar producto')),
        if (context.read<EstadoCaja>().permisos.cargaInventarioInicial)
          PopupMenuItem(
            value: 'inventario',
            child: Text(
              tieneMovimientos ? 'Corregir inventario' : 'Inventario inicial',
            ),
          ),
        PopupMenuItem(
          value: 'estado',
          child: Text(producto.activo ? 'Desactivar' : 'Activar'),
        ),
      ],
      child: const Padding(
        padding: EdgeInsets.all(8),
        child: Icon(Icons.more_vert_rounded, color: Tokens.texto2),
      ),
    );
  }
}

class _VacioProductos extends StatelessWidget {
  const _VacioProductos({required this.hayProductos});

  final bool hayProductos;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.inventory_2_outlined,
              size: 42,
              color: Tokens.texto2,
            ),
            const SizedBox(height: 12),
            Text(
              hayProductos
                  ? 'No hay productos con ese filtro'
                  : 'Tu catálogo está vacío',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
                color: Tokens.texto,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              hayProductos ? 'Prueba otra búsqueda o cambia el estado.' : 'Crea el primer producto o importa tu catálogo desde Excel.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12.5, color: Tokens.texto2),
            ),
          ],
        ),
      ),
    );
  }
}
