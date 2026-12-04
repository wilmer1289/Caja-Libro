import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/busqueda.dart';
import '../../core/formato.dart';
import '../../core/tema.dart';
import '../../dominio/almacen.dart';
import '../../dominio/boleta.dart';
import '../../dominio/carrito.dart';
import '../../dominio/enums.dart';
import '../../dominio/mercaderia.dart';
import '../../dominio/movimiento.dart';
import '../../estado/estado_caja.dart';
import '../historial/acciones_movimiento.dart';
import '../inventario/inventario_ventana.dart';
import '../registro/registro_hoja.dart';
import 'atender_dialogos.dart';

/// «Atender»: la pantalla del mostrador.
///
/// Se ven los productos con su precio (el que paga el cliente, con IGV) y
/// cuánto hay. Un toque suma uno a lo que lleva el cliente y el total se
/// calcula solo; «Cobrar» abre el cobro con ese total, sin escribir montos.
/// Un producto sin precio no se puede vender: se le pone uno antes.
class AtenderPagina extends StatefulWidget {
  const AtenderPagina({super.key, this.onAbrirCaja, this.original});

  /// Lleva a abrir la caja cuando se quiere cobrar en efectivo con la caja
  /// cerrada. Cierra «Atender» antes de ir.
  final VoidCallback? onAbrirCaja;

  /// La venta que se corrige. Lo que llevaba el cliente vuelve a la cuenta
  /// y, al cobrar, esa venta queda anulada y esta toma su lugar.
  final Movimiento? original;

  /// Al corregir, devuelve la venta que reemplaza a la original.
  static Future<Movimiento?> abrir(
    BuildContext context, {
    VoidCallback? onAbrirCaja,
    Movimiento? original,
  }) {
    return Navigator.of(context).push<Movimiento>(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: Tokens.superficie,
          body: SafeArea(
            bottom: false,
            child: AtenderPagina(onAbrirCaja: onAbrirCaja, original: original),
          ),
        ),
      ),
    );
  }

  /// Desde este ancho, lo que lleva el cliente va a la derecha del catálogo;
  /// más angosto, abajo en una barra.
  static const anchoDosColumnas = 900.0;

  @override
  State<AtenderPagina> createState() => _AtenderPaginaState();
}

class _AtenderPaginaState extends State<AtenderPagina> {
  final _buscar = TextEditingController();
  final _foco = FocusNode();
  final List<LineaCarrito> _lineas = [];
  final List<ServicioCarrito> _servicios = [];
  List<String> _palabras = const [];
  Timer? _espera;

  /// Las claves de búsqueda del catálogo, armadas una vez por catálogo.
  List<Mercaderia>? _catalogo;
  List<String> _claves = const [];

  /// Una venta de antes del inventario que se corrige: no guardó qué
  /// productos llevaba, así que la cuenta arranca vacía.
  bool _sinDetalle = false;

  bool get _vacia => _lineas.isEmpty && _servicios.isEmpty;

  int get _total => Carrito.total(_lineas) + Carrito.totalServicios(_servicios);

  @override
  void initState() {
    super.initState();
    final original = widget.original;
    if (original != null) {
      final estado = context.read<EstadoCaja>();
      final lineas = estado.lineasDe(original.id);
      _lineas.addAll(Carrito.desdeVenta(lineas, estado.producto));
      _servicios.addAll(
        Carrito.serviciosDeVenta(original, sinProductos: lineas.isEmpty),
      );
      _sinDetalle = _vacia;
    }
  }

  /// Cuánto se puede vender de un producto. Al corregir, cuenta también lo
  /// que llevaba la venta original: vuelve al almacén al anularla.
  int _hay(EstadoCaja estado, String id) {
    final original = widget.original;
    if (original == null) return estado.kardex.saldo(id).cantidad;
    return estado.stockDisponible(
      id,
      fecha: original.fecha,
      excluirId: original.id,
    );
  }

  @override
  void dispose() {
    _espera?.cancel();
    _buscar.dispose();
    _foco.dispose();
    super.dispose();
  }

