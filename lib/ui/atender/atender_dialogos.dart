import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/formato.dart';
import '../../core/tema.dart';
import '../../dominio/almacen.dart';
import '../../dominio/carrito.dart';
import '../../dominio/igv.dart';
import '../../dominio/importe.dart';
import '../../dominio/mercaderia.dart';
import '../../dominio/precio.dart';
import '../../estado/estado_caja.dart';
import '../widgets/ayuda_precio.dart';

String _soles(int centavos) => Formato.soles(centavos / 100);

/// Para dejar escrito en un campo: «1600», «2.5», sin separador de miles.
String _cantidadEditable(int milesimas) =>
    Cantidad.texto(milesimas).replaceAll(',', '');

String _montoEditable(int centavos) => (centavos / 100).toStringAsFixed(2);

Future<T?> _mostrar<T>(BuildContext context, Widget dialogo) {
  return showDialog<T>(
    context: context,
    barrierColor: Tokens.cromo.withValues(alpha: 0.35),
    builder: (_) => dialogo,
  );
}

/// Cambia la cantidad exacta de un producto de la venta o le hace un
/// descuento. Devuelve la línea cambiada; con cantidad 0, se quita.
class EditarLineaDialogo extends StatefulWidget {
  const EditarLineaDialogo({
    super.key,
    required this.linea,
    required this.stock,
  });

  final LineaCarrito linea;

  /// Lo que hay en el almacén, en milésimas.
  final int stock;

  static Future<LineaCarrito?> abrir(
    BuildContext context, {
    required LineaCarrito linea,
    required int stock,
  }) => _mostrar(context, EditarLineaDialogo(linea: linea, stock: stock));

  @override
  State<EditarLineaDialogo> createState() => _EditarLineaDialogoState();
}

class _EditarLineaDialogoState extends State<EditarLineaDialogo> {
  late final _cantidad = TextEditingController(
    text: _cantidadEditable(widget.linea.cantidad),
  );
  late final _descuento = TextEditingController(
    text: widget.linea.descuento > 0
        ? _montoEditable(widget.linea.descuento)
        : '',
  );
  bool _intento = false;

  @override
  void dispose() {
    _cantidad.dispose();
    _descuento.dispose();
    super.dispose();
  }

  Mercaderia get _producto => widget.linea.producto;

  int? get _cantidadLeida => Cantidad.leer(_cantidad.text);

  int? get _descuentoLeido =>
      _descuento.text.trim().isEmpty ? 0 : Importe.leer(_descuento.text);

  String? get _errorCantidad {
    final cantidad = _cantidadLeida;
    if (cantidad == null || cantidad <= 0) {
      return _intento ? 'Escribe cuántos lleva' : null;
    }
    if (_producto.cantidadesEnteras && !Cantidad.esEntera(cantidad)) {
      return 'Va por unidades enteras';
    }
    if (cantidad > widget.stock) {
      return widget.stock <= 0
          ? 'No hay stock'
          : 'Sólo hay ${Cantidad.texto(widget.stock)} '
                '${_producto.abreviaturaUnidad}';
    }
    return null;
  }

  /// La línea con lo escrito, o null si la cantidad no se entiende.
  LineaCarrito? get _editada {
    final cantidad = _cantidadLeida;
    if (cantidad == null || cantidad <= 0) return null;
    return widget.linea.copiarCon(cantidad: cantidad, descuento: 0);
  }

  String? get _errorDescuento {
    final descuento = _descuentoLeido;
    if (descuento == null) return 'Revisa el descuento: ej. 1.50';
    final bruto = _editada?.bruto;
    if (bruto != null && descuento >= bruto) {
      return 'Tiene que ser menor que ${_soles(bruto)}';
    }
    return null;
  }

  void _listo() {
    setState(() => _intento = true);
    final editada = _editada;
    if (editada == null || _errorCantidad != null || _errorDescuento != null) {
      return;
    }
    Navigator.of(context)
        .pop(editada.copiarCon(descuento: _descuentoLeido ?? 0));
  }

