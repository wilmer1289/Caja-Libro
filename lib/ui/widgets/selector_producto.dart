import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/busqueda.dart';
import '../../core/tema.dart';
import '../../dominio/almacen.dart';
import '../../dominio/mercaderia.dart';

/// El campo para elegir un producto, con buscador.
///
/// Se ve como los demás campos. Al tocarlo se abre junto a él una lista que
/// se recorre con la rueda, el dedo o las flechas, y que se filtra al
/// escribir parte del nombre o del código sin importar tildes ni
/// mayúsculas: «azucar» encuentra «Azúcar rubia». Con el campo enfocado
/// también se puede empezar a escribir directamente.
///
/// La lista sólo dibuja las filas que se ven: con miles de productos se
/// abre igual de rápido que con diez.
class SelectorProducto extends StatefulWidget {
  const SelectorProducto({
    super.key,
    required this.productos,
    required this.valor,
    required this.alElegir,
    this.etiqueta = 'Producto',
    this.pista = 'Elige un producto',
    this.error,
    this.ocupados = const {},
    this.detalle,
    this.alCrear,
    this.habilitado = true,
    this.conCodigo = false,
  });

  /// Los productos que se pueden elegir, en el orden en que se muestran.
  final List<Mercaderia> productos;

  /// El id del producto elegido, o null si todavía no hay ninguno.
  final String? valor;

  /// Se llama sólo cuando se elige un producto distinto del actual.
  final ValueChanged<String> alElegir;

  final String etiqueta;
  final String pista;
  final String? error;

  /// Los que no se pueden elegir aquí y por qué: «Ya está en el producto 2».
  /// Siguen en la lista, en gris, para que no parezca que se perdieron.
  final Map<String, String> ocupados;

  /// Un dato más bajo el nombre, como el stock: «Quedan 12 und».
  final String? Function(Mercaderia producto)? detalle;

  /// Crea un producto con lo que se escribió en el buscador y devuelve su
  /// id. Sin esto, la lista no ofrece crear.
  final Future<String?> Function(String nombre)? alCrear;

  final bool habilitado;

  /// Pone el código delante del nombre en el campo: «P001 · Arroz».
  final bool conCodigo;

  @override
  State<SelectorProducto> createState() => _SelectorProductoState();
}

class _SelectorProductoState extends State<SelectorProducto> {
  final _foco = FocusNode(debugLabel: 'Selector de producto');
  var _enfocado = false;
  var _encima = false;
  var _abierto = false;
  _Indice? _indice;

  @override
  void dispose() {
    _foco.dispose();
    super.dispose();
  }

  /// Las claves de búsqueda se arman una vez por catálogo y no cada vez que
  /// se abre la lista.
  _Indice get _indiceActual {
    final actual = _indice;
    if (actual != null && identical(actual.productos, widget.productos)) {
      return actual;
    }
    return _indice = _Indice(widget.productos);
  }

  Mercaderia? get _elegido {
    final id = widget.valor;
    if (id == null) return null;
    for (final p in widget.productos) {
      if (p.id == id) return p;
    }
    return null;
  }

  Future<void> _abrir([String inicial = '']) async {
    if (!widget.habilitado || _abierto) return;
    final navegador = Navigator.of(context);
    final caja = context.findRenderObject();
    final capa = navegador.overlay?.context.findRenderObject();
    if (caja is! RenderBox || capa is! RenderBox || !caja.hasSize) return;
    final ancla = MatrixUtils.transformRect(
      caja.getTransformTo(capa),
      Offset.zero & caja.size,
    );
    setState(() => _abierto = true);
    final resultado = await navegador.push(
      _RutaSelector(
        ancla: ancla,
        temas: InheritedTheme.capture(from: context, to: navegador.context),
        indice: _indiceActual,
        valor: widget.valor,
        ocupados: widget.ocupados,
        detalle: widget.detalle,
        puedeCrear: widget.alCrear != null,
        inicial: inicial,
        barrierLabel: MaterialLocalizations.of(context)
            .modalBarrierDismissLabel,
      ),
    );
    if (!mounted) return;
    setState(() => _abierto = false);
    _foco.requestFocus();
    switch (resultado) {
      case _Elegido(:final id):
        if (id != widget.valor) widget.alElegir(id);
      case _Crear(:final nombre):
        final id = await widget.alCrear?.call(nombre);
        if (mounted && id != null && id != widget.valor) widget.alElegir(id);
      case null:
        break;
    }
  }