  void _alEscribir(String texto) {
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 150), () {
      if (mounted) setState(() => _palabras = palabrasDe(texto));
    });
  }

  void _limpiarBusqueda() {
    _espera?.cancel();
    _buscar.clear();
    setState(() => _palabras = const []);
  }

  List<Mercaderia> _visibles(EstadoCaja estado) {
    final productos = estado.productosActivos;
    if (!identical(_catalogo, productos)) {
      _catalogo = productos;
      _claves = [
        for (final p in productos) paraBuscar('${p.codigo} ${p.nombre}'),
      ];
    }
    if (_palabras.isEmpty) return productos;
    return [
      for (var i = 0; i < productos.length; i++)
        if (coincide(_claves[i], _palabras)) productos[i],
    ];
  }

  int _enCuenta(String id) {
    for (final l in _lineas) {
      if (l.producto.id == id) return l.cantidad;
    }
    return 0;
  }

  void _avisar(String texto) => _mostrar(Text(texto));

  /// El ancho de lo que lleva el cliente, a la derecha del catálogo.
  static double _anchoCuenta(double ancho) => ancho >= 1200 ? 400 : 360;

  /// Los avisos flotan sobre el catálogo: abajo están «Cobrar» y la barra
  /// del celular, y el siguiente cliente no puede esperar a que se vayan.
  void _mostrar(Widget contenido, {SnackBarAction? accion}) {
    final ancho = MediaQuery.sizeOf(context).width;
    final dosColumnas = ancho >= AtenderPagina.anchoDosColumnas;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: contenido,
          action: accion,
          behavior: SnackBarBehavior.floating,
          margin: dosColumnas
              ? EdgeInsets.fromLTRB(24, 0, _anchoCuenta(ancho) + 24, 20)
              : const EdgeInsets.fromLTRB(16, 0, 16, 96),
        ),
      );
  }

  /// Suma una unidad del producto. Si ya no alcanza el stock, avisa; en
  /// kilos o litros, el último pedazo que queda también se puede llevar.
  Future<void> _agregar(Mercaderia producto) async {
    if (!producto.tienePrecio) {
      // El precio lo pone sólo el administrador; el cajero le avisa.
      if (!context.read<EstadoCaja>().permisos.ponePrecio) {
        _avisar('Falta precio, avisa al administrador.');
        return;
      }
      await _ponerPrecio(producto);
      return;
    }
    final hay = _hay(context.read<EstadoCaja>(), producto.id);
    final i = _lineas.indexWhere((l) => l.producto.id == producto.id);
    final actual = i < 0 ? 0 : _lineas[i].cantidad;
    var nueva = actual + Cantidad.escala;
    if (nueva > hay) {
      if (!producto.cantidadesEnteras && hay > actual) {
        nueva = hay;
      } else {
        _avisar(
          hay <= 0
              ? '${producto.nombre} está sin stock.'
              : 'Sólo hay ${Cantidad.texto(hay)} '
                    '${producto.abreviaturaUnidad} de ${producto.nombre}.',
        );
        return;
      }
    }
    setState(() {
      if (i < 0) {
        _lineas.add(
          LineaCarrito(
            producto: producto,
            cantidad: nueva,
            precio: producto.precioVenta!,
          ),
        );
      } else {
        _lineas[i] = _lineas[i].copiarCon(cantidad: nueva);
      }
    });
    unawaited(HapticFeedback.selectionClick());
  }

  void _restar(int i) {
    final linea = _lineas[i];
    final nueva = linea.cantidad - Cantidad.escala;
    setState(() {
      if (nueva <= 0) {
        _lineas.removeAt(i);
      } else {
        final descuento =
            linea.descuento < linea.copiarCon(cantidad: nueva).bruto
            ? linea.descuento
            : 0;
        _lineas[i] = linea.copiarCon(cantidad: nueva, descuento: descuento);
      }
    });
  }

  void _sumar(int i) => _agregar(_lineas[i].producto);

  void _quitar(int i) => setState(() => _lineas.removeAt(i));

  Future<void> _vaciar() async {
    final seguro = await showDialog<bool>(
      context: context,
      builder: (contexto) => AlertDialog(
        title: const Text('¿Vaciar la venta?'),
        content: const Text(
          'Se quitan todos los productos y servicios de esta venta.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(contexto).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(contexto).pop(true),
            child: const Text('Vaciar'),
          ),
        ],
      ),
    );
    if (seguro == true && mounted) setState(_vaciarCuenta);
  }

  void _vaciarCuenta() {
    _lineas.clear();
    _servicios.clear();
  }

  Future<void> _editar(int i) async {
    final linea = _lineas[i];
    final editada = await EditarLineaDialogo.abrir(
      context,
      linea: linea,
      stock: _hay(context.read<EstadoCaja>(), linea.producto.id),
    );
    if (editada == null || !mounted) return;
    setState(() {
      final j = _lineas.indexWhere((l) => l.producto.id == linea.producto.id);
      if (j < 0) return;
      if (editada.cantidad <= 0) {
        _lineas.removeAt(j);
      } else {
        _lineas[j] = editada;
      }
    });
  }

  /// Sin precio no se vende: se le pone uno aquí mismo y entra a la venta.
  Future<void> _ponerPrecio(Mercaderia producto) async {
    final estado = context.read<EstadoCaja>();
    final precio = await PonerPrecioDialogo.abrir(context, producto: producto);
    if (precio == null || !mounted) return;
    try {
      final conPrecio = await estado.cambiarPrecio(producto.id, precio);
      if (mounted) await _agregar(conPrecio);
    } on ArgumentError catch (e) {
      _avisar('${e.message}');
    }
  }

  Future<void> _cobrar() async {
    final problema = Carrito.problema(_lineas, servicios: _servicios);
    if (problema != null) {
      _avisar(problema);
      return;
    }
    await _abrirCobro(
      Cobro(
        lineas: List.unmodifiable(_lineas),
        servicios: List.unmodifiable(_servicios),
      ),
    );
  }

  /// Un delivery, una instalación: va en la misma venta que los productos.
  Future<void> _agregarServicio() async {
    final servicio = await ServicioDialogo.abrir(context);
    if (servicio == null || !mounted) return;
    setState(() => _servicios.add(servicio));
  }

  Future<void> _editarServicio(int j) async {
    final cambiado = await ServicioDialogo.abrir(
      context,
      inicial: _servicios[j],
    );
    if (cambiado == null || !mounted || j >= _servicios.length) return;
    setState(() => _servicios[j] = cambiado);
  }

  void _quitarServicio(int j) => setState(() => _servicios.removeAt(j));

  Future<void> _abrirCobro(Cobro cobro) async {
    final estado = context.read<EstadoCaja>();
    final guardado = await RegistroHoja.abrir(
      context,
      Tipo.entro,
      cobro: cobro,
      original: widget.original,
      onAbrirCaja: widget.onAbrirCaja == null ? null : _irAAbrirCaja,
    );
    if (guardado == null || !mounted) return;
    // Al corregir, «Atender» se cierra: la venta nueva ya reemplazó a la
    // original y el aviso lo da «Cobrar».
    if (widget.original != null) {
      Navigator.of(context).pop(guardado);
      return;
    }
    setState(_vaciarCuenta);
    unawaited(HapticFeedback.mediumImpact());
    _mostrar(
      Row(
        children: [
          const Icon(
            Icons.check_circle_rounded,
            color: Tokens.entroVivo,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(_confirmacion(estado, guardado))),
        ],
      ),
      accion: SnackBarAction(
        label: 'Ver',
        onPressed: () => AccionesMovimiento.abrir(context, guardado),
      ),
    );
  }

  static String _confirmacion(EstadoCaja estado, Movimiento m) {
    final monto = Formato.soles(m.centavos / 100);
    final cobrado = m.esFiado
        ? 'Fiado a ${m.clienteFiado} $monto'
        : 'Cobrado $monto';
    if (m.sinComprobante) return '$cobrado · sin comprobante';
    final b = Boleta(negocio: estado.negocio, movimiento: m);
    if (!b.numerado) return cobrado;
    return '$cobrado · ${b.esFactura ? 'Factura' : 'Boleta'} ${b.numero}';
  }

  /// «Cobrar» ya se cerró solo; aquí se cierra «Atender» y se va a la caja.
  void _irAAbrirCaja() {
    Navigator.of(context).pop();
    widget.onAbrirCaja?.call();
  }

  /// Con un lector de códigos, el código llega escrito y con Enter: si deja
  /// un solo producto, entra a la venta y el buscador queda listo.
  void _alEnviar(EstadoCaja estado) {
    _espera?.cancel();
    final palabras = palabrasDe(_buscar.text);
    setState(() => _palabras = palabras);
    if (palabras.isEmpty) return;
    final visibles = _visibles(estado);
    final exacto = visibles
        .where((p) => paraBuscar(p.codigo) == paraBuscar(_buscar.text))
        .toList();
    final elegido = exacto.length == 1
        ? exacto.single
        : visibles.length == 1
        ? visibles.single
        : null;
    if (elegido == null) return;
    _agregar(elegido);
    _limpiarBusqueda();
    _foco.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final estado = context.watch<EstadoCaja>();
    final visibles = _visibles(estado);
    final ancho = MediaQuery.sizeOf(context).width;
    final dosColumnas = ancho >= AtenderPagina.anchoDosColumnas;
    final total = _total;

    final catalogo = _Catalogo(
      productos: visibles,
      hayProductos: estado.productos.isNotEmpty,
      buscando: _palabras.isNotEmpty,
      buscar: _buscar,
      foco: _foco,
      autofoco: dosColumnas,
      stock: (id) => _hay(estado, id),
      enCuenta: _enCuenta,
      onEscribir: _alEscribir,
      onEnviar: () => _alEnviar(estado),
      onLimpiar: _limpiarBusqueda,
      onTocar: _agregar,
    );

    final cuenta = _Cuenta(
      lineas: _lineas,
      servicios: _servicios,
      total: total,
      onSumar: _sumar,
      onRestar: _restar,
      onQuitar: _quitar,
      onEditar: _editar,
      onEditarServicio: _editarServicio,
      onQuitarServicio: _quitarServicio,
      onVaciar: _vaciar,
      onCobrar: _cobrar,
      corrigiendo: widget.original != null,
    );

    return Material(
      color: Tokens.fondo,
      child: Column(
        children: [
          _Cabecera(
            compacta: ancho < 600,
            onVolver: () => Navigator.of(context).pop(),
            onServicio: _agregarServicio,
            original: widget.original,
          ),
          if (widget.original case final original?)
            _AvisoCorreccion(original: original, sinDetalle: _sinDetalle),
          Expanded(
            child: dosColumnas
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(child: catalogo),
                      SizedBox(width: _anchoCuenta(ancho), child: cuenta),
                    ],
                  )
                : Column(
                    children: [
                      Expanded(child: catalogo),
                      if (!_vacia)
                        _BarraCuenta(
                          resumen: Carrito.resumen(
                            _lineas.length,
                            _servicios.length,
                          ),
                          total: total,
                          onVer: () => _verCuenta(),
                          onCobrar: _cobrar,
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  /// En el celular, lo que lleva el cliente sube en una hoja para revisarlo.
  Future<void> _verCuenta() {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Tokens.superficie,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (contexto) => StatefulBuilder(
        builder: (contexto, refrescar) {
          void y(VoidCallback accion) {
            accion();
            refrescar(() {});
            if (_vacia) Navigator.of(contexto).pop();
          }

          return ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(contexto).height * .85,
            ),
            child: _Cuenta(
              lineas: _lineas,
              servicios: _servicios,
              total: _total,
              enHoja: true,
              corrigiendo: widget.original != null,
              onSumar: (i) async {
                await _agregar(_lineas[i].producto);
                refrescar(() {});
              },
              onRestar: (i) => y(() => _restar(i)),
              onQuitar: (i) => y(() => _quitar(i)),
              onEditar: (i) async {
                await _editar(i);
                refrescar(() {});
                if (_vacia && contexto.mounted) {
                  Navigator.of(contexto).pop();
                }
              },
              onEditarServicio: (j) async {
                await _editarServicio(j);
                refrescar(() {});
              },
              onQuitarServicio: (j) => y(() => _quitarServicio(j)),
              onVaciar: () async {
                await _vaciar();
                if (_vacia && contexto.mounted) {
                  Navigator.of(contexto).pop();
                }
              },
              onCobrar: () {
                Navigator.of(contexto).pop();
                _cobrar();
              },
            ),
          );
        },
      ),
    );
  }
}

/// Blanca con la línea verde abajo, como el Inventario con la suya naranja:
/// se nota que se cambió de lugar y que aquí entra plata.
class _Cabecera extends StatelessWidget {
  const _Cabecera({
    required this.compacta,
    required this.onVolver,
    required this.onServicio,
    this.original,
  });

  final bool compacta;
  final VoidCallback onVolver;
  final VoidCallback onServicio;

  /// La venta que se corrige, si es una corrección.
  final Movimiento? original;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 18, 12),
      decoration: const BoxDecoration(
        color: Tokens.superficie,
        border: Border(bottom: BorderSide(color: Tokens.entro, width: 2)),
      ),
      child: Row(
        children: [
          OutlinedButton.icon(
            onPressed: onVolver,
            icon: const Icon(Icons.chevron_left_rounded, size: 20),
            label: const Text('Mi Caja'),
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 42)),
          ),
          const SizedBox(width: 14),
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: Tokens.entro,
              borderRadius: BorderRadius.circular(11),
            ),
            child: const Icon(
              Icons.point_of_sale_rounded,
              color: Colors.white,
              size: 21,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              original == null
                  ? 'Atender'
                  : 'Corregir la venta N° ${original!.numero}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: Tokens.texto,
              ),
            ),
          ),
          const SizedBox(width: 8),
          if (compacta)
            IconButton(
              tooltip: 'Agregar un servicio',
              onPressed: onServicio,
              icon: const Icon(Icons.handyman_outlined),
              color: Tokens.texto,
            )
          else
            OutlinedButton.icon(
              onPressed: onServicio,
              icon: const Icon(Icons.handyman_outlined, size: 17),
              label: const Text('Agregar servicio'),
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 42)),
            ),
        ],
      ),
    );
  }
}