  @override
  Widget build(BuildContext context) {
    final editada = _editada;
    final descuento = _descuentoLeido;
    final total = editada == null || descuento == null
        ? null
        : editada.bruto - descuento;
    final unidad = _producto.abreviaturaUnidad;

    return _Marco(
      icono: Icons.edit_outlined,
      color: Tokens.entro,
      titulo: _producto.nombre,
      bajada: '${_soles(widget.linea.precio)} por $unidad, con IGV',
      izquierda: TextButton.icon(
        onPressed: () =>
            Navigator.of(context)
                .pop(widget.linea.copiarCon(cantidad: 0, descuento: 0)),
        style: TextButton.styleFrom(foregroundColor: Tokens.salio),
        icon: const Icon(Icons.delete_outline_rounded, size: 18),
        label: const Text('Quitar'),
      ),
      acciones: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(onPressed: _listo, child: const Text('Listo')),
      ],
      hijos: [
        _Etiqueta('Cantidad ($unidad)'),
        TextField(
          controller: _cantidad,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(
            hintText: _producto.cantidadesEnteras ? 'Ej. 3' : 'Ej. 1.5',
            errorText: _errorCantidad,
            helperText:
                'Hay ${Cantidad.texto(widget.stock)} $unidad en el almacén',
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 16),
        const _Etiqueta('Descuento a esta línea (S/, opcional)'),
        TextField(
          controller: _descuento,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            hintText: '0.00',
            prefixText: 'S/ ',
            errorText: _errorDescuento,
            helperText: 'Lo que le rebajas al cliente, con IGV',
          ),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _listo(),
        ),
        const SizedBox(height: 18),
        _Resultado(
          etiqueta: 'Paga por esta línea',
          valor: total == null || total < 0 ? '—' : _soles(total),
        ),
      ],
    );
  }
}

/// Un producto sin precio no se puede vender: aquí se le pone uno sin salir
/// de «Atender». Devuelve el precio con IGV, en centavos; quien llama lo
/// guarda en el inventario.
class PonerPrecioDialogo extends StatefulWidget {
  const PonerPrecioDialogo({super.key, required this.producto});

  final Mercaderia producto;

  static Future<int?> abrir(
    BuildContext context, {
    required Mercaderia producto,
  }) => _mostrar(context, PonerPrecioDialogo(producto: producto));

  @override
  State<PonerPrecioDialogo> createState() => _PonerPrecioDialogoState();
}

class _PonerPrecioDialogoState extends State<PonerPrecioDialogo> {
  final _precio = TextEditingController();
  bool _intento = false;

  @override
  void dispose() {
    _precio.dispose();
    super.dispose();
  }

  int? get _precioLeido {
    final precio = Importe.leer(_precio.text);
    return precio == null || precio <= 0 ? null : precio;
  }

  void _guardar() {
    setState(() => _intento = true);
    final precio = _precioLeido;
    if (precio != null) Navigator.of(context).pop(precio);
  }

  @override
  Widget build(BuildContext context) {
    final saldo = context.read<EstadoCaja>().kardex.saldo(widget.producto.id);
    final costo = ReglasPrecio.costoUnitario(saldo.costo, saldo.cantidad);
    final unidad = widget.producto.abreviaturaUnidad;

    return _Marco(
      icono: Icons.sell_outlined,
      color: Tokens.marca,
      titulo: 'Ponle precio',
      bajada: widget.producto.nombre,
      acciones: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _guardar,
          child: const Text('Guardar y agregar'),
        ),
      ],
      hijos: [
        const Text(
          'Sin precio no se puede vender. El precio queda guardado en '
          'Inventario para las próximas ventas.',
          style: TextStyle(fontSize: 13, height: 1.4, color: Tokens.texto2),
        ),
        const SizedBox(height: 16),
        _Etiqueta('Precio de venta por $unidad (con IGV)'),
        TextField(
          controller: _precio,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            hintText: '0.00',
            prefixText: 'S/ ',
            errorText: _intento && _precioLeido == null
                ? 'Escribe el precio: ej. 3.50'
                : null,
          ),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _guardar(),
        ),
        const SizedBox(height: 8),
        AyudaPrecio(
          costo: costo,
          precio: _precioLeido,
          unidad: unidad,
          onUsar: (precio) => setState(() {
            _precio.text = _montoEditable(precio);
            _precio.selection = TextSelection.collapsed(
              offset: _precio.text.length,
            );
          }),
        ),
      ],
    );
  }
}

/// Agrega a la venta algo que no sale del almacén: un delivery, una
/// instalación, una inyección. Va en la misma boleta que los productos.
/// Con `inicial`, cambia uno que ya está en la venta.
class ServicioDialogo extends StatefulWidget {
  const ServicioDialogo({super.key, this.inicial});

  final ServicioCarrito? inicial;

