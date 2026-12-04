// Se importa material (y no foundation) sólo por DateTimeRange, que es el
// tipo que devuelve showDateRangePicker; evita traducir el rango en cada pantalla.
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/formato.dart';
import '../datos/repositorio/repositorio_movimientos.dart';
import '../dominio/almacen.dart';
import '../dominio/banco.dart';
import '../dominio/boleta.dart';
import '../dominio/boleta_dia.dart';
import '../dominio/categoria.dart';
import '../dominio/cierre_mes.dart';
import '../dominio/efectivo.dart';
import '../dominio/enums.dart';
import '../dominio/fiado.dart';
import '../dominio/fondo.dart';
import '../dominio/jornada.dart';
import '../dominio/mayor.dart';
import '../dominio/movimiento.dart';
import '../dominio/negocio.dart';
import '../dominio/mercaderia.dart';
import '../dominio/precio.dart';
import '../dominio/inventario.dart';
import '../dominio/kardex.dart';
import '../dominio/libro_diario.dart';
import '../dominio/resumen.dart';
import '../dominio/reglas_mercaderia.dart';
import '../dominio/servicio.dart';
import '../dominio/usuario.dart';

/// Lo que sale de las líneas del almacén: las que cuentan, el kardex y los
/// índices por producto y por movimiento.
///
/// Se arma una sola vez y se reutiliza hasta que cambia alguna de las dos
/// listas de donde sale. El estado nunca las modifica en el lugar: cada
/// cambio pone una lista nueva, así que basta mirar si sigue siendo la misma
/// lista para saber si lo guardado vale. Cada parte se calcula recién cuando
/// alguien la pide.
class _DatosAlmacen {
  _DatosAlmacen(this.lineas, this.movimientos);

  /// Todas las líneas leídas de la base, también las de un movimiento borrado.
  final List<LineaAlmacen> lineas;
  final List<Movimiento> movimientos;

  late final List<LineaAlmacen> vigentes = () {
    final ids = {for (final m in movimientos) m.id};
    return List<LineaAlmacen>.unmodifiable(
      lineas.where(
        (l) => l.movimientoId == null || ids.contains(l.movimientoId),
      ),
    );
  }();

  late final Kardex kardex = Kardex.de(vigentes);

  /// Las líneas que cuentan de cada producto, en el orden del kardex.
  late final Map<String, List<LineaAlmacen>> vigentesPorProducto = () {
    final mapa = <String, List<LineaAlmacen>>{};
    for (final l in vigentes) {
      mapa.putIfAbsent(l.mercaderiaId, () => []).add(l);
    }
    return mapa;
  }();

  late final Map<String, List<LineaAlmacen>> porMovimiento = () {
    final mapa = <String, List<LineaAlmacen>>{};
    for (final l in lineas) {
      final id = l.movimientoId;
      if (id != null) mapa.putIfAbsent(id, () => []).add(l);
    }
    return mapa;
  }();

  /// Los productos que pasaron alguna vez por el almacén.
  late final Set<String> conHistorial = {
    for (final l in lineas) l.mercaderiaId,
  };

  List<LineaAlmacen> de(String mercaderiaId) =>
      vigentesPorProducto[mercaderiaId] ?? const [];
}

/// El catálogo ordenado y por id, guardado igual que [_DatosAlmacen]: hasta
/// que cambia la lista de productos.
class _Catalogo {
  _Catalogo(this.mercaderias);
  final List<Mercaderia> mercaderias;

  late final List<Mercaderia> porCodigo = List.unmodifiable(
    List.of(mercaderias)..sort((a, b) => a.codigo.compareTo(b.codigo)),
  );
  late final List<Mercaderia> activos = List.unmodifiable(
    porCodigo.where((m) => m.activo),
  );
  late final Map<String, Mercaderia> porId = {
    for (final m in mercaderias) m.id: m,
  };
}

/// El estado de la app: qué mostrar en cada momento.
///
/// Mantiene la lista completa en memoria y deriva de ahí saldos, filtros y
/// gráficos. Para el volumen de una bodega es más simple y más rápido que
/// ir a SQLite en cada pantalla, y deja toda la lógica de vista en un solo sitio.
class EstadoCaja extends ChangeNotifier {
  EstadoCaja(this._repo, {this.leerLineasAlmacen});

  /// Otra fuente de líneas, para las pruebas del kardex. Sin ella, el
  /// kardex sale de las líneas que guarda la base v9 ([lineasAlmacen]).
  ///
  /// Esas pruebas cambian su lista en el lugar, así que con ella no se
  /// guarda nada: el kardex se arma de nuevo cada vez.
  final List<LineaAlmacen> Function()? leerLineasAlmacen;

  /// El kardex de todo el almacén. Se arma una vez y vale hasta que se
  /// registra algo: pedirlo muchas veces (una por fila de una tabla) no
  /// cuesta nada.
  Kardex get kardex {
    final otra = leerLineasAlmacen;
    if (otra != null) return Kardex.de(otra());
    return _almacen.kardex;
  }

  /// El kardex de las líneas que guarda la base, sin la fuente de las
  /// pruebas. Es el que usa el registro para el costo de una venta.
  Kardex get kardexDelAlmacen => _almacen.kardex;

  _DatosAlmacen? _datosAlmacen;
  _DatosAlmacen get _almacen {
    final guardado = _datosAlmacen;
    if (guardado != null &&
        identical(guardado.lineas, _lineas) &&
        identical(guardado.movimientos, _movimientos)) {
      return guardado;
    }
    return _datosAlmacen = _DatosAlmacen(_lineas, _movimientos);
  }

  _Catalogo? _datosCatalogo;
  _Catalogo get _catalogo {
    final guardado = _datosCatalogo;
    if (guardado != null && identical(guardado.mercaderias, _mercaderias)) {
      return guardado;
    }
    return _datosCatalogo = _Catalogo(_mercaderias);
  }

  final RepositorioMovimientos _repo;

  List<Movimiento> _movimientos = const [];
  List<Movimiento> _anulados = const [];
  List<Jornada> _jornadas = const [];
  FondoNegocio? _fondo;
  Negocio _negocio = Negocio.vacio;
  List<Mercaderia> _mercaderias = const [];
  List<LineaAlmacen> _lineas = const [];
  List<CierreMes> _cierres = const [];
  List<BoletaDia> _boletasDia = const [];

  /// Quién entró a la app. Lo pone la pantalla de ingreso, y queda como
  /// «registrado por» en cada movimiento y en cada línea del almacén. Con
  /// una sesión es su usuario, que no cambia nunca.
  String usuario = '';

  // --- Usuarios y permisos ---

  List<Usuario> _usuarios = const [];
  Usuario? _sesion;

  /// La cuenta de quien entró. Null en las pruebas que no la piden: ahí la
  /// app se porta como con el administrador.
  Usuario? get sesion => _sesion;

  /// Entra alguien: desde ahora firma lo que registra y ve según su rol. No
  /// avisa a nadie: se llama antes de la primera carga, que sí avisa.
  ///
  /// Con la [clave] con que entró un administrador se arma su llave, para
  /// guardar las contraseñas que ponga y poder verlas después.
  ///
  /// La misma cuenta sin clave conserva su llave: la puerta abre la sesión
  /// con la clave y, enseguida, «Inicio» la vuelve a abrir sin ella.
  void iniciarSesion(Usuario cuenta, {String? clave}) {
    if (clave != null || _sesion?.id != cuenta.id) _olvidarLlave();
    _sesion = cuenta;
    usuario = cuenta.usuario;
    if (clave != null && cuenta.rol == Rol.administrador) {
      _llave = Llavero.llaveDe(clave, cuenta.clave);
    }
  }