/// El buscador y los productos, en fichas que se tocan.
class _Catalogo extends StatelessWidget {
  const _Catalogo({
    required this.productos,
    required this.hayProductos,
    required this.buscando,
    required this.buscar,
    required this.foco,
    required this.autofoco,
    required this.stock,
    required this.enCuenta,
    required this.onEscribir,
    required this.onEnviar,
    required this.onLimpiar,
    required this.onTocar,
  });

  final List<Mercaderia> productos;
  final bool hayProductos;
  final bool buscando;
  final TextEditingController buscar;
  final FocusNode foco;
  final bool autofoco;
  final int Function(String id) stock;
  final int Function(String id) enCuenta;
  final ValueChanged<String> onEscribir;
  final VoidCallback onEnviar;
  final VoidCallback onLimpiar;
  final ValueChanged<Mercaderia> onTocar;

  @override
  Widget build(BuildContext context) {
    final buscador = Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: buscar,
        builder: (context, valor, _) => TextField(
          controller: buscar,
          focusNode: foco,
          autofocus: autofoco,
          onChanged: onEscribir,
          onSubmitted: (_) => onEnviar(),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'Buscar por nombre o código',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: valor.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Limpiar búsqueda',
                    onPressed: onLimpiar,
                    icon: const Icon(Icons.close_rounded),
                  ),
            isDense: true,
          ),
        ),
      ),
    );

    final veInventario = context.read<EstadoCaja>().permisos.veInventario;
    final Widget cuerpo;
    if (productos.isEmpty) {
      cuerpo = _Vacio(
        icono: buscando ? Icons.search_off_rounded : Icons.inventory_2_outlined,
        titulo: buscando
            ? 'No hay productos con ese nombre o código'
            : hayProductos
            ? 'Todos los productos están desactivados'
            : 'Todavía no hay productos',
        detalle: buscando
            ? 'Revisa lo que escribiste o busca por el código.'
            : !veInventario
            ? 'Avisa al administrador: los productos se agregan en '
                  'Inventario, con su precio, y aparecen aquí para atender.'
            : hayProductos
            ? 'Un producto desactivado no se vende. Actívalo en Inventario.'
            : 'Agrégalos en Inventario, con su precio de venta, y aparecen '
                  'aquí para atender.',
        accion: buscando || !veInventario
            ? null
            : (
                hayProductos ? 'Ir a Inventario' : 'Agregar productos',
                () => InventarioVentana.abrir(context),
              ),
      );
    } else {
      cuerpo = GridView.builder(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 220,
          mainAxisExtent: 128,
          crossAxisSpacing: 10,
          mainAxisSpacing: 10,
        ),
        itemCount: productos.length,
        itemBuilder: (context, i) {
          final p = productos[i];
          return _FichaProducto(
            producto: p,
            stock: stock(p.id),
            enCuenta: enCuenta(p.id),
            onTap: () => onTocar(p),
          );
        },
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        buscador,
        Expanded(child: cuerpo),
      ],
    );
  }
}