  static Future<ServicioCarrito?> abrir(
    BuildContext context, {
    ServicioCarrito? inicial,
  }) => _mostrar(context, ServicioDialogo(inicial: inicial));

  @override
  State<ServicioDialogo> createState() => _ServicioDialogoState();
}

class _ServicioDialogoState extends State<ServicioDialogo> {
  late final _descripcion = TextEditingController(
    text: widget.inicial?.descripcion ?? '',
  );
  late final _monto = TextEditingController(
    text: widget.inicial == null ? '' : _montoEditable(widget.inicial!.monto),
  );
  bool _intento = false;

  @override
  void dispose() {
    _descripcion.dispose();
    _monto.dispose();
    super.dispose();
  }

  int? get _montoLeido {
    final monto = Importe.leer(_monto.text);
    return monto == null || monto <= 0 ? null : monto;
  }

  String? get _errorDescripcion => _intento && _descripcion.text.trim().isEmpty
      ? 'Escribe qué servicio es'
      : null;

  String? get _errorMonto =>
      _intento && _montoLeido == null ? 'Escribe cuánto cobras: ej. 5' : null;

  void _seguir() {
    setState(() => _intento = true);
    final monto = _montoLeido;
    final descripcion = _descripcion.text.trim();
    if (monto == null || descripcion.isEmpty) return;
    Navigator.of(context)
        .pop(ServicioCarrito(descripcion: descripcion, monto: monto));
  }

  @override
  Widget build(BuildContext context) {
    final monto = _montoLeido;
    final editando = widget.inicial != null;
    return _Marco(
      icono: Icons.handyman_outlined,
      color: Tokens.entro,
      titulo: editando ? 'Cambiar el servicio' : 'Agregar un servicio',
      bajada: 'No sale del almacén y va en la misma nota de venta',
      acciones: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _seguir,
          style: FilledButton.styleFrom(backgroundColor: Tokens.entro),
          child: Text(editando ? 'Guardar' : 'Agregar a la venta'),
        ),
      ],
      hijos: [
        const _Etiqueta('¿Qué servicio?'),
        TextField(
          controller: _descripcion,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.next,
          maxLength: 80,
          decoration: InputDecoration(
            hintText: 'Ej. Delivery, instalación, inyectable',
            errorText: _errorDescripcion,
            counterText: '',
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 16),
        const _Etiqueta('¿Cuánto cobras? (con IGV)'),
        TextField(
          controller: _monto,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            hintText: '0.00',
            prefixText: 'S/ ',
            errorText: _errorMonto,
            helperText: monto == null
                ? 'Lo que paga el cliente'
                : 'IGV incluido: ${_soles(Igv.desagregar(monto).igv)}',
          ),
          onChanged: (_) => setState(() {}),
          onSubmitted: (_) => _seguir(),
        ),
      ],
    );
  }
}

/// Cabecera con su ícono, el contenido y los botones abajo.
class _Marco extends StatelessWidget {
  const _Marco({
    required this.icono,
    required this.color,
    required this.titulo,
    required this.bajada,
    required this.hijos,
    required this.acciones,
    this.izquierda,
  });

  final IconData icono;
  final Color color;
  final String titulo;
  final String bajada;
  final List<Widget> hijos;

  /// Los botones de la derecha. Si no entran en una fila, bajan a otra.
  final List<Widget> acciones;

  /// Un botón aparte, a la izquierda: «Quitar».
  final Widget? izquierda;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      insetPadding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(icono, color: Colors.white, size: 21),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          titulo,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 17.5,
                            fontWeight: FontWeight.w800,
                            color: Tokens.texto,
                          ),
                        ),
                        Text(
                          bajada,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: Tokens.texto2,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Cerrar',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              ...hijos,
              const SizedBox(height: 18),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  ?izquierda,
                  Expanded(
                    child: Wrap(
                      alignment: WrapAlignment.end,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: acciones,
                    ),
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

class _Etiqueta extends StatelessWidget {
  const _Etiqueta(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        texto,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: Tokens.texto,
        ),
      ),
    );
  }
}

class _Resultado extends StatelessWidget {
  const _Resultado({required this.etiqueta, required this.valor});

  final String etiqueta;
  final String valor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Tokens.entroSuave,
        borderRadius: BorderRadius.circular(Tokens.radio),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              etiqueta,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Tokens.texto,
              ),
            ),
          ),
          Text(
            valor,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: Tokens.entro,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