  /// Sale quien estaba: lo próximo que se registre ya no va a su nombre, y
  /// los filtros que dejó puestos no los hereda el que entre después.
  void cerrarSesion() {
    _olvidarLlave();
    _sesion = null;
    usuario = '';
    limpiarFiltros();
  }

  /// La llave del administrador que entró (ver [Llavero]). Vive sólo en
  /// memoria, mientras está adentro.
  Uint8List? _llave;

  /// Hasta cuándo vale que confirmó su contraseña para ver las demás.
  DateTime? _confirmadoHasta;

  /// Cuánto dura la confirmación: lo justo para revisar a varios sin
  /// escribirla cada vez, y poco por si deja la app abierta y se va.
  static const vigenciaConfirmacion = Duration(minutes: 5);

  void _olvidarLlave() {
    _llave?.fillRange(0, _llave!.length, 0);
    _llave = null;
    _confirmadoHasta = null;
  }

  LlaveAdministrador? get _llaveParaGuardar {
    final cuenta = _sesion;
    final llave = _llave;
    return cuenta == null || llave == null
        ? null
        : (id: cuenta.id, llave: llave);
  }

  /// Si quien entró confirmó hace poco su contraseña.
  bool get identidadConfirmada {
    final hasta = _confirmadoHasta;
    return hasta != null && DateTime.now().isBefore(hasta);
  }

  /// Antes de mostrar contraseñas, el administrador que entró escribe la
  /// suya: si dejó la app abierta y se alejó, nadie más las ve.
  bool confirmarIdentidad(String clave) {
    final cuenta = _sesion;
    if (cuenta == null || !permisos.administraUsuarios) return false;
    if (!Clave.coincide(clave, cuenta.clave)) return false;
    _llave ??= Llavero.llaveDe(clave, cuenta.clave);
    _confirmadoHasta = DateTime.now().add(vigenciaConfirmacion);
    return true;
  }

  /// Por qué no se puede ver la contraseña de [u]; null si se puede.
  String? porQueNoSeVe(Usuario u) {
    final cuenta = _sesion;
    if (cuenta == null || !permisos.administraUsuarios) {
      return 'Sólo el administrador ve las contraseñas.';
    }
    if (u.claveGuardada == null) {
      return 'No se guardó para verla: se puso antes de que la app '
          'guardara las contraseñas. Si hace falta, ponle una nueva.';
    }
    if (u.guardadaPor != cuenta.id) {
      return 'La puso ${_nombrePorId(u.guardadaPor)}: sólo quien la puso '
          'puede verla. Si hace falta, ponle una nueva.';
    }
    return null;
  }

  /// La contraseña que el administrador que entró le puso a [u]. Null sin
  /// la identidad confirmada, si la puso otro o si no se puede leer.
  String? claveDe(Usuario u) {
    final llave = _llave;
    final guardada = u.claveGuardada;
    if (porQueNoSeVe(u) != null || !identidadConfirmada) return null;
    if (llave == null || guardada == null) return null;
    return Llavero.descifrar(llave, guardada);
  }

  String _nombrePorId(String? id) {
    for (final u in _usuarios) {
      if (u.id == id) return u.nombre;
    }
    return 'otro administrador';
  }

  /// Qué puede ver y hacer quien entró.
  Permisos get permisos => _sesion?.permisos ?? Permisos.administrador;

  /// Cómo se llama quien entró: para saludarlo y para firmar las actas.
  String get nombreUsuario => _sesion?.nombre ?? usuario;

  /// Todos los usuarios, también los desactivados.
  List<Usuario> get usuarios => List.unmodifiable(_usuarios);

  /// El nombre de quien registró algo, a partir de su usuario. Lo anotado
  /// antes de que hubiera usuarios queda como se escribió.
  String nombreDe(String? quien) {
    if (quien == null || quien.isEmpty) return '';
    for (final u in _usuarios) {
      if (u.usuario == quien) return u.nombre;
    }
    return quien;
  }

  /// La cuenta de quien quiere entrar, si la contraseña coincide.
  Future<Usuario?> verificarUsuario(String usuario, String clave) =>
      _repo.verificarUsuario(usuario, clave);

  Future<Usuario> crearUsuario({
    required String nombre,
    required String usuario,
    required String clave,
    required Rol rol,
    VentanaCajero ventana = VentanaCajero.hoy,
  }) async {
    _exigir(
      permisos.administraUsuarios,
      'Solo el administrador crea usuarios.',
    );
    final nuevo = await _repo.crearUsuario(
      nombre: nombre,
      usuario: usuario,
      clave: clave,
      rol: rol,
      ventana: ventana,
      creadoPor: this.usuario,
      llave: _llaveParaGuardar,
    );
    await _recargarUsuarios();
    return nuevo;
  }

  Future<Usuario> cambiarUsuario(
    String id, {
    String? nombre,
    Rol? rol,
    VentanaCajero? ventana,
    bool? activo,
  }) async {
    _exigir(
      permisos.administraUsuarios,
      'Solo el administrador cambia los usuarios.',
    );
    // Uno mismo no se desactiva ni se baja de administrador: se quedaría
    // afuera a mitad de lo que está haciendo.
    if (id == _sesion?.id &&
        (activo == false || (rol != null && rol != Rol.administrador))) {
      throw ArgumentError(
        'No puedes desactivarte ni dejar de ser administrador tú mismo: '
        'pídeselo a otro administrador.',
      );
    }
    final cambiado = await _repo.cambiarUsuario(
      id,
      nombre: nombre,
      rol: rol,
      ventana: ventana,
      activo: activo,
    );
    if (_sesion?.id == id) _sesion = cambiado;
    await _recargarUsuarios();
    return cambiado;
  }

  /// Una contraseña nueva para quien olvidó la suya. Nadie se pone una a
  /// sí mismo: la pone quien se la dio.
  Future<Usuario> restablecerClave(String id, String clave) async {
    _exigir(
      permisos.administraUsuarios,
      'Solo el administrador pone contraseñas.',
    );
    if (id == _sesion?.id) {
      throw ArgumentError(
        'Tu contraseña no la cambias tú: pídele una nueva a quien te la dio.',
      );
    }
    final cambiado = await _repo.restablecerClave(
      id,
      clave,
      llave: _llaveParaGuardar,
    );
    await _recargarUsuarios();
    return cambiado;
  }

  Future<void> _recargarUsuarios() async {
    _usuarios = await _repo.leerUsuarios();
    notifyListeners();
  }

  static void _exigir(bool permitido, String mensaje) {
    if (!permitido) throw ArgumentError(mensaje);
  }

  static const _soloPrecio =
      'Solo el administrador pone o cambia el precio de venta. Avísale.';

  static const _soloAnula =
      'Solo el administrador anula o corrige lo registrado. Avísale.';