  /// Con el campo enfocado, una letra abre la lista ya buscando esa letra.
  KeyEventResult _alTeclear(FocusNode nodo, KeyEvent evento) {
    if (evento is KeyUpEvent || !widget.habilitado) {
      return KeyEventResult.ignored;
    }
    final teclado = HardwareKeyboard.instance;
    if (evento.logicalKey == LogicalKeyboardKey.arrowDown &&
        teclado.isAltPressed) {
      _abrir();
      return KeyEventResult.handled;
    }
    final letra = evento.character;
    if (letra == null ||
        letra.isEmpty ||
        teclado.isControlPressed ||
        teclado.isMetaPressed ||
        teclado.isAltPressed) {
      return KeyEventResult.ignored;
    }
    final codigo = letra.codeUnitAt(0);
    // Espacio, Enter, Tab, Escape y demás teclas de control siguen su curso.
    if (codigo <= 0x20 || codigo == 0x7F) return KeyEventResult.ignored;
    _abrir(letra);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final elegido = _elegido;
    final texto = elegido == null
        ? null
        : widget.conCodigo && elegido.codigo.isNotEmpty
        ? '${elegido.codigo} · ${elegido.nombre}'
        : elegido.nombre;
    final estiloTexto = Theme.of(context).textTheme.bodyLarge
        ?.copyWith(color: widget.habilitado ? Tokens.texto : Tokens.texto2);

    return Semantics(
      button: true,
      enabled: widget.habilitado,
      value: texto,
      child: Actions(
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              _abrir();
              return null;
            },
          ),
        },
        child: Focus(
          focusNode: _foco,
          canRequestFocus: widget.habilitado,
          onKeyEvent: _alTeclear,
          onFocusChange: (v) => setState(() => _enfocado = v),
          child: MouseRegion(
            cursor: widget.habilitado
                ? SystemMouseCursors.click
                : SystemMouseCursors.basic,
            onEnter: (_) => setState(() => _encima = true),
            onExit: (_) => setState(() => _encima = false),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.habilitado
                  ? () {
                      _foco.requestFocus();
                      _abrir();
                    }
                  : null,
              child: InputDecorator(
                isEmpty: texto == null,
                isFocused: _enfocado || _abierto,
                isHovering: _encima && widget.habilitado,
                decoration: InputDecoration(
                  labelText: widget.etiqueta,
                  hintText: widget.pista,
                  errorText: widget.error,
                  isDense: true,
                  enabled: widget.habilitado,
                  suffixIcon: const Icon(Icons.unfold_more_rounded, size: 20),
                  suffixIconConstraints: const BoxConstraints(
                    minWidth: 40,
                    minHeight: 24,
                  ),
                ),
                child: texto == null
                    ? null
                    : Text(
                        texto,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: estiloTexto,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Lo que devuelve la lista al cerrarse.
sealed class _Resultado {
  const _Resultado();
}

class _Elegido extends _Resultado {
  const _Elegido(this.id);
  final String id;
}

class _Crear extends _Resultado {
  const _Crear(this.nombre);
  final String nombre;
}

/// El catálogo preparado para buscar: nombre y código sin tildes ni
/// mayúsculas, armados una sola vez.
class _Indice {
  _Indice(this.productos)
    : _nombres = [for (final p in productos) paraBuscar(p.nombre)],
      _codigos = [for (final p in productos) paraBuscar(p.codigo)] {
    _claves = [
      for (var i = 0; i < productos.length; i++)
        '${_nombres[i]} ${_codigos[i]}',
    ];
  }

  final List<Mercaderia> productos;
  final List<String> _nombres;
  final List<String> _codigos;
  late final List<String> _claves;
  late final Set<String> _nombresUnicos = _nombres.toSet();

  /// Las posiciones de los productos que tienen todas las palabras, en
  /// cualquier orden. Primero los que empiezan por la primera palabra
  /// (en el nombre o el código) y después el resto, cada grupo en el orden
  /// del catálogo: «arroz» pone «Arroz extra» antes que «Bolsa de arroz».
  List<int> buscar(List<String> palabras) {
    if (palabras.isEmpty) {
      return List<int>.generate(productos.length, (i) => i);
    }
    final primero = <int>[];
    final resto = <int>[];
    final inicio = palabras.first;
    for (var i = 0; i < productos.length; i++) {
      if (!coincide(_claves[i], palabras)) continue;
      if (_nombres[i].startsWith(inicio) || _codigos[i].startsWith(inicio)) {
        primero.add(i);
      } else {
        resto.add(i);
      }
    }
    return primero..addAll(resto);
  }

  /// Si ya hay un producto que se llama así, sin contar tildes ni mayúsculas.
  bool existe(String nombre) => _nombresUnicos.contains(paraBuscar(nombre));
}

class _RutaSelector extends PopupRoute<_Resultado> {
  _RutaSelector({
    required this.ancla,
    required this.temas,
    required this.indice,
    required this.valor,
    required this.ocupados,
    required this.detalle,
    required this.puedeCrear,
    required this.inicial,
    required this.barrierLabel,
  });

  /// Dónde está el campo, en coordenadas de la capa del navegador.
  final Rect ancla;
  final CapturedThemes temas;
  final _Indice indice;
  final String? valor;
  final Map<String, String> ocupados;
  final String? Function(Mercaderia producto)? detalle;
  final bool puedeCrear;
  final String inicial;

  @override
  final String barrierLabel;

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 140);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 90);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final medidas = MediaQuery.of(context);
    return temas.wrap(
      CustomSingleChildLayout(
        delegate: _Ubicacion(
          ancla: ancla,
          relleno: medidas.padding + medidas.viewInsets,
          altoContenido: _PanelSelector.altoPara(
            indice.productos.length,
            puedeCrear: puedeCrear,
          ),
        ),
        child: _PanelSelector(ruta: this),
      ),
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => FadeTransition(
    opacity: CurvedAnimation(parent: animation, curve: Curves.easeOutCubic),
    child: child,
  );
}

/// Pone la lista debajo del campo, o encima si abajo no cabe. En el
/// celular ocupa el ancho de la pantalla, arriba, para que el teclado no
/// la tape.
class _Ubicacion extends SingleChildLayoutDelegate {
  _Ubicacion({
    required this.ancla,
    required this.relleno,
    required this.altoContenido,
  });

  final Rect ancla;
  final EdgeInsets relleno;
  final double altoContenido;

  static const _margen = 12.0;
  static const _separacion = 4.0;
  static const _altoMaximo = 420.0;
  static const _altoMinimo = 200.0;
  static const _anchoMinimo = 340.0;
  static const _angosto = 600.0;

  Rect _lugar(Size pantalla) {
    final area = relleno.deflateRect(Offset.zero & pantalla).deflate(_margen);
    if (area.width <= 0 || area.height <= 0) return Rect.zero;
    if (pantalla.width < _angosto) {
      return Rect.fromLTWH(
        area.left,
        area.top,
        area.width,
        math.min(altoContenido, area.height),
      );
    }
    final ancho = math.min(math.max(ancla.width, _anchoMinimo), area.width);
    final x = ancla.left.clamp(area.left, area.right - ancho);
    final deseado = math.min(altoContenido, _altoMaximo);
    final abajo = area.bottom - ancla.bottom - _separacion;
    final arriba = ancla.top - _separacion - area.top;
    if (abajo >= deseado) {
      return Rect.fromLTWH(x, ancla.bottom + _separacion, ancho, deseado);
    }
    if (arriba >= deseado) {
      return Rect.fromLTWH(
        x,
        ancla.top - _separacion - deseado,
        ancho,
        deseado,
      );
    }
    final suficiente = math.min(deseado, _altoMinimo);
    if (abajo >= arriba && abajo >= suficiente) {
      return Rect.fromLTWH(x, ancla.bottom + _separacion, ancho, abajo);
    }
    if (arriba >= suficiente) {
      return Rect.fromLTWH(x, area.top, ancho, arriba);
    }
    // Ventana muy baja: la lista tapa el campo, pero se ve entera.
    final alto = math.min(deseado, area.height);
    final y = ancla.top.clamp(area.top, area.bottom - alto);
    return Rect.fromLTWH(x, y, ancho, alto);
  }

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final lugar = _lugar(constraints.biggest);
    return BoxConstraints.tight(lugar.size);
  }

  @override
  Offset getPositionForChild(Size size, Size childSize) => _lugar(size).topLeft;

  @override
  bool shouldRelayout(_Ubicacion vieja) =>
      ancla != vieja.ancla ||
      relleno != vieja.relleno ||
      altoContenido != vieja.altoContenido;
}

class _PanelSelector extends StatefulWidget {
  const _PanelSelector({required this.ruta});

  final _RutaSelector ruta;

  static const altoFila = 52.0;
  static const altoBuscador = 61.0;
  static const altoCrear = 47.0;

  /// Lo que mediría la lista con todo el catálogo a la vista. Con pocos
  /// productos queda chica; con muchos la corta [_Ubicacion]. No cambia al
  /// filtrar: así el buscador no salta mientras se escribe.
  static double altoPara(int cantidad, {required bool puedeCrear}) =>
      altoBuscador +
      math.max(cantidad, 3) * altoFila +
      (puedeCrear ? altoCrear : 0) +
      2;

  @override
  State<_PanelSelector> createState() => _PanelSelectorState();
}

class _PanelSelectorState extends State<_PanelSelector> {
  late final _busca = TextEditingController(text: widget.ruta.inicial);
  final _lista = ScrollController();
  List<int> _visibles = const [];
  var _nombreExiste = false;

  /// La fila marcada para Enter. `_visibles.length` es «Crear…».
  var _resaltado = -1;

  _RutaSelector get _ruta => widget.ruta;
  List<Mercaderia> get _productos => _ruta.indice.productos;

  bool get _puedeCrear =>
      _ruta.puedeCrear && _busca.text.trim().isNotEmpty && !_nombreExiste;

  int get _total => _visibles.length + (_puedeCrear ? 1 : 0);

  @override
  void initState() {
    super.initState();
    _filtrar(primeraVez: true);
  }

  @override
  void dispose() {
    _busca.dispose();
    _lista.dispose();
    super.dispose();
  }

  bool _libre(int posicion) {
    if (posicion == _visibles.length) return _puedeCrear;
    return !_ruta.ocupados.containsKey(_productos[_visibles[posicion]].id);
  }

  int _siguienteLibre(int desde, int paso) {
    for (var i = desde; i >= 0 && i < _total; i += paso) {
      if (_libre(i)) return i;
    }
    return -1;
  }

  void _filtrar({bool primeraVez = false}) {
    final palabras = palabrasDe(_busca.text);
    _visibles = _ruta.indice.buscar(palabras);
    _nombreExiste = _ruta.indice.existe(_busca.text);
    var resaltado = -1;
    if (primeraVez && palabras.isEmpty && _ruta.valor != null) {
      resaltado = _visibles.indexWhere((i) => _productos[i].id == _ruta.valor);
    }
    if (resaltado < 0) resaltado = _siguienteLibre(0, 1);
    _resaltado = resaltado;
    if (primeraVez) {
      if (resaltado > 0) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => _mostrar(_resaltado, centrar: true),
        );
      }
    } else if (_lista.hasClients) {
      _lista.jumpTo(0);
    }
  }

  int get _porPagina {
    if (!_lista.hasClients) return 6;
    final filas = (_lista.position.viewportDimension / _PanelSelector.altoFila)
        .floor();
    return math.max(1, filas - 1);
  }

  void _mover(int paso) {
    if (_total == 0) return;
    final desde = _resaltado < 0 ? (paso > 0 ? -1 : _total) : _resaltado;
    final destino = (desde + paso).clamp(0, _total - 1);
    var libre = _siguienteLibre(destino, paso.sign);
    if (libre < 0) libre = _siguienteLibre(destino, -paso.sign);
    if (libre < 0) return;
    setState(() => _resaltado = libre);
    _mostrar(libre);
  }

  void _mostrar(int posicion, {bool centrar = false}) {
    if (!_lista.hasClients || posicion < 0 || posicion >= _visibles.length) {
      return;
    }
    final vista = _lista.position;
    final arriba = posicion * _PanelSelector.altoFila;
    final abajo = arriba + _PanelSelector.altoFila;
    double? destino;
    if (centrar) {
      destino =
          arriba - (vista.viewportDimension - _PanelSelector.altoFila) / 2;
    } else if (arriba < vista.pixels) {
      destino = arriba;
    } else if (abajo > vista.pixels + vista.viewportDimension) {
      destino = abajo - vista.viewportDimension;
    }
    if (destino != null) {
      _lista.jumpTo(destino.clamp(0.0, vista.maxScrollExtent));
    }
  }

  void _elegir(int posicion) {
    if (posicion < 0 || posicion >= _total || !_libre(posicion)) return;
    if (posicion == _visibles.length) {
      Navigator.of(context).pop(_Crear(Mercaderia.limpiarNombre(_busca.text)));
      return;
    }
    Navigator.of(context).pop(_Elegido(_productos[_visibles[posicion]].id));
  }

  void _limpiar() {
    _busca.clear();
    setState(_filtrar);
  }

  @override
  Widget build(BuildContext context) {
    final radio = BorderRadius.circular(Tokens.radio + 2);
    final buscando = _busca.text.trim().isNotEmpty;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radio,
        boxShadow: Tokens.sombraFlotante,
      ),
      child: Material(
        color: Tokens.superficie,
        shape: RoundedRectangleBorder(
          borderRadius: radio,
          side: const BorderSide(color: Tokens.borde),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(8),
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
                      _mover(1),
                  const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
                      _mover(-1),
                  const SingleActivator(LogicalKeyboardKey.pageDown): () =>
                      _mover(_porPagina),
                  const SingleActivator(LogicalKeyboardKey.pageUp): () =>
                      _mover(-_porPagina),
                },
                child: TextField(
                  controller: _busca,
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  onChanged: (_) => setState(_filtrar),
                  onSubmitted: (_) => _elegir(_resaltado),
                  decoration: InputDecoration(
                    hintText: 'Buscar por nombre o código',
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                    prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    suffixIcon: buscando
                        ? IconButton(
                            tooltip: 'Borrar la búsqueda',
                            onPressed: _limpiar,
                            icon: const Icon(Icons.close_rounded, size: 18),
                          )
                        : null,
                  ),
                ),
              ),
            ),
            const Divider(height: 1, color: Tokens.borde),
            Expanded(
              child: _visibles.isEmpty
                  ? _SinResultados(
                      busqueda: _busca.text.trim(),
                      catalogoVacio: _productos.isEmpty,
                      puedeCrear: _ruta.puedeCrear,
                    )
                  : Scrollbar(
                      controller: _lista,
                      child: ListView.builder(
                        controller: _lista,
                        padding: EdgeInsets.zero,
                        itemExtent: _PanelSelector.altoFila,
                        itemCount: _visibles.length,
                        itemBuilder: (context, posicion) {
                          final producto = _productos[_visibles[posicion]];
                          return _Opcion(
                            producto: producto,
                            ocupado: _ruta.ocupados[producto.id],
                            detalle: _ruta.detalle?.call(producto),
                            resaltado: posicion == _resaltado,
                            elegido: producto.id == _ruta.valor,
                            onTap: () => _elegir(posicion),
                          );
                        },
                      ),
                    ),
            ),
            if (_puedeCrear) ...[
              const Divider(height: 1, color: Tokens.borde),
              _OpcionCrear(
                nombre: Mercaderia.limpiarNombre(_busca.text),
                resaltado: _resaltado == _visibles.length,
                onTap: () => _elegir(_visibles.length),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Opcion extends StatelessWidget {
  const _Opcion({
    required this.producto,
    required this.ocupado,
    required this.detalle,
    required this.resaltado,
    required this.elegido,
    required this.onTap,
  });

  final Mercaderia producto;
  final String? ocupado;
  final String? detalle;
  final bool resaltado;
  final bool elegido;
  final VoidCallback onTap;

  static const _aviso = Color(0xFF8A5A00);

  @override
  Widget build(BuildContext context) {
    final libre = ocupado == null;
    final datos = [
      if (producto.codigo.isNotEmpty) producto.codigo,
      if (libre && detalle != null) detalle! else producto.abreviaturaUnidad,
    ].join(' · ');

    return Material(
      color: resaltado ? Tokens.marcaSuave : Colors.transparent,
      child: InkWell(
        onTap: libre ? onTap : null,
        mouseCursor: libre
            ? SystemMouseCursors.click
            : SystemMouseCursors.forbidden,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      producto.nombre,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: libre ? Tokens.texto : Tokens.texto2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: datos),
                          if (!libre)
                            TextSpan(
                              text: ' · $ocupado',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: _aviso,
                              ),
                            ),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Tokens.texto2,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              if (elegido) ...[
                const SizedBox(width: 8),
                const Icon(
                  Icons.check_rounded,
                  size: 18,
                  color: Tokens.marcaOscura,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _OpcionCrear extends StatelessWidget {
  const _OpcionCrear({
    required this.nombre,
    required this.resaltado,
    required this.onTap,
  });

  final String nombre;
  final bool resaltado;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: resaltado ? Tokens.marcaSuave : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: _PanelSelector.altoCrear - 1,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              children: [
                const Icon(
                  Icons.add_rounded,
                  size: 19,
                  color: Tokens.marcaOscura,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        const TextSpan(text: 'Crear '),
                        TextSpan(
                          text: '«$nombre»',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        const TextSpan(text: ' como producto nuevo'),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: Tokens.marcaOscura,
                    ),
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

class _SinResultados extends StatelessWidget {
  const _SinResultados({
    required this.busqueda,
    required this.catalogoVacio,
    required this.puedeCrear,
  });

  final String busqueda;
  final bool catalogoVacio;
  final bool puedeCrear;

  @override
  Widget build(BuildContext context) {
    final titulo = catalogoVacio
        ? 'Todavía no hay productos.'
        : 'Ningún producto coincide con «$busqueda».';
    final ayuda = catalogoVacio
        ? (puedeCrear ? 'Escribe el nombre para crear el primero.' : null)
        : 'Prueba con otra palabra o con el código.';
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.search_off_rounded,
              size: 26,
              color: Tokens.texto2,
            ),
            const SizedBox(height: 8),
            Text(
              titulo,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: Tokens.texto,
              ),
            ),
            if (ayuda != null) ...[
              const SizedBox(height: 3),
              Text(
                ayuda,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: Tokens.texto2),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// El stock para mostrar bajo el nombre: «Quedan 12 und» o «Sin stock».
String textoStock(Mercaderia producto, int cantidad) => cantidad <= 0
    ? 'Sin stock'
    : 'Hay ${Cantidad.texto(cantidad)} ${producto.abreviaturaUnidad}';