/// Un producto del catálogo: nombre, precio con IGV y cuánto hay. Con
/// borde verde y su número si ya está en la venta.
class _FichaProducto extends StatelessWidget {
  const _FichaProducto({
    required this.producto,
    required this.stock,
    required this.enCuenta,
    required this.onTap,
  });

  final Mercaderia producto;
  final int stock;
  final int enCuenta;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final precio = producto.precioVenta;
    final sinStock = stock <= 0;
    final enVenta = enCuenta > 0;
    final apagada = sinStock && precio != null;

    return Opacity(
      opacity: apagada ? .55 : 1,
      child: Material(
        color: Tokens.superficie,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: enVenta ? Tokens.entro : Tokens.borde,
                width: enVenta ? 1.6 : 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        producto.nombre,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.5,
                          height: 1.25,
                          fontWeight: FontWeight.w700,
                          color: Tokens.texto,
                        ),
                      ),
                    ),
                    if (enVenta) ...[
                      const SizedBox(width: 6),
                      Container(
                        constraints: const BoxConstraints(minWidth: 24),
                        height: 24,
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: Tokens.entro,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          Cantidad.texto(enCuenta),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const Spacer(),
                if (precio == null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: Tokens.salioSuave,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Text(
                      'Falta precio',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Tokens.salio,
                      ),
                    ),
                  )
                else
                  Text(
                    Formato.soles(precio / 100),
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.2,
                      color: Tokens.texto,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                const SizedBox(height: 3),
                Text(
                  sinStock
                      ? 'Sin stock · ${producto.codigo}'
                      : 'Hay ${Cantidad.texto(stock)} '
                            '${producto.abreviaturaUnidad} · ${producto.codigo}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: sinStock ? FontWeight.w700 : FontWeight.w500,
                    color: sinStock ? Tokens.salio : Tokens.texto2,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Lo que lleva el cliente, con el total y el botón para cobrar.
class _Cuenta extends StatelessWidget {
  const _Cuenta({
    required this.lineas,
    required this.servicios,
    required this.total,
    required this.onSumar,
    required this.onRestar,
    required this.onQuitar,
    required this.onEditar,
    required this.onEditarServicio,
    required this.onQuitarServicio,
    required this.onVaciar,
    required this.onCobrar,
    this.enHoja = false,
    this.corrigiendo = false,
  });

  final List<LineaCarrito> lineas;
  final List<ServicioCarrito> servicios;
  final int total;
  final ValueChanged<int> onSumar;
  final ValueChanged<int> onRestar;
  final ValueChanged<int> onQuitar;
  final ValueChanged<int> onEditar;
  final ValueChanged<int> onEditarServicio;
  final ValueChanged<int> onQuitarServicio;
  final VoidCallback onVaciar;
  final VoidCallback onCobrar;

  /// En la hoja del celular: sin borde a la izquierda y con su manija.
  final bool enHoja;

  /// Al corregir una venta, el botón dice que la reemplaza.
  final bool corrigiendo;

  @override
  Widget build(BuildContext context) {
    final vacia = lineas.isEmpty && servicios.isEmpty;
    final cuantos = lineas.length + servicios.length;
    return Container(
      decoration: BoxDecoration(
        color: Tokens.superficie,
        border: enHoja
            ? null
            : const Border(left: BorderSide(color: Tokens.borde)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: enHoja ? MainAxisSize.min : MainAxisSize.max,
        children: [
          if (enHoja)
            Center(
              child: Container(
                margin: const EdgeInsets.only(top: 10),
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: Tokens.bordeFuerte,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 8, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    vacia
                        ? 'Lo que lleva el cliente'
                        : 'Lo que lleva · $cuantos',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: Tokens.texto,
                    ),
                  ),
                ),
                if (!vacia)
                  TextButton(onPressed: onVaciar, child: const Text('Vaciar')),
              ],
            ),
          ),
          if (vacia)
            const Expanded(
              child: _Vacio(
                icono: Icons.touch_app_outlined,
                titulo: 'Toca un producto para sumarlo',
                detalle:
                    'Cada toque suma uno. El total se calcula solo, con el '
                    'IGV incluido.',
              ),
            )
          else
            Flexible(
              fit: enHoja ? FlexFit.loose : FlexFit.tight,
              child: ListView.separated(
                shrinkWrap: enHoja,
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                itemCount: cuantos,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, i) {
                  if (i >= lineas.length) {
                    final j = i - lineas.length;
                    return _FilaServicio(
                      servicio: servicios[j],
                      onEditar: () => onEditarServicio(j),
                      onQuitar: () => onQuitarServicio(j),
                    );
                  }
                  return _FilaCuenta(
                    linea: lineas[i],
                    onSumar: () => onSumar(i),
                    onRestar: () => onRestar(i),
                    onQuitar: () => onQuitar(i),
                    onEditar: () => onEditar(i),
                  );
                },
              ),
            ),
          Container(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: Tokens.borde)),
            ),
            child: SafeArea(
              top: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      const Expanded(
                        child: Text(
                          'Total',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: Tokens.texto2,
                          ),
                        ),
                      ),
                      Text(
                        Formato.soles(total / 100),
                        style: const TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.5,
                          color: Tokens.texto,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  const Text(
                    'Precios con IGV incluido',
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 11.5, color: Tokens.texto2),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: vacia ? null : onCobrar,
                    style: FilledButton.styleFrom(
                      backgroundColor: Tokens.entro,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(0, 54),
                      textStyle: const TextStyle(
                        fontFamily: Tokens.tipografia,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    icon: const Icon(Icons.point_of_sale_rounded, size: 20),
                    label: Text(
                      vacia
                          ? 'Cobrar'
                          : corrigiendo
                          ? 'Cobrar y reemplazar ${Formato.soles(total / 100)}'
                          : 'Cobrar ${Formato.soles(total / 100)}',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Un producto de la venta: con − y + para la cantidad; tocándolo se
/// cambia la cantidad exacta o se le hace un descuento.
class _FilaCuenta extends StatelessWidget {
  const _FilaCuenta({
    required this.linea,
    required this.onSumar,
    required this.onRestar,
    required this.onQuitar,
    required this.onEditar,
  });

  final LineaCarrito linea;
  final VoidCallback onSumar;
  final VoidCallback onRestar;
  final VoidCallback onQuitar;
  final VoidCallback onEditar;

  @override
  Widget build(BuildContext context) {
    final p = linea.producto;
    return Material(
      color: Tokens.fondo,
      borderRadius: BorderRadius.circular(Tokens.radio),
      child: InkWell(
        onTap: onEditar,
        borderRadius: BorderRadius.circular(Tokens.radio),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      p.nombre,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: Tokens.texto,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    Formato.soles(linea.total / 100),
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: Tokens.texto,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${Formato.soles(linea.precio / 100)} c/'
                      '${p.abreviaturaUnidad}'
                      '${linea.descuento > 0 ? ' · desc. ${Formato.soles(linea.descuento / 100)}' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Tokens.texto2,
                      ),
                    ),
                  ),
                  _BotonCantidad(
                    icono: linea.cantidad <= Cantidad.escala
                        ? Icons.delete_outline_rounded
                        : Icons.remove_rounded,
                    tooltip: linea.cantidad <= Cantidad.escala
                        ? 'Quitar'
                        : 'Uno menos',
                    onTap: linea.cantidad <= Cantidad.escala
                        ? onQuitar
                        : onRestar,
                  ),
                  SizedBox(
                    width: 46,
                    child: Text(
                      Cantidad.texto(linea.cantidad),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: Tokens.texto,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  _BotonCantidad(
                    icono: Icons.add_rounded,
                    tooltip: 'Uno más',
                    onTap: onSumar,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Un servicio de la venta: se toca para cambiarlo y se quita con el tacho.
class _FilaServicio extends StatelessWidget {
  const _FilaServicio({
    required this.servicio,
    required this.onEditar,
    required this.onQuitar,
  });

  final ServicioCarrito servicio;
  final VoidCallback onEditar;
  final VoidCallback onQuitar;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Tokens.fondo,
      borderRadius: BorderRadius.circular(Tokens.radio),
      child: InkWell(
        onTap: onEditar,
        borderRadius: BorderRadius.circular(Tokens.radio),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
          child: Row(
            children: [
              const Icon(
                Icons.handyman_outlined,
                size: 18,
                color: Tokens.texto2,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      servicio.descripcion,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: Tokens.texto,
                      ),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      'Servicio · no sale del almacén',
                      style: TextStyle(fontSize: 12, color: Tokens.texto2),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                Formato.soles(servicio.monto / 100),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: Tokens.texto,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 4),
              _BotonCantidad(
                icono: Icons.delete_outline_rounded,
                tooltip: 'Quitar',
                onTap: onQuitar,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Encima del catálogo, mientras se corrige una venta: qué se está
/// corrigiendo y qué pasa al cobrar.
class _AvisoCorreccion extends StatelessWidget {
  const _AvisoCorreccion({required this.original, required this.sinDetalle});

  final Movimiento original;
  final bool sinDetalle;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 10),
      color: Tokens.marcaSuave,
      child: Row(
        children: [
          const Icon(
            Icons.restart_alt_rounded,
            size: 18,
            color: Tokens.marcaOscura,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Venta N° ${original.numero} del '
              '${Formato.fecha(original.fecha)} por '
              '${Formato.soles(original.centavos / 100)}. Al cobrar, esa '
              'venta queda anulada y esta toma su lugar.'
              '${sinDetalle ? ' No guardó sus productos: agrega lo que llevó.' : ''}',
              style: const TextStyle(fontSize: 12.5, color: Tokens.texto),
            ),
          ),
        ],
      ),
    );
  }
}

class _BotonCantidad extends StatelessWidget {
  const _BotonCantidad({
    required this.icono,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icono;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      style: IconButton.styleFrom(
        backgroundColor: Tokens.superficie,
        side: const BorderSide(color: Tokens.bordeFuerte),
        fixedSize: const Size(38, 38),
        minimumSize: const Size(38, 38),
      ),
      icon: Icon(icono, size: 19, color: Tokens.texto),
    );
  }
}

/// En el celular: cuántos productos lleva, el total y los dos botones.
class _BarraCuenta extends StatelessWidget {
  const _BarraCuenta({
    required this.resumen,
    required this.total,
    required this.onVer,
    required this.onCobrar,
  });

  /// «3 productos», «1 producto y 1 servicio».
  final String resumen;
  final int total;
  final VoidCallback onVer;
  final VoidCallback onCobrar;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Tokens.superficie,
        border: Border(top: BorderSide(color: Tokens.borde)),
        boxShadow: Tokens.sombraFlotante,
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: onVer,
                  borderRadius: BorderRadius.circular(Tokens.radio),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '$resumen · ver',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: Tokens.entro,
                          ),
                        ),
                        Text(
                          Formato.soles(total / 100),
                          style: const TextStyle(
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                            color: Tokens.texto,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              FilledButton.icon(
                onPressed: onCobrar,
                style: FilledButton.styleFrom(
                  backgroundColor: Tokens.entro,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 52),
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                ),
                icon: const Icon(Icons.point_of_sale_rounded, size: 19),
                label: const Text('Cobrar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Vacio extends StatelessWidget {
  const _Vacio({
    required this.icono,
    required this.titulo,
    required this.detalle,
    this.accion,
  });

  final IconData icono;
  final String titulo;
  final String detalle;

  /// Un botón para salir del vacío: qué dice y qué hace.
  final (String, VoidCallback)? accion;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icono, size: 34, color: Tokens.texto2),
            const SizedBox(height: 10),
            Text(
              titulo,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: Tokens.texto,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              detalle,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: Tokens.texto2,
              ),
            ),
            if (accion case (final etiqueta, final alTocar)) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: alTocar,
                icon: const Icon(Icons.inventory_2_outlined, size: 18),
                label: Text(etiqueta),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