  static bool _mismoDia(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// Los movimientos anulados, del más nuevo al más viejo. No cuentan en
  /// nada; están para mostrarlos con su marca. El cajero ve sólo los suyos,
  /// dentro de su ventana.
  List<Movimiento> get anulados {
    final p = permisos;
    if (p.esAdministrador) return List.unmodifiable(_anulados);
    final ahora = DateTime.now();
    return List.unmodifiable(_anulados.where((m) => p.alcanza(m, ahora)));
  }

  // --- Meses cerrados ---

  /// Los meses cerrados, del más viejo al más nuevo.
  List<CierreMes> get cierres => List.unmodifiable(_cierres);

  /// Si esa fecha cae en un mes cerrado: ya no se registra nada con ella.
  bool mesCerrado(DateTime fecha) => CierreMes.cerrado(_cierres, fecha);

  // --- Fiado ---

  (List<Movimiento>, List<CuentaFiado>)? _fiado;

  /// Las cuentas de fiado: primero quienes deben, de la deuda más vieja a
  /// la más nueva; al final quienes ya están al día.
  List<CuentaFiado> get cuentasFiado {
    final guardado = _fiado;
    if (guardado != null && identical(guardado.$1, _movimientos)) {
      return guardado.$2;
    }
    final cuentas = List<CuentaFiado>.unmodifiable(
      CuentasFiado.de(_movimientos),
    );
    _fiado = (_movimientos, cuentas);
    return cuentas;
  }

  /// Quienes todavía deben algo.
  List<CuentaFiado> get deudores => [
    for (final c in cuentasFiado)
      if (!c.alDia) c,
  ];

  /// Lo que te deben todos juntos, en centavos.
  int get totalFiado => CuentasFiado.total(cuentasFiado);

  /// La cuenta de fiado de un nombre, si tiene una.
  CuentaFiado? cuentaFiadoDe(String nombre) =>
      CuentasFiado.buscar(cuentasFiado, nombre);

  // --- Boletas del día ---

  (List<Movimiento>, List<BoletaDia>, List<DiaSinBoleta>)? _sinBoleta;

  /// Las boletas del día ya emitidas, de la más vieja a la más nueva.
  List<BoletaDia> get boletasDia => List.unmodifiable(_boletasDia);

  /// Los días con ventas de hasta S/ 5 sin comprobante que todavía no van
  /// en una boleta del día, del más viejo al más nuevo.
  List<DiaSinBoleta> get diasSinBoleta {
    final guardado = _sinBoleta;
    if (guardado != null &&
        identical(guardado.$1, _movimientos) &&
        identical(guardado.$2, _boletasDia)) {
      return guardado.$3;
    }
    final dias = List<DiaSinBoleta>.unmodifiable(
      BoletasDelDia.pendientes(_movimientos, _boletasDia),
    );
    _sinBoleta = (_movimientos, _boletasDia, dias);
    return dias;
  }

  /// La boleta del día en que va una venta, si ya se emitió.
  BoletaDia? boletaDiaDe(String movimientoId) =>
      BoletasDelDia.de(movimientoId, _boletasDia);

  /// Emite la boleta del día por las ventas sin comprobante de `dia`.
  Future<BoletaDia> emitirBoletaDelDia(DateTime dia) async {
    final boleta = await _repo.emitirBoletaDia(dia, emitidaPor: usuario);
    _boletasDia = await _repo.leerBoletasDia();
    notifyListeners();
    return boleta;
  }

  /// Cómo se pagaron las ventas de una boleta del día: «Efectivo» o
  /// «Efectivo, Yape».
  String mediosDeBoletaDia(BoletaDia boleta) {
    final medios = <MedioPago>{};
    for (final m in [..._movimientos, ..._anulados]) {
      if (boleta.cubre(m.id)) medios.add(m.medio);
    }
    if (medios.isEmpty) return 'Varios';
    final orden = medios.toList()..sort((a, b) => a.index.compareTo(b.index));
    return orden.map((m) => m.etiqueta).join(', ');
  }

  /// Lo que va en la boleta de una venta: sus productos y sus servicios.
  List<ItemComprobante> itemsDeBoleta(Movimiento m) => [
    ...ItemComprobante.de(lineasDe(m.id), producto),
    ...ItemComprobante.deServicios(m.servicios),
  ];

  /// Cierra un mes que ya terminó (y con él, los anteriores).
  Future<CierreMes> cerrarMes(int anio, int mes) async {
    _exigir(permisos.cierraMes, 'Solo el administrador cierra el mes.');
    final cierre = await _repo.cerrarMes(anio, mes, cerradoPor: usuario);
    _cierres = await _repo.leerCierres();
    notifyListeners();
    return cierre;
  }

  /// Los productos por nombre, también los desactivados.
  List<Mercaderia> get mercaderias => List.unmodifiable(_mercaderias);

  /// Los productos por código, como en el catálogo.
  List<Mercaderia> get productos => _catalogo.porCodigo;

  /// Los que se pueden elegir al registrar.
  List<Mercaderia> get productosActivos => _catalogo.activos;

  /// Productos activos por reponer: sin stock, o con el 20 % o menos de las
  /// unidades con que se registraron (ver [AlertaStock.porReponer]). La
  /// misma lista alimenta el contador del encabezado, la tarjeta del
  /// resumen y los filtros de Productos.
  List<AlertaStock> get alertasInventario {
    if (leerLineasAlmacen != null) return _armarAlertas(kardex);
    final almacen = _almacen;
    final catalogo = _catalogo;
    final guardadas = _alertas;
    if (guardadas != null &&
        identical(guardadas.$1, almacen) &&
        identical(guardadas.$2, catalogo)) {
      return guardadas.$3;
    }
    final alertas = List<AlertaStock>.unmodifiable(
      _armarAlertas(almacen.kardex),
    );
    _alertas = (almacen, catalogo, alertas);
    return alertas;
  }

  (_DatosAlmacen, _Catalogo, List<AlertaStock>)? _alertas;

  List<AlertaStock> _armarAlertas(Kardex kardex) =>
      kardex.alertas(productosActivos);

  /// Si el producto está en [alertasInventario].
  bool porReponer(String id) => _idsPorReponer.contains(id);

  (List<AlertaStock>, Set<String>)? _idsAlertas;
  Set<String> get _idsPorReponer {
    final alertas = alertasInventario;
    final guardado = _idsAlertas;
    if (guardado != null && identical(guardado.$1, alertas)) {
      return guardado.$2;
    }
    final ids = {for (final a in alertas) a.producto.id};
    _idsAlertas = (alertas, ids);
    return ids;
  }

  /// Los productos activos que todavía no tienen precio de venta: no se
  /// pueden vender hasta que el administrador les ponga uno.
  List<Mercaderia> get sinPrecio {
    final catalogo = _catalogo;
    final guardado = _sinPrecio;
    if (guardado != null && identical(guardado.$1, catalogo)) {
      return guardado.$2;
    }
    final lista = List<Mercaderia>.unmodifiable(
      productosActivos.where((p) => !p.tienePrecio),
    );
    _sinPrecio = (catalogo, lista);
    return lista;
  }

  (_Catalogo, List<Mercaderia>)? _sinPrecio;

  /// Los productos activos con stock cuyo precio ya no cubre su costo
  /// promedio más el IGV: pasa cuando una compra sube el costo y nadie
  /// cambió el precio. Sólo se avisa; vender igual se puede.
  List<Mercaderia> get precioBajo {
    if (leerLineasAlmacen != null) return _armarPrecioBajo(kardex);
    final almacen = _almacen;
    final catalogo = _catalogo;
    final guardado = _precioBajo;
    if (guardado != null &&
        identical(guardado.$1, almacen) &&
        identical(guardado.$2, catalogo)) {
      return guardado.$3;
    }
    final lista = _armarPrecioBajo(almacen.kardex);
    _precioBajo = (almacen, catalogo, lista);
    return lista;
  }

  (_DatosAlmacen, _Catalogo, List<Mercaderia>)? _precioBajo;

  List<Mercaderia> _armarPrecioBajo(Kardex kardex) =>
      List<Mercaderia>.unmodifiable([
        for (final p in productosActivos)
          if (p.precioVenta != null && _bajoElCosto(p, kardex)) p,
      ]);

  static bool _bajoElCosto(Mercaderia p, Kardex kardex) {
    final saldo = kardex.saldo(p.id);
    final costo = ReglasPrecio.costoUnitario(saldo.costo, saldo.cantidad);
    return costo != null && ReglasPrecio.bajoElCosto(p.precioVenta!, costo);
  }

  /// Si el precio del producto está en [precioBajo].
  bool tienePrecioBajo(String id) => _idsPrecioBajo.contains(id);

  (List<Mercaderia>, Set<String>)? _idsBajos;
  Set<String> get _idsPrecioBajo {
    final bajos = precioBajo;
    final guardado = _idsBajos;
    if (guardado != null && identical(guardado.$1, bajos)) return guardado.$2;
    final ids = {for (final p in bajos) p.id};
    _idsBajos = (bajos, ids);
    return ids;
  }

  /// Los productos que piden atención en el inventario: por reponer o sin
  /// precio, cada uno una vez. Es el número del botón Inventario.
  int get avisosInventario => {
    for (final a in alertasInventario) a.producto.id,
    for (final p in sinPrecio) p.id,
  }.length;

  Mercaderia? producto(String id) => _catalogo.porId[id];

  /// Las líneas del almacén que cuentan, en el orden del kardex. Con esto el
  /// kardex (P1) calcula costos y saldos: `Kardex.de(lineasAlmacen)`.
  List<LineaAlmacen> get lineasAlmacen => _almacen.vigentes;

  /// Las líneas de una compra o una venta que cuentan.
  List<LineaAlmacen> lineasDe(String movimientoId) =>
      List.of(_almacen.porMovimiento[movimientoId] ?? const []);

  /// Las líneas de cualquier movimiento, también de uno anulado (salen
  /// marcadas como anuladas). Para mostrar su detalle.
  Future<List<LineaAlmacen>> leerLineasDe(String movimientoId) =>
      _repo.lineasDeMovimiento(movimientoId);

  /// El último día con algo anotado de un producto. Si se registra con una
  /// fecha anterior, cambian los costos de lo que vino después: el registro
  /// lo avisa.
  DateTime? ultimaFechaDe(String mercaderiaId, {String? excluirId}) =>
      StockAlmacen.ultimaFecha(
        _almacen
            .de(mercaderiaId)
            .where((l) => excluirId == null || l.movimientoId != excluirId),
        mercaderiaId,
      );

  /// Cuánto hay de un producto, en milésimas, al cierre de `al` o hoy.
  int stockDe(String mercaderiaId, {DateTime? al}) =>
      StockAlmacen.saldo(_almacen.de(mercaderiaId), mercaderiaId, al: al);

  /// Indica si existe historial de almacén para el producto, incluso si una
  /// compra o venta relacionada fue anulada. El saldo inicial no se repite.
  bool tieneMovimientosAlmacen(String mercaderiaId) =>
      _almacen.conHistorial.contains(mercaderiaId);

  /// Cuánto puede salir el día `fecha` sin dejar nada en negativo después.
  /// Es lo que el registro muestra como "disponible" al vender.
  int stockDisponible(
    String mercaderiaId, {
    DateTime? fecha,
    String? excluirId,
  }) => StockAlmacen.disponible(
    _almacen
        .de(mercaderiaId)
        .where((l) => excluirId == null || l.movimientoId != excluirId),
    mercaderiaId,
    fecha ?? DateTime.now(),
  );

  Future<Mercaderia> agregarMercaderia(String nombre) async {
    final nueva = await _repo.agregarMercaderia(nombre);
    _ponerProducto(nueva);
    return nueva;
  }

  /// Crea un producto (sin `id`) o cambia uno que ya existe.
  Future<Mercaderia> guardarProducto({
    String? id,
    required String nombre,
    String? codigo,
    String tipoExistencia = '01',
    String unidad = '07',
    int stockMinimo = 0,
    int? precioVenta,
    bool activo = true,
    String? unidadCompra,
    int? factorCompra,
    String? unidadFactura,
    String tipoOtro = '',
    String unidadOtra = '',
  }) async {
    if (!permisos.ponePrecio) {
      int? antes;
      for (final m in _mercaderias) {
        if (m.id == id) antes = m.precioVenta;
      }
      _exigir(precioVenta == antes, _soloPrecio);
    }
    final guardado = await _repo.guardarProducto(
      id: id,
      nombre: nombre,
      codigo: codigo,
      tipoExistencia: tipoExistencia,
      unidad: unidad,
      stockMinimo: stockMinimo,
      precioVenta: precioVenta,
      activo: activo,
      unidadCompra: unidadCompra,
      factorCompra: factorCompra,
      unidadFactura: unidadFactura,
      tipoOtro: tipoOtro,
      unidadOtra: unidadOtra,
    );
    _ponerProducto(guardado);
    return guardado;
  }

  /// Un producto nuevo con lo que ya hay de él: el producto y su saldo
  /// inicial entran juntos o no entra ninguno.
  Future<Mercaderia> crearProducto(
    ProductoPorImportar producto, {
    DateTime? fecha,
  }) async => (await importarProductos([producto], fecha: fecha)).single;

  /// Pone o cambia el precio de venta (con IGV) de un producto.
  Future<Mercaderia> cambiarPrecio(String id, int? precioVenta) async {
    _exigir(permisos.ponePrecio, _soloPrecio);
    final guardado = await _repo.cambiarPrecio(id, precioVenta);
    _ponerProducto(guardado);
    return guardado;
  }

  void _ponerProducto(Mercaderia producto) {
    _mercaderias = [
      for (final m in _mercaderias)
        if (m.id != producto.id) m,
      producto,
    ]..sort((a, b) => a.nombre.toLowerCase().compareTo(b.nombre.toLowerCase()));
    notifyListeners();
  }

  /// Lo que entra o sale del almacén sin pasar por caja: saldo inicial,
  /// merma, desmedro, devolución o ajuste por conteo.
  Future<LineaAlmacen> registrarEnAlmacen({
    required OperacionAlmacen operacion,
    required String mercaderiaId,
    required DateTime fecha,
    required int cantidad,
    bool? entrada,
    int? costoTotal,
    String? origenId,
    Comprobante? comprobante,
    String glosa = '',
    bool permitirDesactivado = false,
  }) async {
    final linea = await _repo.registrarEnAlmacen(
      operacion: operacion,
      mercaderiaId: mercaderiaId,
      fecha: fecha,
      cantidad: cantidad,
      entrada: entrada,
      costoTotal: costoTotal,
      origenId: origenId,
      comprobante: comprobante,
      glosa: glosa,
      registradoPor: usuario,
      permitirDesactivado: permitirDesactivado,
    );
    _lineas = await _repo.leerLineasAlmacen();
    // El primer saldo inicial fija desde cuándo corre el kardex.
    if (operacion == OperacionAlmacen.saldoInicial) {
      _negocio = await _repo.leerNegocio();
    }
    notifyListeners();
    return linea;
  }

  /// Muchos productos de una vez, con su inventario inicial: el Excel. El
  /// catálogo y el kardex se releen una sola vez, al final, y la pantalla se
  /// redibuja una vez.
  Future<List<Mercaderia>> importarProductos(
    List<ProductoPorImportar> filas, {
    DateTime? fecha,
    void Function(int hechos, int total)? alAvanzar,
  }) async {
    _exigir(
      permisos.ponePrecio || filas.every((f) => f.precioVenta == null),
      _soloPrecio,
    );
    final guardados = await _repo.importarProductos(
      filas,
      fecha: fecha ?? DateTime.now(),
      registradoPor: usuario,
      alAvanzar: alAvanzar,
    );
    if (guardados.isEmpty) return guardados;
    _mercaderias = await _repo.leerMercaderias();
    _lineas = await _repo.leerLineasAlmacen();
    _negocio = await _repo.leerNegocio();
    notifyListeners();
    return guardados;
  }

  DatoMercaderia? leerMercaderia(Movimiento movimiento) {
    final lineas = lineasDe(movimiento.id);
    if (lineas.isNotEmpty) {
      final motor = kardex;
      final costo = lineas.fold(0, (s, l) => s + motor.costoDe(l.id));
      final ids = lineas.map((l) => l.mercaderiaId).toSet();
      final nombres = ids.map((id) => producto(id)?.nombre ?? id).toList();
      final nombre =
          movimiento.mercaderiaNombre ??
          ReglasMercaderia.descripcionDe(nombres);
      if (ids.length == 1) {
        return DatoMercaderia(
          id: ids.single,
          nombre: nombre,
          costoCentavos: costo,
        );
      }
      return DatoMercaderia.multiple(nombre: nombre, costoCentavos: costo);
    }

    final id = movimiento.mercaderiaId;
    if (id == null) {
      return movimiento.costoCentavos == 0
          ? const DatoMercaderia.servicio()
          : null;
    }
    final nombre = movimiento.mercaderiaNombre ?? producto(id)?.nombre;
    return DatoMercaderia(
      id: id,
      nombre: nombre ?? id,
      costoCentavos: movimiento.costoCentavos,
    );
  }

  /// El inventario al cierre de un día. Se guarda por día (y por operación
  /// que se deja fuera) mientras no cambien los datos: el campo del costo lo
  /// pide con cada tecla.
  InventarioMercaderias inventarioHasta({DateTime? fecha, String? excluirId}) {
    if (leerLineasAlmacen != null) {
      return _armarInventario(fecha: fecha, excluirId: excluirId);
    }
    final corte = fecha ?? DateTime.now();
    final hoy = DateTime.now();
    final llave = (
      DateTime(corte.year, corte.month, corte.day),
      excluirId,
      // Lo que ya pasó depende de hoy: mañana entra lo de mañana.
      DateTime(hoy.year, hoy.month, hoy.day),
    );
    final datos = (_almacen, _catalogo, _negocio);
    final guardados = _inventarios;
    if (guardados == null ||
        !identical(guardados.$1.$1, datos.$1) ||
        !identical(guardados.$1.$2, datos.$2) ||
        !identical(guardados.$1.$3, datos.$3)) {
      _inventarios = (datos, {});
    }
    return _inventarios!.$2.putIfAbsent(
      llave,
      () => _armarInventario(fecha: fecha, excluirId: excluirId),
    );
  }

  ((_DatosAlmacen, _Catalogo, Negocio), Map<Object, InventarioMercaderias>)?
  _inventarios;

  InventarioMercaderias _armarInventario({DateTime? fecha, String? excluirId}) {
    final corte = fecha ?? DateTime.now();
    final fin = DateTime(corte.year, corte.month, corte.day + 1);
    final fuente = leerLineasAlmacen?.call() ?? lineasAlmacen;
    final lineas = fuente
        .where(
          (l) =>
              l.fecha.isBefore(fin) &&
              (excluirId == null || l.movimientoId != excluirId),
        )
        .toList();
    final movimientosConLineas = lineas
        .map((l) => l.movimientoId)
        .whereType<String>()
        .toSet();
    final heredados = movimientosVigentes
        .where(
          (m) =>
              m.id != excluirId &&
              m.fecha.isBefore(fin) &&
              !movimientosConLineas.contains(m.id),
        )
        .toList();
    final conKardex = InventarioMercaderias.desdeKardex(
      Kardex.de(lineas),
      nombres: {for (final m in mercaderias) m.id: m.nombre},
    );
    final historico = InventarioMercaderias.de(heredados, leer: leerMercaderia);
    return InventarioMercaderias.combinar(conKardex, historico);
  }

  InventarioMercaderias get inventario => inventarioHasta();

  int saldoDeMercaderia(String id, {DateTime? fecha, String? excluirId}) =>
      inventarioHasta(fecha: fecha, excluirId: excluirId).saldo(id);

  String? advertenciaDeCosto(
    String id,
    int costoCentavos, {
    DateTime? fecha,
    String? excluirId,
  }) {
    final saldo = saldoDeMercaderia(id, fecha: fecha, excluirId: excluirId);
    if (costoCentavos <= saldo) return null;
    return 'El costo supera el saldo registrado (${Formato.soles(saldo / 100)}). '
        'Revisa las compras; puedes continuar si la mercadería ya existía antes de usar la app.';
  }

  LibroDiario libroDiario({required DateTime desde, required DateTime hasta}) =>
      LibroDiario.armar(
        negocio: negocio,
        movimientos: movimientosVigentes,
        desde: desde,
        hasta: hasta,
        mercaderia: leerMercaderia,
        ajustes: ajustes,
        datos: LibroDiarioDatos(
          kardex: kardex,
          lineasAlmacen: lineasAlmacen,
          mercaderias: mercaderias,
        ),
      );
  bool _cargando = true;
  String? _error;

  // --- Filtros del historial (§4.4) ---
  Tipo? filtroTipo;
  String? filtroCategoriaId;
  MedioPago? filtroMedio;
  DateTimeRange? filtroRango;
  String filtroTexto = '';

  /// Rango de montos, en centavos; un extremo null = sin límite.
  ({int? min, int? max})? filtroMonto;
  String? filtroMontoEtiqueta;

  /// Sólo las operaciones por banco con voucher (true) o sin él (false).
  bool? filtroVoucher;

  /// Cómo se nombra el filtro de fecha en su botón: "Este mes" si vino de un
  /// período rápido; null si fue un rango a medida, y ahí se muestran las
  /// fechas.
  String? filtroRangoEtiqueta;

  // --- Valores recordados (§5, "valores por defecto") ---
  MedioPago ultimoMedio = MedioPago.efectivo;

  /// Si el último movimiento se registró con recibo: quien lo usa para todo
  /// no tiene que activarlo cada vez.
  bool reciboPorDefecto = false;
  String? ultimaCategoriaIngreso;
  String? ultimaCategoriaEgreso;

  /// El último movimiento registrado. La fila que le corresponde hace un
  /// destello verde al aparecer, para que se vea dónde quedó lo que acaba de
  /// anotarse en vez de tener que buscarlo en la lista.
  String? recienRegistrado;

  bool get cargando => _cargando;
  String? get error => _error;
  List<Movimiento> get movimientos => _movimientos;

  /// Datos que pertenecen a la apertura configurada y ya ocurrieron.
  List<Movimiento> get movimientosVigentes {
    final hoy = DateTime.now();
    final manana = DateTime(hoy.year, hoy.month, hoy.day + 1);
    final apertura = _negocio.inicioPeriodo;
    return _movimientos
        .where(
          (m) =>
              !m.eliminado &&
              m.fecha.isBefore(manana) &&
              (apertura == null || !m.fecha.isBefore(apertura)),
        )
        .toList();
  }

  bool get vacio => !_cargando && _movimientos.isEmpty;

  /// Los datos del negocio y los saldos con que abre el período.
  Negocio get negocio => _negocio;

  // --- La caja del día ---

  /// Los movimientos con que se llevaron al libro faltantes y sobrantes: no
  /// cuentan dentro de ninguna caja.
  Set<String> get _ajustes => {
    for (final j in _jornadas)
      if (j.ajusteId != null) j.ajusteId!,
  };
  Set<String> get ajustes => Set.unmodifiable(_ajustes);

  Jornada _enVivo(Jornada caja) =>
      caja.abierta ? caja.conTotales(movimientosDeCaja(caja)) : caja;

  /// Las cajas, de la más nueva a la más vieja. La abierta va con lo que
  /// entró y salió hasta este momento.
  List<Jornada> get cajas => [for (final j in _jornadas) _enVivo(j)];

  /// La caja abierta ahora, si hay una.
  Jornada? get cajaAbierta {
    for (final j in _jornadas) {
      if (j.abierta) return _enVivo(j);
    }
    return null;
  }

  Jornada? get ultimaCajaCerrada {
    for (final j in _jornadas) {
      if (!j.abierta) return j;
    }
    return null;
  }

  /// Los movimientos en efectivo de una caja, del primero al último.
  List<Movimiento> movimientosDeCaja(Jornada caja) =>
      caja.movimientosDe(_movimientos, ajustes: _ajustes);

  /// Cuántos billetes y monedas de cada uno debería haber en una caja.
  EstimadoCaja? estimadoDe(Jornada caja) =>
      EstimadoCaja.de(caja, movimientosDeCaja(caja));

  /// Las cajas de un período. El cajero ve sólo las de su ventana de días.
  ResumenCajas resumenCajas(PeriodoCajas periodo) {
    final p = permisos;
    if (p.esAdministrador) return ResumenCajas.de(cajas, periodo);
    final ahora = DateTime.now();
    return ResumenCajas.de(
      [
        for (final c in cajas)
          if (p.veFecha(c.abiertaEn, ahora)) c,
      ],
      periodo,
      ahora: ahora,
    );
  }

  /// Los períodos de «Tus cajas» que caben en lo que ve quien entró.
  List<PeriodoCajas> get periodosCajas {
    final p = permisos;
    if (!p.esCajero) return PeriodoCajas.values;
    return switch (p.ventana) {
      VentanaCajero.hoy => const [PeriodoCajas.hoy],
      VentanaCajero.semana => const [PeriodoCajas.hoy, PeriodoCajas.semana],
      VentanaCajero.mes => const [
        PeriodoCajas.hoy,
        PeriodoCajas.semana,
        PeriodoCajas.mes,
      ],
    };
  }

  /// El efectivo del negocio tal como se contó, o null si falta contarlo.
  FondoNegocio? get fondo => _fondo;

  /// Cuánto hay en la caja y cuánto guardado aparte, ahora. Null mientras no
  /// se cuente el efectivo del negocio.
  EfectivoNegocio? get efectivoNegocio {
    final fondo = _fondo;
    return fondo == null ? null : EfectivoNegocio.de(fondo, cajas);
  }

  /// Guarda el primer conteo del efectivo del negocio.
  Future<FondoNegocio> contarFondo(Conteo conteo, {required String usuario}) {
    _exigir(
      permisos.cuentaFondo,
      'El efectivo del negocio lo cuenta el administrador.',
    );
    return _conFondo(_repo.contarFondo(conteo: conteo, usuario: usuario));
  }

  /// Corrige el conteo del efectivo del negocio, si se contó mal.
  Future<FondoNegocio> corregirFondo(Conteo conteo, {required String usuario}) {
    _exigir(
      permisos.cuentaFondo,
      'El conteo del efectivo del negocio lo corrige el administrador.',
    );
    return _conFondo(_repo.corregirFondo(conteo: conteo, usuario: usuario));
  }

  Future<FondoNegocio> _conFondo(Future<FondoNegocio> guardando) async {
    final fondo = await guardando;
    _fondo = fondo;
    notifyListeners();
    return fondo;
  }

  /// Falta configurar el perfil: sin él no se puede emitir el Formato 1.1.
  bool get faltaPerfil => !_negocio.completo;

  Resumen get resumen => Resumen.de(
    _movimientos,
    saldoInicialCaja: _negocio.saldoInicialCaja,
    saldoInicialBanco: _negocio.saldoInicialBanco,
    inicioPeriodo: _negocio.inicioPeriodo,
  );

  /// Caja y bancos juntos, con el desglose por medio y los saldos renglón
  /// a renglón.
  LibroMayor get mayor => LibroMayor.armar(_movimientos, negocio: _negocio);

  /// Qué parte de la plata se mira en "Caja y bancos". Vive acá y no en la
  /// pantalla para que tocar "Caja (efectivo)" en el resumen lleve directo al
  /// efectivo, y para que el filtro siga puesto al volver a la sección.
  Bolsillo bolsillo = Bolsillo.todo;

  void verBolsillo(Bolsillo nuevo) {
    if (nuevo == bolsillo) return;
    bolsillo = nuevo;
    notifyListeners();
  }

  /// El historial ya filtrado. Un solo lugar donde se aplican los filtros,
  /// para que la lista y el contador de resultados nunca se contradigan.
  List<Movimiento> get historial {
    final texto = filtroTexto.trim().toLowerCase();
    // El cajero ve lo que registró él y sólo por los días que le dieron.
    final p = permisos;
    final ahora = DateTime.now();

    return _movimientos.where((m) {
      if (!p.alcanza(m, ahora)) return false;
      if (filtroTipo != null && m.tipo != filtroTipo) return false;
      if (filtroCategoriaId != null && m.categoriaId != filtroCategoriaId) {
        return false;
      }
      if (filtroMedio != null && m.medio != filtroMedio) return false;
      final voucher = filtroVoucher;
      if (voucher != null && (!m.enBanco || m.tieneVoucher != voucher)) {
        return false;
      }

      final monto = filtroMonto;
      if (monto != null) {
        if (monto.min != null && m.centavos < monto.min!) return false;
        if (monto.max != null && m.centavos > monto.max!) return false;
      }

      final rango = filtroRango;
      if (rango != null) {
        if (m.fecha.isBefore(rango.start)) return false;
        // `end` lo da el date picker a las 00:00, así que el último día
        // quedaría fuera si comparamos directo.
        final finExclusivo = DateTime(
          rango.end.year,
          rango.end.month,
          rango.end.day + 1,
        );
        if (!m.fecha.isBefore(finExclusivo)) return false;
      }

      // También se busca por los datos del voucher: el N° de operación es lo
      // primero que se tiene a mano cuando el banco pregunta por un pago.
      if (texto.isNotEmpty &&
          ![
            m.concepto,
            m.contraparte,
            m.documentoContraparte,
            m.numeroTransaccion,
            m.bancoTercero,
          ].any((t) => (t ?? '').toLowerCase().contains(texto))) {
        return false;
      }

      return true;
    }).toList();
  }

  bool get hayFiltrosActivos =>
      filtroTipo != null ||
      filtroCategoriaId != null ||
      filtroMedio != null ||
      filtroRango != null ||
      filtroMonto != null ||
      filtroVoucher != null ||
      filtroTexto.trim().isNotEmpty;

  void limpiarFiltros() {
    filtroTipo = null;
    filtroCategoriaId = null;
    filtroMedio = null;
    filtroRango = null;
    filtroRangoEtiqueta = null;
    filtroMonto = null;
    filtroMontoEtiqueta = null;
    filtroVoucher = null;
    filtroTexto = '';
    notifyListeners();
  }

  void aplicarFiltro({
    Tipo? tipo,
    String? categoriaId,
    MedioPago? medio,
    DateTimeRange? rango,
    String? rangoEtiqueta,
    String? texto,
    ({int? min, int? max})? monto,
    String? montoEtiqueta,
    bool limpiarMonto = false,
    bool limpiarTipo = false,
    bool limpiarCategoria = false,
    bool limpiarMedio = false,
    bool limpiarRango = false,
    bool? voucher,
    bool limpiarVoucher = false,
  }) {
    if (limpiarVoucher) {
      filtroVoucher = null;
    } else if (voucher != null) {
      filtroVoucher = voucher;
    }
    if (limpiarTipo) {
      filtroTipo = null;
    } else if (tipo != null) {
      filtroTipo = tipo;
    }
    if (limpiarCategoria) {
      filtroCategoriaId = null;
    } else if (categoriaId != null) {
      filtroCategoriaId = categoriaId;
    }
    if (limpiarMedio) {
      filtroMedio = null;
    } else if (medio != null) {
      filtroMedio = medio;
    }
    if (limpiarRango) {
      filtroRango = null;
      filtroRangoEtiqueta = null;
    } else if (rango != null) {
      filtroRango = rango;
      filtroRangoEtiqueta = rangoEtiqueta;
    }
    if (texto != null) filtroTexto = texto;
    if (limpiarMonto) {
      filtroMonto = null;
      filtroMontoEtiqueta = null;
    } else if (monto != null) {
      filtroMonto = monto;
      filtroMontoEtiqueta = montoEtiqueta;
    }
    notifyListeners();
  }

  Future<void> cargar() async {
    _cargando = true;
    _error = null;
    notifyListeners();
    try {
      // Las categorías propias primero: los movimientos que las usan tienen
      // que encontrarlas al dibujarse.
      Categoria.registrarPropias(await _repo.leerCategoriasPropias());
      _mercaderias = await _repo.leerMercaderias();
      _lineas = await _repo.leerLineasAlmacen();
      _movimientos = await _repo.listar();
      _anulados = await _repo.listarAnulados();
      _cierres = await _repo.leerCierres();
      _boletasDia = await _repo.leerBoletasDia();
      _usuarios = await _repo.leerUsuarios();
      _negocio = await _repo.leerNegocio();
      _jornadas = await _repo.leerJornadas();
      _fondo = await _repo.leerFondo();
    } catch (e) {
      _error = 'No pudimos abrir tus datos. $e';
    } finally {
      _cargando = false;
      notifyListeners();
    }
  }

  Future<void> guardarNegocio(Negocio negocio) async {
    _exigir(
      permisos.editaNegocio,
      'Solo el administrador cambia los datos del negocio.',
    );
    await _repo.guardarNegocio(negocio);
    _negocio = negocio;
    notifyListeners();
  }

  /// La ganancia que se sugiere al poner precios, en porcentaje.
  Future<void> cambiarMargenGanancia(int margen) async {
    _exigir(permisos.ponePrecio, _soloPrecio);
    if (margen == _negocio.margenGanancia) return;
    await guardarNegocio(_negocio.copiarCon(margenGanancia: margen));
  }

  /// Deja un nombre como responsable de caja de aquí en adelante.
  Future<void> usarTesorero(String nombre) async {
    final limpio = nombre.trim();
    if (limpio == _negocio.tesorero) return;
    await guardarNegocio(_negocio.copiarCon(tesorero: limpio));
  }

  /// Le da recibo a un movimiento que se guardó sin él.
  Future<Movimiento> emitirRecibo(
    Movimiento movimiento, {
    required String tesorero,
  }) async {
    final conRecibo = await _repo.emitirRecibo(movimiento, tesorero: tesorero);
    _movimientos = [
      for (final m in _movimientos) m.id == conRecibo.id ? conRecibo : m,
    ];
    notifyListeners();
    return conRecibo;
  }

  Future<Jornada> abrirCaja({
    required int apertura,
    required InicioCaja inicio,
    required String responsable,
    required String usuario,
    Conteo? conteo,
    int anterior = 0,
  }) async {
    final caja = await _repo.abrirCaja(
      apertura: apertura,
      inicio: inicio,
      responsable: responsable,
      usuario: usuario,
      conteo: conteo,
      anterior: anterior,
    );
    _jornadas = [caja, ..._jornadas];
    notifyListeners();
    return caja;
  }

  /// Cierra la caja abierta con lo que se contó. Los totales quedan fijos.
  Future<Jornada> cerrarCaja({
    required Conteo conteo,
    String supervisor = '',
    String observacion = '',
  }) async {
    final abierta = _jornadas.where((j) => j.abierta).firstOrNull;
    if (abierta == null) throw ArgumentError('No hay ninguna caja abierta.');
    final cerrada = abierta.cerrar(
      cerradaEn: DateTime.now(),
      movimientos: movimientosDeCaja(abierta),
      conteo: conteo,
      supervisor: supervisor,
      observacion: observacion,
    );
    await _repo.guardarCierre(cerrada);
    _reemplazarCaja(cerrada);
    return cerrada;
  }

  /// Lleva al libro el faltante o el sobrante de una caja cerrada.
  ///
  /// Un faltante sale como gasto (659 Otros gastos de gestión) y un sobrante
  /// entra como ingreso (7599 Otros ingresos de gestión): así el libro vuelve
  /// a decir lo mismo que el cajón. No pasa por [registrar] para no cambiar
  /// lo que el formulario recuerda del último movimiento.
  Future<Jornada> llevarDiferenciaAlLibro(Jornada caja) async {
    if (caja.abierta || caja.cuadra || caja.ajusteId != null) return caja;
    final faltante = caja.hayFaltante;
    final ajuste = await _repo.registrar(
      tipo: faltante ? Tipo.salio : Tipo.entro,
      centavos: caja.diferencia.abs(),
      categoriaId: faltante
          ? Categoria.otrosEgresos.id
          : Categoria.otrosIngresos.id,
      concepto:
          '${faltante ? 'Faltante' : 'Sobrante'} de la caja '
          'N° ${caja.numero} (cierre del ${Formato.fecha(caja.cerradaEn!)})',
      cuentaAsociada: faltante ? '659' : '7599',
      medio: MedioPago.efectivo,
      fecha: DateTime.now(),
      registradoPor: usuario,
    );
    _movimientos = [ajuste, ..._movimientos]
      ..sort((a, b) => b.fecha.compareTo(a.fecha));
    final conAjuste = caja.conAjuste(ajuste.id);
    await _repo.guardarAjuste(conAjuste);
    _reemplazarCaja(conAjuste);
    return conAjuste;
  }

  void _reemplazarCaja(Jornada caja) {
    _jornadas = [for (final j in _jornadas) j.id == caja.id ? caja : j];
    notifyListeners();
  }

  /// Agrega una categoría propia y la deja disponible en toda la app.
  Future<Categoria> agregarCategoria({
    required String etiqueta,
    required Tipo tipo,
    required String cuenta,
    bool afectoIgv = false,
  }) async {
    _exigir(
      permisos.creaCategorias,
      'Solo el administrador agrega categorías.',
    );
    final nueva = await _repo.agregarCategoria(
      etiqueta: etiqueta,
      tipo: tipo,
      cuenta: cuenta,
      afectoIgv: afectoIgv,
    );
    Categoria.registrarPropias([...Categoria.propias, nueva]);
    notifyListeners();
    return nueva;
  }

  Future<Movimiento> registrar({
    required Tipo tipo,
    required int centavos,
    required String categoriaId,
    required String concepto,
    required MedioPago medio,
    required DateTime fecha,
    String? contraparte,
    String? documentoContraparte,
    String? numeroTransaccion,
    String? bancoTercero,
    Vinculo vinculo = Vinculo.tercero,
    DocumentoPago documentoPago = DocumentoPago.factura,
    Situacion situacion = Situacion.cartera,
    String? rutaFoto,
    String? cuentaAsociada,
    bool? conIgv,
    bool conRecibo = false,
    String? tesorero,
    DetalleEfectivo? detalleEfectivo,
    String? mercaderiaId,
    int? costoCentavos,
    List<LineaNueva> lineas = const [],
    Comprobante? comprobante,
    bool exportacion = false,
    bool sinIgv = false,
    bool sinComprobante = false,
    List<ServicioVendido> servicios = const [],
    String? clienteFiado,
  }) async {
    _revisarPermisos(
      tipo: tipo,
      categoriaId: categoriaId,
      medio: medio,
      fecha: fecha,
    );
    // El efectivo entra y sale de la caja del día: sin una abierta no hay
    // dónde ponerlo. El formulario ya no deja seguir; esto es la segunda
    // barrera. Los ajustes de un cierre no pasan por acá.
    if (medio == MedioPago.efectivo && cajaAbierta == null) {
      throw ArgumentError(
        'La caja está cerrada: ábrela en "Arqueo de caja" para registrar en '
        'efectivo.',
      );
    }
    final nuevo = await _repo.registrar(
      tipo: tipo,
      centavos: centavos,
      categoriaId: categoriaId,
      concepto: concepto,
      medio: medio,
      fecha: fecha,
      contraparte: contraparte,
      documentoContraparte: documentoContraparte,
      numeroTransaccion: numeroTransaccion,
      bancoTercero: bancoTercero,
      vinculo: vinculo,
      documentoPago: documentoPago,
      situacion: situacion,
      rutaFoto: rutaFoto,
      cuentaAsociada: cuentaAsociada,
      conIgv: conIgv,
      conRecibo: conRecibo,
      tesorero: tesorero,
      detalleEfectivo: detalleEfectivo,
      mercaderiaId: mercaderiaId,
      costoCentavos: costoCentavos,
      lineas: lineas,
      comprobante: comprobante,
      exportacion: exportacion,
      sinIgv: sinIgv,
      sinComprobante: sinComprobante,
      servicios: servicios,
      clienteFiado: clienteFiado,
      registradoPor: usuario,
    );
    if (lineas.isNotEmpty) _lineas = await _repo.leerLineasAlmacen();

    // El fiado no es un medio para proponer la próxima vez: sólo se ofrece
    // al cobrar.
    if (medio != MedioPago.fiado) ultimoMedio = medio;
    reciboPorDefecto = conRecibo;
    if (tipo == Tipo.entro) {
      ultimaCategoriaIngreso = categoriaId;
    } else {
      ultimaCategoriaEgreso = categoriaId;
    }

    recienRegistrado = nuevo.id;
    _movimientos = [nuevo, ..._movimientos]
      ..sort((a, b) => b.fecha.compareTo(a.fecha));
    notifyListeners();
    return nuevo;
  }

  /// "Anular y volver a registrar": el original queda anulado y a la vista
  /// (en [anulados]), y el nuevo ocupa su lugar. Recibe lo mismo que
  /// [registrar], ya corregido.
  Future<Movimiento> corregir(
    Movimiento original, {
    required Tipo tipo,
    required int centavos,
    required String categoriaId,
    required String concepto,
    required MedioPago medio,
    required DateTime fecha,
    String? contraparte,
    String? documentoContraparte,
    String? numeroTransaccion,
    String? bancoTercero,
    Vinculo vinculo = Vinculo.tercero,
    DocumentoPago documentoPago = DocumentoPago.factura,
    Situacion situacion = Situacion.cartera,
    String? rutaFoto,
    String? cuentaAsociada,
    bool? conIgv,
    bool conRecibo = false,
    String? tesorero,
    DetalleEfectivo? detalleEfectivo,
    String? mercaderiaId,
    int? costoCentavos,
    List<LineaNueva> lineas = const [],
    Comprobante? comprobante,
    bool exportacion = false,
    bool sinIgv = false,
    bool sinComprobante = false,
    List<ServicioVendido> servicios = const [],
    String? clienteFiado,
  }) async {
    _exigir(permisos.anula, _soloAnula);
    if (medio == MedioPago.efectivo && cajaAbierta == null) {
      throw ArgumentError(
        'La caja está cerrada: ábrela en "Arqueo de caja" para registrar en '
        'efectivo.',
      );
    }
    final nuevo = await _repo.corregir(
      original,
      tipo: tipo,
      centavos: centavos,
      categoriaId: categoriaId,
      concepto: concepto,
      medio: medio,
      fecha: fecha,
      contraparte: contraparte,
      documentoContraparte: documentoContraparte,
      numeroTransaccion: numeroTransaccion,
      bancoTercero: bancoTercero,
      vinculo: vinculo,
      documentoPago: documentoPago,
      situacion: situacion,
      rutaFoto: rutaFoto,
      cuentaAsociada: cuentaAsociada,
      conIgv: conIgv,
      conRecibo: conRecibo,
      tesorero: tesorero,
      detalleEfectivo: detalleEfectivo,
      mercaderiaId: mercaderiaId,
      costoCentavos: costoCentavos,
      lineas: lineas,
      comprobante: comprobante,
      exportacion: exportacion,
      sinIgv: sinIgv,
      sinComprobante: sinComprobante,
      servicios: servicios,
      clienteFiado: clienteFiado,
      registradoPor: usuario,
    );
    _lineas = await _repo.leerLineasAlmacen();
    _anulados = await _repo.listarAnulados();
    recienRegistrado = nuevo.id;
    _movimientos = [
      nuevo,
      for (final m in _movimientos)
        if (m.id != original.id) m,
    ]..sort((a, b) => b.fecha.compareTo(a.fecha));
    notifyListeners();
    return nuevo;
  }

  /// Completa el voucher de un movimiento ya guardado: adjuntarlo después,
  /// cambiarlo, o anotar el N° de operación que faltaba. Lo demás del
  /// movimiento —monto, cuenta, fecha— no se toca: un libro no se reescribe.
  Future<Movimiento> completarVoucher(
    Movimiento movimiento, {
    String? rutaFoto,
    String? numeroTransaccion,
    String? bancoTercero,
    String? contraparte,
    String? documentoContraparte,
  }) async {
    String? limpio(String? t) =>
        t == null || t.trim().isEmpty ? null : t.trim();
    final actualizado = await _repo.editar(
      movimiento.copiarCon(
        rutaFoto: limpio(rutaFoto),
        numeroTransaccion: limpio(numeroTransaccion),
        bancoTercero: limpio(bancoTercero),
        contraparte: limpio(contraparte),
        documentoContraparte: limpio(documentoContraparte),
      ),
    );
    _movimientos = [
      for (final m in _movimientos) m.id == actualizado.id ? actualizado : m,
    ];
    notifyListeners();
    return actualizado;
  }

  /// Si ya hay otro movimiento por banco con ese N° de operación: lo más
  /// probable es que se esté anotando dos veces el mismo voucher.
  Movimiento? conNumeroDeOperacion(String numero, {String? salvoId}) {
    final buscado = numero.trim();
    if (buscado.isEmpty) return null;
    for (final m in _movimientos) {
      if (m.id != salvoId &&
          !m.eliminado &&
          m.enBanco &&
          m.numeroTransaccion?.trim() == buscado) {
        return m;
      }
    }
    return null;
  }

  /// Lo que el formulario ya no ofrece a cada rol, revisado otra vez antes
  /// de guardar: la pantalla no es la única barrera.
  void _revisarPermisos({
    required Tipo tipo,
    required String categoriaId,
    required MedioPago medio,
    required DateTime fecha,
  }) {
    final p = permisos;
    _exigir(
      p.usaCaja,
      'Tu usuario no registra plata: eso lo hacen el cajero y el '
      'administrador.',
    );
    _exigir(
      p.usaCategoria(Categoria.porId(categoriaId)),
      'Eso lo registra el administrador.',
    );
    _exigir(
      p.usaMedio(tipo, medio),
      'Los gastos se pagan en efectivo, con la plata de la caja.',
    );
    _exigir(
      p.cambiaFecha || _mismoDia(fecha, DateTime.now()),
      'Solo el administrador registra con otra fecha.',
    );
  }

  Future<void> eliminar(Movimiento m) async {
    _exigir(permisos.anula, _soloAnula);
    await _repo.eliminar(m);
    _movimientos = _movimientos.where((x) => x.id != m.id).toList();
    notifyListeners();
  }

  Future<void> deshacerEliminacion(Movimiento m) async {
    _exigir(permisos.anula, _soloAnula);
    final restaurado = await _repo.restaurar(m);
    _movimientos = [restaurado, ..._movimientos.where((x) => x.id != m.id)]
      ..sort((a, b) => b.fecha.compareTo(a.fecha));
    notifyListeners();
  }

  Future<bool> sincronizar() async {
    final huboSync = await _repo.sincronizar();
    if (huboSync) await cargar();
    return huboSync;
  }
}
