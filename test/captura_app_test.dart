@Tags(['captura'])
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mi_caja/core/tema.dart';
import 'package:mi_caja/datos/auth/autenticador_usuarios.dart';
import 'package:mi_caja/datos/local/evidencias.dart';
import 'package:mi_caja/datos/local/selector_voucher.dart';
import 'package:mi_caja/datos/ocr/lector_voucher.dart';
import 'package:mi_caja/datos/repositorio/repositorio_demo.dart';
import 'package:mi_caja/datos/repositorio/repositorio_movimientos.dart';
import 'package:mi_caja/dominio/boleta_dia.dart';
import 'package:mi_caja/dominio/categoria.dart';
import 'package:mi_caja/dominio/efectivo.dart';
import 'package:mi_caja/dominio/enums.dart';
import 'package:mi_caja/dominio/fondo.dart';
import 'package:mi_caja/dominio/igv.dart';
import 'package:mi_caja/dominio/jornada.dart';
import 'package:mi_caja/dominio/movimiento.dart';
import 'package:mi_caja/dominio/negocio.dart';
import 'package:mi_caja/dominio/pcge.dart';
import 'package:mi_caja/dominio/servicio.dart';
import 'package:mi_caja/dominio/usuario.dart';
import 'package:mi_caja/estado/estado_caja.dart';
import 'package:mi_caja/ui/inicio.dart';
import 'package:mi_caja/ui/inventario/inventario_ventana.dart';
import 'package:mi_caja/ui/shell/encabezado.dart';
import 'package:mi_caja/ui/widgets/selector_producto.dart';
import 'package:mi_caja/ui/login/login_pagina.dart';
import 'package:mi_caja/ui/negocio/logo_negocio.dart';
import 'package:mi_caja/ui/negocio/negocio_pagina.dart';
import 'package:provider/provider.dart';

/// Fotos de la app entera —no de piezas sueltas— para mirar cómo quedó cada
/// pantalla sin compilar: el login, el resumen, caja y bancos, el menú
/// plegado y las ventanas de registro y de datos del negocio.
///
/// Igual que `captura_test.dart`, no corre de rutina:
///
///   flutter test test/captura_app_test.dart --tags captura --run-skipped
///
/// El límite de repintado envuelve a toda la app, no a la página: así la
/// foto incluye lo que se abre encima (diálogos, menús), que vive en el
/// `Overlay` del navegador.

/// El voucher de prueba (`test/recursos/voucher_prueba.png`), sin cámara ni
/// diálogo de archivos.
class _SelectorDePrueba implements SelectorVoucher {
  _SelectorDePrueba({this.camara = false});

  final bool camara;
  final archivo = ArchivoVoucher(
    bytes: File('test/recursos/voucher_prueba.png').readAsBytesSync(),
    extension: 'png',
  );

  @override
  bool get puedeTomarFoto => camara;

  @override
  Future<ArchivoVoucher?> tomarFoto() async => archivo;

  @override
  Future<ArchivoVoucher?> elegirArchivo() async => archivo;
}

/// Lo que el lector de Windows devolvió con esa imagen.
class _LectorDePrueba implements LectorTexto {
  @override
  Future<String> leer(Uint8List imagen, String extension) async => '''
Constancia de transferencia
Operacion exitosa
Monto transferido
S/ 1,250.50
Fecha
N de operacion
Cliente
Banco de origen
Comision
15/10/2026 10:38
04512378
Fernandez E.I.R.L.
BCP
S/ 0.00''';
}

/// Para que la miniatura del voucher salga en la foto: la imagen se decodifica
/// fuera del reloj falso de la prueba.
Future<void> _precargarVoucher(WidgetTester tester, Finder dentro) async {
  final selector = SelectorVoucher.instancia as _SelectorDePrueba;
  await tester.runAsync(
    () => precacheImage(
      MemoryImage(selector.archivo.bytes),
      tester.element(dentro),
    ),
  );
  await tester.pump();
}

void _usarVoucherDePrueba({bool camara = false}) {
  AlmacenEvidencias.instancia = AlmacenEnMemoria();
  SelectorVoucher.instancia = _SelectorDePrueba(camara: camara);
  LectorVoucher.instancia = _LectorDePrueba();
}

/// Un repositorio en memoria: la app se arma igual que la de verdad, pero sin
/// SQLite, que en las pruebas de widgets no responde.
class _RepositorioEnMemoria extends RepositorioDemo {
  _RepositorioEnMemoria(
    this._datos,
    this._negocio, {
    List<Jornada>? cajas,
    this.fondo,
  }) : _cajas = [...?cajas];

  /// De la más vieja a la más nueva.
  final List<Jornada> _cajas;
  FondoNegocio? fondo;

  @override
  Future<FondoNegocio?> leerFondo() async => fondo;

  @override
  Future<FondoNegocio> contarFondo({
    required Conteo conteo,
    required String usuario,
  }) async => fondo = FondoNegocio(
    conteo: conteo,
    contadoEn: DateTime.now(),
    usuario: usuario,
  );

  @override
  Future<FondoNegocio> corregirFondo({
    required Conteo conteo,
    required String usuario,
  }) async =>
      fondo = fondo!.corregir(conteo, usuario: usuario, en: DateTime.now());

  final List<Movimiento> _datos;
  Negocio _negocio;

  @override
  Future<Negocio> leerNegocio() async => _negocio;

  @override
  Future<List<Categoria>> leerCategoriasPropias() async => const [];

  @override
  Future<List<Jornada>> leerJornadas() async => List.of(_cajas.reversed);

  @override
  Future<Jornada> abrirCaja({
    required int apertura,
    required InicioCaja inicio,
    required String responsable,
    required String usuario,
    Conteo? conteo,
    int anterior = 0,
  }) async {
    final caja = Jornada(
      id: 'caja-${_cajas.length + 1}',
      numero: _cajas.length + 1,
      abiertaEn: DateTime.now(),
      apertura: apertura,
      conteoApertura: conteo,
      inicio: inicio,
      anterior: anterior,
      responsable: responsable,
      usuario: usuario,
      negocio: _negocio.razonSocial,
      documento: _negocio.documento,
    );
    _cajas.add(caja);
    return caja;
  }

  @override
  Future<void> guardarCierre(Jornada caja) async =>
      _cajas[_cajas.indexWhere((c) => c.id == caja.id)] = caja;

  @override
  Future<void> guardarNegocio(Negocio negocio) async => _negocio = negocio;

  @override
  Future<List<Movimiento>> listar({Cuenta? cuenta}) async => [
    for (final m in _datos)
      if (cuenta == null || m.cuenta == cuenta) m,
  ]..sort((a, b) => b.fecha.compareTo(a.fecha));

  /// Las boletas de los datos de ejemplo también cuentan para el número que
  /// sigue.
  @override
  Future<BoletaDia> guardarBoletaDia(
    String serie,
    BoletaDia Function(int numero, List<BoletaDia> existentes) construir,
  ) {
    var tope = 0;
    for (final m in _datos) {
      if (m.docSerie != serie) continue;
      final n = int.tryParse(m.docNumero ?? '') ?? 0;
      if (n > tope) tope = n;
    }
    return super.guardarBoletaDia(serie, (n, ya) => construir(n + tope, ya));
  }
}

/// Un mes parecido al del libro de prueba: ventas en efectivo y por Yape, una
/// venta grande por transferencia, pagos con tarjeta, Yape y transferencia.
/// Las fechas van hacia atrás desde hoy para que siempre caigan en el mes.
List<Movimiento> _datos() {
  final hoy = DateTime.now();
  var n = 0;
  Movimiento m(
    int haceDias,
    Tipo tipo,
    int centavos,
    String categoria,
    MedioPago medio, {
    String concepto = '',
    String? quien,
  }) {
    n++;
    final fecha = DateTime(hoy.year, hoy.month, hoy.day - haceDias, 10 + n);
    return Movimiento(
      id: 'm$n',
      numero: n,
      tipo: tipo,
      centavos: centavos,
      categoriaId: categoria,
      concepto: concepto,
      medio: medio,
      fecha: fecha,
      creadoEn: fecha,
      actualizadoEn: fecha,
      contraparte: quien,
      sync: EstadoSync.local,
    );
  }

  return [
    m(
      16,
      Tipo.entro,
      3000000,
      'ventas',
      MedioPago.transferencia,
      concepto: 'Venta al por mayor',
      quien: 'Comercial Andina EIRL',
    ),
    m(9, Tipo.entro, 9000, 'ventas', MedioPago.yape, concepto: 'Zapatos'),
    m(8, Tipo.entro, 9000, 'ventas', MedioPago.efectivo),
    m(8, Tipo.entro, 1000, 'ventas', MedioPago.efectivo),
    m(
      5,
      Tipo.entro,
      100000,
      'cobros_fiado',
      MedioPago.efectivo,
      concepto: 'Abastecimiento',
      quien: 'Bodega Santa Rosa',
    ),
    m(
      5,
      Tipo.salio,
      50000,
      'mercaderia',
      MedioPago.transferencia,
      quien: 'Distribuidora El Sol SAC',
    ),
    m(
      3,
      Tipo.salio,
      500000,
      'suministros',
      MedioPago.yape,
      concepto: 'Suministros de oficina',
    ),
    m(
      2,
      Tipo.salio,
      800000,
      'proveedores',
      MedioPago.tarjeta,
      quien: 'Textiles del Norte SA',
    ),
  ];
}

/// Lo de [_datos] más lo nuevo: ventas fiadas con sus pagos (Rosa debe una
/// parte, Juan todo, Carmen ya pagó), tres ventas chicas de hoy sin
/// comprobante que esperan su boleta del día y una venta de servicios.
List<Movimiento> _datosConFiado() {
  final hoy = DateTime.now();
  var n = 100;
  Movimiento m(
    int haceDias,
    int hora,
    int minuto,
    int centavos,
    MedioPago medio, {
    String categoria = 'ventas',
    String? fiadoA,
    bool sinComprobante = false,
    List<ServicioVendido> servicios = const [],
    String? nombre,
  }) {
    n++;
    final fecha = DateTime(
      hoy.year,
      hoy.month,
      hoy.day - haceDias,
      hora,
      minuto,
    );
    final venta = categoria == 'ventas';
    final boleta = venta && !sinComprobante;
    return Movimiento(
      id: 'f$n',
      numero: n,
      tipo: Tipo.entro,
      centavos: centavos,
      categoriaId: categoria,
      concepto: '',
      medio: medio,
      fecha: fecha,
      creadoEn: fecha,
      actualizadoEn: fecha,
      cuentaAsociada: Categoria.porId(categoria).cuentaAsociada,
      igvCentavos: venta ? Igv.desagregar(centavos).igv : 0,
      contraparte: fiadoA,
      clienteFiado: fiadoA,
      numeroTransaccion: medio == MedioPago.yape ? '0${n}48' : null,
      sinComprobante: sinComprobante,
      servicios: servicios,
      mercaderiaNombre: nombre,
      costoCentavos: servicios.isEmpty ? null : 0,
      numeroBoleta: boleta ? n - 90 : null,
      docTipo: boleta ? '03' : null,
      docSerie: boleta ? 'B001' : null,
      docNumero: boleta ? '${n - 90}' : null,
      sync: EstadoSync.local,
    );
  }

  return [
    ..._datos(),
    m(
      6,
      16,
      20,
      4500,
      MedioPago.fiado,
      fiadoA: 'Carmen Díaz',
      nombre: 'Leche evaporada 400 g y 5 más',
    ),
    m(
      2,
      18,
      5,
      4500,
      MedioPago.efectivo,
      categoria: 'cobros_fiado',
      fiadoA: 'Carmen Díaz',
    ),
    m(
      3,
      10,
      15,
      2360,
      MedioPago.fiado,
      fiadoA: 'Rosa Quispe',
      nombre: 'Arroz extra 5 kg',
    ),
    m(
      1,
      17,
      40,
      1000,
      MedioPago.efectivo,
      categoria: 'cobros_fiado',
      fiadoA: 'Rosa Quispe',
    ),
    m(
      1,
      19,
      10,
      850,
      MedioPago.fiado,
      fiadoA: 'Juan Pérez',
      nombre: 'Atún en lata 170 g y Fideos tallarín 500 g',
    ),
    m(
      0,
      8,
      20,
      250,
      MedioPago.efectivo,
      sinComprobante: true,
      nombre: 'Galletas de soda',
    ),
    m(
      0,
      9,
      5,
      400,
      MedioPago.yape,
      sinComprobante: true,
      nombre: 'Azúcar rubia 1 kg',
    ),
    m(
      0,
      9,
      40,
      1240,
      MedioPago.fiado,
      fiadoA: 'Rosa Quispe',
      nombre: 'Aceite vegetal 1 L y Azúcar rubia 1 kg',
    ),
    m(
      0,
      11,
      30,
      150,
      MedioPago.efectivo,
      sinComprobante: true,
      nombre: 'Galletas de soda',
    ),
    m(
      0,
      12,
      10,
      7080,
      MedioPago.yape,
      nombre: 'Instalación de terma y Flete',
      servicios: const [
        ServicioVendido(descripcion: 'Instalación de terma', importe: 5000),
        ServicioVendido(descripcion: 'Flete', importe: 1000),
      ],
    ),
  ];
}

final _negocio = Negocio(
  razonSocial: 'LIBERTAD SA',
  documento: '11902816511',
  direccion: 'Calle Industrial 2429 - Trujillo',
  entidadFinanciera: 'BCP',
  cuentaCorriente: '193-2468101-0-12',
  saldoInicialCaja: 4000000,
  saldoInicialBanco: 300000,
  inicioPeriodo: DateTime(DateTime.now().year, DateTime.now().month),
  tesorero: 'Ana Ruiz',
);

/// El efectivo del negocio, contado antes de la primera caja: cinco de
/// S/ 100 y diez de S/ 50.
FondoNegocio _fondo() => FondoNegocio(
  conteo: const Conteo({10000: 5, 5000: 10}),
  contadoEn: DateTime.now().subtract(const Duration(days: 4)),
  usuario: 'usuario',
);

/// Una caja abierta desde temprano, para poder registrar en efectivo.
List<Jornada> _unaCajaAbierta() => [
  Jornada(
    id: 'c1',
    numero: 1,
    abiertaEn: DateTime.now().subtract(const Duration(hours: 3)),
    apertura: 10000,
    conteoApertura: const Conteo({10000: 1}),
    inicio: InicioCaja.primera,
    responsable: 'Ana Ruiz',
    usuario: 'usuario',
  ),
];

/// La bodega de las capturas: uno sin precio (lo pone el administrador),
/// uno sin stock y uno con el precio debajo del costo más el IGV.
/// costoTotal: sin IGV, de todo lo que hay. precioVenta: con IGV, por und.
const _bodega = [
  ProductoPorImportar(
    nombre: 'Arroz extra 5 kg',
    codigo: 'AR05',
    cantidad: 24000,
    costoTotal: 44400,
    precioVenta: 2590,
  ),
  ProductoPorImportar(
    nombre: 'Aceite vegetal 1 L',
    codigo: 'AC01',
    cantidad: 30000,
    costoTotal: 21600,
    precioVenta: 1050,
  ),
  ProductoPorImportar(
    nombre: 'Azúcar rubia 1 kg',
    codigo: 'AZ01',
    cantidad: 40000,
    costoTotal: 12400,
    precioVenta: 420,
  ),
  ProductoPorImportar(
    nombre: 'Leche evaporada 400 g',
    codigo: 'LE04',
    cantidad: 48000,
    costoTotal: 15840,
    precioVenta: 450,
  ),
  ProductoPorImportar(
    nombre: 'Fideos tallarín 500 g',
    codigo: 'FI05',
    cantidad: 60000,
    costoTotal: 12600,
    precioVenta: 300,
  ),
  ProductoPorImportar(
    nombre: 'Atún en lata 170 g',
    codigo: 'AT17',
    cantidad: 36000,
    costoTotal: 17280,
    precioVenta: 690,
  ),
  ProductoPorImportar(
    nombre: 'Gaseosa 1.5 L',
    codigo: 'GA15',
    precioVenta: 750,
  ),
  ProductoPorImportar(
    nombre: 'Detergente 1 kg',
    codigo: 'DE01',
    cantidad: 15000,
    costoTotal: 9600,
  ),
  ProductoPorImportar(
    nombre: 'Galletas de soda',
    codigo: 'GS01',
    cantidad: 100000,
    costoTotal: 9000,
    precioVenta: 100,
  ),
  ProductoPorImportar(
    nombre: 'Papel higiénico x4',
    codigo: 'PH04',
    cantidad: 20000,
    costoTotal: 9800,
    precioVenta: 650,
  ),
  ProductoPorImportar(
    nombre: 'Jabón de lavar',
    codigo: 'JA01',
    cantidad: 25000,
    costoTotal: 6000,
    precioVenta: 350,
  ),
  ProductoPorImportar(
    nombre: 'Huevos x 15',
    codigo: 'HU15',
    cantidad: 12000,
    costoTotal: 9360,
    precioVenta: 1090,
  ),
];

final _lienzo = GlobalKey();

Widget _app(
  Widget inicio, {
  Negocio? negocio,
  List<Movimiento>? datos,
  List<Jornada>? cajas,
  FondoNegocio? fondo,
  // Uno ya preparado (con usuarios y productos), en vez del de siempre.
  RepositorioMovimientos? repo,
}) {
  return RepaintBoundary(
    key: _lienzo,
    child: ChangeNotifierProvider(
      create: (_) => EstadoCaja(
        repo ??
            _RepositorioEnMemoria(
              datos ?? _datos(),
              negocio ?? _negocio,
              cajas: cajas,
              fondo: fondo ?? (cajas == null ? null : _fondo()),
            ),
      ),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: construirTema(),
        locale: const Locale('es', 'PE'),
        supportedLocales: const [Locale('es', 'PE'), Locale('es')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: inicio,
      ),
    ),
  );
}

Future<void> _cargarFuentes() async {
  Future<void> familia(String nombre, List<String> rutas) async {
    final cargador = FontLoader(nombre);
    for (final ruta in rutas) {
      cargador.addFont(
        File(ruta).readAsBytes().then((b) => ByteData.sublistView(b)),
      );
    }
    await cargador.load();
  }

  await familia('Jakarta', [
    'assets/fonts/PlusJakartaSans-Regular.ttf',
    'assets/fonts/PlusJakartaSans-Medium.ttf',
    'assets/fonts/PlusJakartaSans-SemiBold.ttf',
    'assets/fonts/PlusJakartaSans-Bold.ttf',
    'assets/fonts/PlusJakartaSans-ExtraBold.ttf',
  ]);

  // Sin esto los íconos salen como cuadraditos vacíos. La ruta del SDK cambia
  // de máquina en máquina, así que si no está, se sigue sin ellos.
  for (final base in const [r'C:\SDK\flutter', r'C:\flutter']) {
    final carpeta = Directory('$base/bin/cache/artifacts/material_fonts');
    if (!await carpeta.exists()) continue;
    final fuentes = await carpeta
        .list()
        .where((e) => e.path.toLowerCase().contains('materialicons'))
        .toList();
    if (fuentes.isNotEmpty) {
      await familia('MaterialIcons', [fuentes.first.path]);
    }
    break;
  }
}

Future<void> _capturar(WidgetTester tester, String nombre) async {
  final limite =
      _lienzo.currentContext!.findRenderObject()! as RenderRepaintBoundary;

  // Las pruebas pintan las sombras como bloques grises. Para la foto, las de
  // verdad; al terminar se dejan como estaban, que la prueba lo revisa.
  debugDisableShadows = false;
  _repintar(limite);
  await tester.pump();

  // `runAsync` es obligatorio: `toImage` se resuelve en el hilo de rasterizado
  // y, dentro del reloj falso de las pruebas, esa promesa nunca llega.
  await tester.runAsync(() async {
    final imagen = await limite.toImage(pixelRatio: 1);
    final bytes = await imagen.toByteData(format: ui.ImageByteFormat.png);
    imagen.dispose();

    final salida = Directory(Platform.environment['CAPTURAS'] ?? 'capturas');
    if (!await salida.exists()) await salida.create(recursive: true);
    await File('${salida.path}/$nombre.png')
        .writeAsBytes(bytes!.buffer.asUint8List());
  });

  debugDisableShadows = true;
  _repintar(limite);
  await tester.pump();
}

void _repintar(RenderObject objeto) {
  objeto.markNeedsPaint();
  objeto.visitChildren(_repintar);
}

/// Los personajes animan en bucle: `pumpAndSettle` no terminaría nunca, así
/// que se avanza el reloj a mano hasta que todo entró.
/// Un logo de muestra para la bodega: una tiendita con su toldo naranja
/// sobre un círculo verde. Lo dibuja la prueba y pasa por lo mismo que uno
/// subido: queda en PNG de hasta 360 px.
Future<Uint8List> _logoDeMuestra() async {
  const lado = 400;
  Paint pintura(int color) => Paint()..color = Color(color);
  final grabadora = ui.PictureRecorder();
  final lienzo = Canvas(grabadora);
  lienzo.drawCircle(const Offset(200, 200), 192, pintura(0xFF1F6F5C));
  // El toldo, con sus ondas.
  lienzo.drawRRect(
    RRect.fromLTRBR(92, 112, 308, 158, const Radius.circular(12)),
    pintura(0xFFF47A26),
  );
  for (var i = 0; i < 4; i++) {
    lienzo.drawCircle(Offset(119 + i * 54.0, 158), 27, pintura(0xFFF47A26));
  }
  // La tienda: sus dos ventanas y la puerta.
  lienzo.drawRect(const Rect.fromLTRB(110, 196, 290, 296), pintura(0xFFFFFFFF));
  lienzo.drawRect(const Rect.fromLTRB(126, 212, 168, 248), pintura(0xFFFFE2CC));
  lienzo.drawRect(const Rect.fromLTRB(232, 212, 274, 248), pintura(0xFFFFE2CC));
  lienzo.drawRect(const Rect.fromLTRB(180, 226, 220, 296), pintura(0xFF1F6F5C));
  final imagen = await grabadora.endRecording().toImage(lado, lado);
  final datos = await imagen.toByteData(format: ui.ImageByteFormat.png);
  imagen.dispose();
  return LogoNegocio.preparar(datos!.buffer.asUint8List());
}

/// Las imágenes se decodifican en tiempo real, fuera del reloj de la
/// prueba: se deja el logo listo antes de mostrarlo, para que salga en la
/// foto.
Future<void> _precargar(WidgetTester tester, Uint8List logo) async {
  await tester.runAsync(
    () => precacheImage(MemoryImage(logo), tester.element(find.byType(Inicio))),
  );
  await tester.pump();
}

Future<void> _esperar(WidgetTester tester, {int pasos = 50}) async {
  for (var i = 0; i < pasos; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void _tamano(WidgetTester tester, Size tamano) {
  tester.view.physicalSize = tamano;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await initializeDateFormatting('es_PE');
    await _cargarFuentes();
    Pcge.cargarDeTexto(File('assets/pcge.json').readAsStringSync());
  });

  const escritorio = Size(1366, 860);
  final inicio = Inicio(usuario: 'usuario', onSalir: () {});

  testWidgets('login en escritorio', (tester) async {
    _tamano(tester, const Size(1280, 720));
    await tester.pumpWidget(
      _app(
        LoginPagina(
          autenticador: AutenticadorUsuarios(
            RepositorioDemo().verificarUsuario,
          ),
          onEntrar: (_, _) {},
        ),
      ),
    );
    await _esperar(tester);
    await _capturar(tester, 'app-login');
  });

  testWidgets('login en el celular', (tester) async {
    _tamano(tester, const Size(390, 844));
    await tester.pumpWidget(
      _app(
        LoginPagina(
          autenticador: AutenticadorUsuarios(
            RepositorioDemo().verificarUsuario,
          ),
          onEntrar: (_, _) {},
        ),
      ),
    );
    await _esperar(tester);
    await _capturar(tester, 'app-login-celular');
  });

  testWidgets('resumen en escritorio', (tester) async {
    _tamano(tester, escritorio);
    await tester.pumpWidget(_app(inicio));
    await _esperar(tester);
    await _capturar(tester, 'app-resumen');
  });

  testWidgets('caja y bancos en escritorio', (tester) async {
    _tamano(tester, const Size(1366, 1320));
    await tester.pumpWidget(_app(inicio));
    await _esperar(tester, pasos: 10);
    await tester.tap(find.text('Caja y bancos'));
    await _esperar(tester);
    await _capturar(tester, 'app-caja-y-bancos');

    // Con un medio elegido: sólo Yape / Plin, con su propio saldo.
    await tester.tap(find.widgetWithText(ChoiceChip, 'Yape / Plin'));
    await _esperar(tester, pasos: 20);
    await _capturar(tester, 'app-caja-y-bancos-yape');
  });

  testWidgets('menú plegado', (tester) async {
    _tamano(tester, escritorio);
    await tester.pumpWidget(_app(inicio));
    await _esperar(tester, pasos: 10);
    await tester.tap(find.byTooltip('Ocultar el menú (Ctrl+B)'));
    await _esperar(tester);
    await _capturar(tester, 'app-menu-plegado');
  });

  testWidgets('ventana de entró', (tester) async {
    _tamano(tester, escritorio);
    await tester.pumpWidget(_app(inicio));
    await _esperar(tester, pasos: 10);
    await tester.tap(find.text('Entró'));
    await _esperar(tester, pasos: 20);
    // Las ventas van por «Atender»: aquí entra lo que no es una venta.
    await tester.enterText(find.byType(TextField).first, '1180');
    await tester.tap(find.widgetWithText(ChoiceChip, 'Cobros de fiado'));
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'app-registro-entro');
  });

  testWidgets('ventana de salió', (tester) async {
    _tamano(tester, escritorio);
    await tester.pumpWidget(_app(inicio));
    await _esperar(tester, pasos: 10);
    await tester.tap(find.text('Salió'));
    await _esperar(tester, pasos: 20);
    await _capturar(tester, 'app-registro-salio');
  });

  testWidgets('pie del registro en el celular', (tester) async {
    _tamano(tester, const Size(390, 1500));
    await tester.pumpWidget(_app(inicio));
    await _esperar(tester, pasos: 10);
    await tester.tap(find.text('Entró'));
    await _esperar(tester, pasos: 20);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Yape / Plin'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Cobros de fiado'));
    await tester.enterText(find.byType(TextField).first, '50');
    await tester.ensureVisible(find.text('Recibo interno'));
    await tester.tap(find.text('Recibo interno'));
    await _esperar(tester, pasos: 10);

    expect(find.text('Atrás'), findsOneWidget);
    await tester.tap(find.text('Continuar'));
    await _esperar(tester, pasos: 10);
    // Por Yape pasa por el voucher antes del recibo.
    expect(find.text('Datos del voucher'), findsOneWidget);
    await tester.enterText(
      find.byWidgetPredicate(
        (w) =>
            w is TextField &&
            (w.decoration?.hintText ?? '').startsWith('El número del voucher'),
      ),
      '04512378',
    );
    await tester.ensureVisible(find.text('Continuar'));
    await tester.tap(find.text('Continuar'));
    await _esperar(tester, pasos: 10);
    expect(find.text('Atrás'), findsOneWidget);
    expect(find.text('Guardar'), findsOneWidget);
    expect(find.byTooltip('Guardar e imprimir'), findsOneWidget);
    await _capturar(tester, 'app-registro-celular-pie');
  });

  testWidgets('ventana de datos del negocio', (tester) async {
    _tamano(tester, escritorio);
    await tester.pumpWidget(_app(inicio));
    await _esperar(tester, pasos: 10);
    await tester.tap(find.text('usuario'));
    await _esperar(tester, pasos: 10);
    await tester.tap(find.text('Datos del negocio'));
    await _esperar(tester, pasos: 20);
    await _capturar(tester, 'app-negocio');
  });

  // --- Bloque 1: logo, promedio ponderado y nota de venta ---

  testWidgets('datos del negocio: el logo y el promedio ponderado', (
    tester,
  ) async {
    final logo = (await tester.runAsync(_logoDeMuestra))!;
    _tamano(tester, escritorio);
    await tester.pumpWidget(
      _app(inicio, negocio: _negocio.copiarCon(logo: logo)),
    );
    await _esperar(tester, pasos: 10);
    await _precargar(tester, logo);
    await tester.tap(find.text('usuario'));
    await _esperar(tester, pasos: 10);
    await tester.tap(find.text('Datos del negocio'));
    await _esperar(tester, pasos: 20);
    await _capturar(tester, 'negocio-logo');

    await tester.drag(
      find.descendant(
        of: find.byType(NegocioPagina),
        matching: find.byType(SingleChildScrollView),
      ),
      const Offset(0, -2000),
    );
    await _esperar(tester, pasos: 20);
    await _capturar(tester, 'negocio-valuacion');
  });

  testWidgets('resumen en el celular', (tester) async {
    _tamano(tester, const Size(390, 1500));
    await tester.pumpWidget(_app(inicio));
    await _esperar(tester);
    await _capturar(tester, 'app-resumen-celular');
  });

  testWidgets('caja y bancos en el celular', (tester) async {
    _tamano(tester, const Size(390, 1900));
    await tester.pumpWidget(_app(inicio));
    await _esperar(tester, pasos: 10);
    await tester.tap(find.byTooltip('Secciones'));
    await _esperar(tester, pasos: 20);
    await tester.tap(find.text('Caja y bancos'));
    await _esperar(tester);
    await _capturar(tester, 'app-caja-y-bancos-celular');
  });

  for (final (seccion, archivo) in const [
    ('Historial', 'app-historial'),
    ('Reportes', 'app-reportes'),
    ('Formatos oficiales', 'app-formatos'),
  ]) {
    testWidgets('$seccion en escritorio', (tester) async {
      _tamano(tester, escritorio);
      await tester.pumpWidget(_app(inicio));
      await _esperar(tester, pasos: 10);
      await tester.tap(find.text(seccion));
      await _esperar(tester);
      await _capturar(tester, archivo);
    });
  }

  // Una laptop con el texto de Windows al 150%: 1400×900 píxeles son unos
  // 933×600 lógicos. Es el caso más apretado del escritorio.
  testWidgets('resumen con el texto al 150%', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(inicio));
    await _esperar(tester, pasos: 10);
    await tester.tap(find.text('Caja y bancos'));
    await _esperar(tester);
    await _capturar(tester, 'app-150-caja-y-bancos');
    await tester.tap(find.text('Resumen'));
    await _esperar(tester);
    await _capturar(tester, 'app-150-resumen');
  });

  // --- Los ajustes del formulario ---

  Finder buscador(String inicio) => find.byWidgetPredicate(
    (w) => w is TextField && (w.decoration?.hintText ?? '').startsWith(inicio),
  );

  testWidgets('entró: las cuatro categorías y los seis medios', (tester) async {
    _tamano(tester, escritorio);
    await tester.pumpWidget(_app(inicio));
    await _esperar(tester, pasos: 10);
    await tester.tap(find.text('Entró'));
    await _esperar(tester, pasos: 20);
    await tester.enterText(find.byType(TextField).first, '300');
    await tester.tap(find.widgetWithText(ChoiceChip, 'Otros'));
    await _esperar(tester, pasos: 10);
    await tester.enterText(buscador('Escribe y elige'), 'alquiler');
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'app-entro-otros-buscando');
    await tester.tap(find.text('754').first);
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'app-entro-otros-elegida');
  });

  testWidgets('entró: 2,000 en efectivo no se guarda', (tester) async {
    _tamano(tester, escritorio);
    await tester.pumpWidget(_app(inicio, cajas: _unaCajaAbierta()));
    await _esperar(tester, pasos: 10);
    await tester.tap(find.text('Entró'));
    await _esperar(tester, pasos: 20);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Efectivo'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Cobros de fiado'));
    await tester.enterText(find.byType(TextField).first, '2000');
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'app-entro-2000-efectivo');
  });

  testWidgets('salió: fichas, "Otra" y el "+"', (tester) async {
    _tamano(tester, escritorio);
    await tester.pumpWidget(_app(inicio));
    await _esperar(tester, pasos: 10);
    await tester.tap(find.text('Salió'));
    await _esperar(tester, pasos: 20);
    await _capturar(tester, 'app-salio-categorias');
    await tester.tap(find.byTooltip('Agregar una categoría nueva'));
    await _esperar(tester, pasos: 20);
    expect(find.text('El monto trae IGV'), findsOneWidget);
    await tester.enterText(buscador('Ej. Movilidad'), 'Movilidad');
    await tester.enterText(buscador('Escribe y elige, ej. tr'), 'transporte');
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'app-nueva-categoria');
  });

  // --- Comprobantes, pasos, historial, arqueo y filtros ---

  /// Una venta con recibo y boleta. `nueva`: con su comprobante B001 de
  /// ahora, que se imprime como nota de venta; si no, una de antes del
  /// inventario, de control interno.
  Movimiento conPapeles({bool nueva = false}) {
    final hoy = DateTime.now();
    final fecha = DateTime(hoy.year, hoy.month, hoy.day, 11);
    return Movimiento(
      id: 'papeles',
      numero: 9,
      tipo: Tipo.entro,
      centavos: 10240,
      categoriaId: 'ventas',
      concepto: 'Venta de abarrotes',
      medio: MedioPago.efectivo,
      fecha: fecha,
      creadoEn: fecha,
      actualizadoEn: fecha,
      igvCentavos: 1562,
      contraparte: 'Valera Malca, Diana',
      documentoContraparte: '10203040',
      numeroRecibo: 12,
      numeroBoleta: 37,
      docTipo: nueva ? '03' : null,
      docSerie: nueva ? 'B001' : null,
      docNumero: nueva ? '37' : null,
      tesorero: 'Ana Ruiz',
      detalleEfectivo: DetalleEfectivo(
        entregado: const Conteo({5000: 2, 1000: 1}),
        vuelto: Conteo.sugerir(760),
      ),
      sync: EstadoSync.local,
    );
  }

  testWidgets('registro: comprobantes, pago en efectivo y recibo', (
    tester,
  ) async {
    _tamano(tester, escritorio);
    await tester.pumpWidget(_app(inicio, cajas: _unaCajaAbierta()));
    await _esperar(tester, pasos: 10);
    await tester.tap(find.text('Entró'));
    await _esperar(tester, pasos: 20);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Efectivo'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Cobros de fiado'));
    await _esperar(tester, pasos: 5);
    await tester.enterText(find.byType(TextField).first, '102.40');
    await tester.ensureVisible(find.text('Recibo interno'));
    await tester.tap(find.text('Recibo interno'));
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'app-registro-paso1');

    await tester.tap(find.text('Continuar'));
    await _esperar(tester, pasos: 10);
    // Registra manualmente S/ 110 y el vuelto de S/ 7.60.
    Finder campoConteo(int indice) => find
        .byWidgetPredicate(
          (w) => w is TextField && w.decoration?.hintText == '0',
        )
        .at(indice);

    Future<void> ponerConteo(int indice) async {
      final campo = campoConteo(indice);
      await tester.ensureVisible(campo);
      await tester.enterText(campo, '1');
      await _esperar(tester, pasos: 5);
    }

    await ponerConteo(1); // S/ 100
    await ponerConteo(4); // S/ 10
    await ponerConteo(16); // S/ 5 de vuelto
    await ponerConteo(17); // S/ 2 de vuelto
    await ponerConteo(19); // S/ 0.50 de vuelto
    await ponerConteo(21); // S/ 0.10 de vuelto
    await _capturar(tester, 'app-registro-paso2');

    await tester.tap(find.text('Continuar'));
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'app-registro-paso3');
  });

  testWidgets('historial: la miniventana de papeles y los documentos', (
    tester,
  ) async {
    _tamano(tester, escritorio);
    await tester.pumpWidget(_app(inicio, datos: [..._datos(), conPapeles()]));
    await _esperar(tester, pasos: 10);
    await tester.tap(find.text('Historial'));
    await _esperar(tester);
    await _capturar(tester, 'app-historial-menu');

    await tester.tap(find.byTooltip('Recibo, nota de venta y voucher').first);
    await _esperar(tester, pasos: 20);
    await _capturar(tester, 'app-papeles');

    await tester.tap(find.widgetWithText(OutlinedButton, 'Ver').first);
    await _esperar(tester, pasos: 20);
    await _capturar(tester, 'app-recibo');
    await tester.tap(find.text('Cerrar').last);
    await _esperar(tester, pasos: 20);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Ver').last);
    await _esperar(tester, pasos: 20);
    await _capturar(tester, 'app-boleta');
  });

  testWidgets('la nota de venta con el logo del negocio', (tester) async {
    final logo = (await tester.runAsync(_logoDeMuestra))!;
    _tamano(tester, escritorio);
    await tester.pumpWidget(
      _app(
        inicio,
        negocio: _negocio.copiarCon(logo: logo),
        datos: [..._datos(), conPapeles(nueva: true)],
      ),
    );
    await _esperar(tester, pasos: 10);
    await _precargar(tester, logo);
    await tester.tap(find.text('Historial'));
    await _esperar(tester);
    await tester.tap(find.byTooltip('Recibo, nota de venta y voucher').first);
    await _esperar(tester, pasos: 20);
    await _capturar(tester, 'nota-venta-papeles');

    await tester.tap(find.widgetWithText(OutlinedButton, 'Ver').last);
    await _esperar(tester, pasos: 20);
    await _capturar(tester, 'nota-venta-logo');
  });

  /// El paso "Voucher": vacío, con lo que falta, y leído.
  Future<void> pasoVoucher(
    WidgetTester tester,
    Size tamano,
    String prefijo, {
    bool camara = false,
  }) async {
    _usarVoucherDePrueba(camara: camara);
    _tamano(tester, tamano);
    await tester.pumpWidget(_app(inicio));
    await _esperar(tester, pasos: 10);
    await tester.tap(find.text('Entró').first);
    await _esperar(tester, pasos: 20);
    await tester.enterText(find.byType(TextField).first, '1250.50');
    await tester.tap(find.widgetWithText(ChoiceChip, 'Cobros de fiado'));
    await tester.ensureVisible(
      find.widgetWithText(ChoiceChip, 'Transferencia'),
    );
    await tester.tap(find.widgetWithText(ChoiceChip, 'Transferencia'));
    await _esperar(tester, pasos: 10);
    await _capturar(tester, '$prefijo-datos');

    await tester.ensureVisible(find.text('Continuar'));
    await tester.tap(find.text('Continuar'));
    await _esperar(tester, pasos: 20);
    await _capturar(tester, '$prefijo-vacio');

    await tester.tap(find.text('Guardar'));
    await _esperar(tester, pasos: 10);
    await _capturar(tester, '$prefijo-faltan');

    await tester.ensureVisible(find.text('Elegir imagen o PDF'));
    await tester.tap(find.text('Elegir imagen o PDF'));
    await _esperar(tester, pasos: 20);
    await _precargarVoucher(tester, find.text('Voucher adjunto'));
    for (final ficha in ['Sucursal', 'Letra', 'En cobranza']) {
      final f = find.widgetWithText(ChoiceChip, ficha);
      await tester.ensureVisible(f);
      await tester.tap(f);
      await _esperar(tester, pasos: 6);
    }
    await tester.ensureVisible(find.text('Datos del voucher'));
    await _esperar(tester, pasos: 10);
    await _capturar(tester, '$prefijo-leido');
    await tester.ensureVisible(find.textContaining('Cuenta del formato'));
    await _esperar(tester, pasos: 10);
    await _capturar(tester, '$prefijo-leido-abajo');
  }

  testWidgets('voucher: el paso del registro en escritorio', (tester) async {
    await pasoVoucher(tester, escritorio, 'app-voucher');
  });

  testWidgets('voucher: el paso del registro en el celular', (tester) async {
    await pasoVoucher(
      tester,
      const Size(390, 844),
      'app-voucher-celular',
      camara: true,
    );
  });

  testWidgets('historial: falta el voucher, el ITF y el voucher adjunto', (
    tester,
  ) async {
    _usarVoucherDePrueba();
    _tamano(tester, escritorio);
    await tester.pumpWidget(_app(inicio));
    await _esperar(tester, pasos: 10);
    await tester.tap(find.text('Historial'));
    await _esperar(tester);
    expect(find.text('Falta el voucher'), findsWidgets);
    expect(find.textContaining('ITF estimado: '), findsOneWidget);
    await _capturar(tester, 'app-historial-voucher');

    // El primero es el pago a proveedor de S/ 8,000 con tarjeta.
    await tester.tap(find.byTooltip('Recibo, nota de venta y voucher').first);
    await _esperar(tester, pasos: 20);
    expect(find.text('Voucher del banco · sin adjuntar'), findsOneWidget);
    await _capturar(tester, 'app-historial-papel-voucher');

    await tester.tap(find.text('Adjuntar'));
    await _esperar(tester, pasos: 20);
    expect(find.text('Voucher del banco'), findsOneWidget);
    await _capturar(tester, 'app-historial-voucher-adjunto');

    await tester.tap(find.widgetWithText(OutlinedButton, 'Ver'));
    await _esperar(tester, pasos: 10);
    await _precargarVoucher(tester, find.text('Voucher · Oper. 04512378'));
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'app-visor-voucher');
  });

  /// Tres cajas cerradas —con un faltante y lo de una guardado aparte— y la
  /// de hoy, abierta, con lo que entró y salió en efectivo.
  List<Jornada> cajasDePrueba({bool conAbierta = true}) {
    final hoy = DateTime.now();
    DateTime dia(int hace, int hora, [int minuto = 0]) =>
        DateTime(hoy.year, hoy.month, hoy.day - hace, hora, minuto);
    Jornada cerrada(
      int n,
      int hace,
      InicioCaja inicio,
      int apertura,
      int anterior,
      int entradas,
      int salidas,
      int contado,
    ) => Jornada(
      id: 'c$n',
      numero: n,
      abiertaEn: dia(hace, 8, 2),
      apertura: apertura,
      inicio: inicio,
      anterior: anterior,
      responsable: 'Ana Ruiz',
      usuario: 'usuario',
      negocio: 'LIBERTAD SA',
      documento: '11902816511',
      cerradaEn: dia(hace, 21, 10),
      entradas: entradas,
      salidas: salidas,
      operaciones: 7,
      conteoCierre: Conteo.sugerir(contado),
    );
    return [
      cerrada(1, 3, InicioCaja.primera, 10000, 0, 84000, 12000, 82000),
      cerrada(2, 2, InicioCaja.continua, 82000, 82000, 45000, 6000, 120550),
      cerrada(3, 1, InicioCaja.otroMonto, 10000, 120550, 38000, 0, 48000),
      if (conAbierta)
        Jornada(
          id: 'c4',
          numero: 4,
          abiertaEn: DateTime.now().subtract(const Duration(hours: 9)),
          apertura: 48000,
          conteoApertura: Conteo.sugerir(48000),
          inicio: InicioCaja.continua,
          anterior: 48000,
          responsable: 'Ana Ruiz',
          usuario: 'usuario',
          negocio: 'LIBERTAD SA',
          documento: '11902816511',
        ),
    ];
  }

  /// Lo que entró y salió hoy en efectivo, con sus billetes, y quién lo
  /// registró.
  List<Movimiento> deHoy({String? registradoPor}) {
    final hoy = DateTime.now();
    Movimiento m(
      int n,
      int hora,
      int minuto,
      Tipo tipo,
      int centavos,
      String categoria,
      String concepto,
      Conteo entregado,
    ) {
      // Las horas son de un día de trabajo que termina ahora: así nunca
      // quedan después del momento en que se cierra la caja.
      final f = hoy.subtract(Duration(minutes: (18 - hora) * 60 - minuto));
      return Movimiento(
        id: 'hoy$n',
        numero: 20 + n,
        tipo: tipo,
        centavos: centavos,
        categoriaId: categoria,
        concepto: concepto,
        medio: MedioPago.efectivo,
        fecha: f,
        creadoEn: f,
        actualizadoEn: f,
        numeroBoleta: categoria == 'ventas' ? 40 + n : null,
        detalleEfectivo: DetalleEfectivo(
          entregado: entregado,
          vuelto: Conteo.sugerir(entregado.total - centavos),
        ),
        sync: EstadoSync.local,
        registradoPor: registradoPor,
      );
    }

    return [
      m(
        1,
        9,
        20,
        Tipo.entro,
        3750,
        'ventas',
        'Venta de abarrotes',
        const Conteo({5000: 1}),
      ),
      m(
        2,
        12,
        10,
        Tipo.salio,
        4500,
        'mercaderia',
        'Compra de pan',
        const Conteo({2000: 2, 500: 1}),
      ),
      m(
        3,
        15,
        5,
        Tipo.entro,
        20000,
        'cobros_fiado',
        'Cobro de fiado a Rosa',
        const Conteo({10000: 2}),
      ),
      m(
        4,
        17,
        40,
        Tipo.entro,
        1850,
        'ventas',
        'Gaseosas',
        const Conteo({2000: 1}),
      ),
    ];
  }

  testWidgets('caja del día: abierta, cerrando, cerrada y el acta', (
    tester,
  ) async {
    _tamano(tester, const Size(1366, 1000));
    await tester.pumpWidget(
      _app(inicio, datos: [..._datos(), ...deHoy()], cajas: cajasDePrueba()),
    );
    await _esperar(tester, pasos: 10);
    await tester.tap(find.text('Arqueo de caja'));
    await _esperar(tester);
    await _capturar(tester, 'app-caja-abierta');

    await tester.tap(find.text('Cerrar caja'));
    await _esperar(tester, pasos: 20);
    final fichas = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.hintText == '0',
    );
    // Debería haber 691.00; se cuentan 690.50: faltan 0.50.
    await tester.enterText(fichas.at(0), '3'); // S/ 200
    await tester.enterText(fichas.at(2), '1'); // S/ 50
    await tester.enterText(fichas.at(3), '2'); // S/ 20
    await tester.enterText(fichas.at(8), '1'); // S/ 0.50
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'app-caja-cerrando');

    await tester.tap(find.text('Cerrar caja y ver el acta'));
    await _esperar(tester, pasos: 20);
    // Primero la confirmación, con si cuadra y cuánto falta.
    await _capturar(tester, 'app-caja-confirmar-cierre');
    await tester.tap(find.widgetWithText(FilledButton, 'Cerrar caja'));
    await _esperar(tester, pasos: 20);
    await _capturar(tester, 'app-caja-cerrada');
    await tester.tap(find.text('Ver acta'));
    await _esperar(tester, pasos: 20);
    await _capturar(tester, 'app-acta');
  });

  testWidgets('caja del día: abrir la siguiente y el resumen', (tester) async {
    _tamano(tester, const Size(1366, 1000));
    await tester.pumpWidget(
      _app(inicio, cajas: cajasDePrueba(conAbierta: false)),
    );
    await _esperar(tester, pasos: 10);
    await tester.tap(find.text('Arqueo de caja'));
    await _esperar(tester);
    await tester.tap(find.text('Con otro monto'));
    await _esperar(tester, pasos: 10);
    final fichas = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.hintText == '0',
    );
    await tester.enterText(fichas.at(1), '1'); // S/ 100
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'app-caja-abrir');

    await tester.tap(find.text('Todas'));
    await _esperar(tester, pasos: 10);
    await tester.tap(find.text('Imprimir'));
    await _esperar(tester, pasos: 20);
    await _capturar(tester, 'app-resumen-cajas');
  });

  testWidgets('caja del día: contar el efectivo y abrir la primera', (
    tester,
  ) async {
    _tamano(tester, const Size(1366, 1100));
    await tester.pumpWidget(_app(inicio));
    await _esperar(tester, pasos: 10);
    await tester.tap(find.text('Arqueo de caja'));
    await _esperar(tester);
    final fichas = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.hintText == '0',
    );
    await tester.enterText(fichas.at(1), '5'); // S/ 100
    await tester.enterText(fichas.at(2), '10'); // S/ 50
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'app-caja-contar');

    await tester.tap(find.text('Guardar el efectivo del negocio'));
    await _esperar(tester, pasos: 10);
    await tester.tap(find.text('Con otro monto'));
    await _esperar(tester, pasos: 10);
    await tester.enterText(fichas.at(1), '3'); // S/ 300
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'app-caja-primera');

    await tester.tap(find.text('Corregir conteo'));
    await _esperar(tester, pasos: 20);
    await tester.enterText(
      find.descendant(of: find.byType(Dialog), matching: fichas).at(2),
      '9',
    );
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'app-caja-corregir');
  });

  testWidgets('registro en efectivo con la caja cerrada', (tester) async {
    _tamano(tester, escritorio);
    await tester.pumpWidget(_app(inicio));
    await _esperar(tester, pasos: 10);
    await tester.tap(find.text('Entró'));
    await _esperar(tester, pasos: 20);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Efectivo'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Cobros de fiado'));
    await tester.enterText(find.byType(TextField).first, '25');
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'app-registro-caja-cerrada');
  });

  testWidgets('caja del día en el celular: contar y abrir', (tester) async {
    _tamano(tester, const Size(390, 1700));
    await tester.pumpWidget(
      _app(inicio, cajas: cajasDePrueba(conAbierta: false)),
    );
    await _esperar(tester, pasos: 10);
    await tester.tap(find.byTooltip('Secciones'));
    await _esperar(tester, pasos: 20);
    await tester.tap(find.text('Arqueo de caja'));
    await _esperar(tester);
    await _capturar(tester, 'app-caja-abrir-celular');
  });

  testWidgets('caja del día y documentos en el celular', (tester) async {
    _tamano(tester, const Size(390, 1500));
    await tester.pumpWidget(
      _app(
        inicio,
        datos: [..._datos(), ...deHoy(), conPapeles()],
        cajas: cajasDePrueba(),
      ),
    );
    await _esperar(tester, pasos: 10);
    await tester.tap(find.byTooltip('Secciones'));
    await _esperar(tester, pasos: 20);
    await _capturar(tester, 'app-menu-celular');
    await tester.tap(find.text('Arqueo de caja'));
    await _esperar(tester);
    await _capturar(tester, 'app-caja-celular');
  });

  testWidgets('la boleta en el celular', (tester) async {
    _tamano(tester, const Size(390, 844));
    await tester.pumpWidget(_app(inicio, datos: [..._datos(), conPapeles()]));
    await _esperar(tester, pasos: 10);
    await tester.tap(find.byTooltip('Secciones'));
    await _esperar(tester, pasos: 20);
    await tester.tap(find.text('Historial'));
    await _esperar(tester);
    await tester.tap(find.byTooltip('Recibo, nota de venta y voucher').first);
    await _esperar(tester, pasos: 20);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Ver').last);
    await _esperar(tester, pasos: 20);
    await _capturar(tester, 'app-boleta-celular');
  });

  testWidgets('formatos con filtros', (tester) async {
    _tamano(tester, const Size(1366, 1000));
    await tester.pumpWidget(_app(inicio));
    await _esperar(tester, pasos: 10);
    await tester.tap(find.text('Formatos oficiales'));
    await _esperar(tester);
    await tester.tap(find.text('Entró / Salió'));
    await _esperar(tester, pasos: 10);
    await tester.tap(find.text('↑  Entró').last);
    await _esperar(tester, pasos: 20);
    await _capturar(tester, 'app-formatos-filtro');
  });

  testWidgets('datos del negocio con el responsable de caja', (tester) async {
    _tamano(tester, const Size(1366, 1000));
    await tester.pumpWidget(_app(inicio));
    await _esperar(tester, pasos: 10);
    await tester.tap(find.text('usuario'));
    await _esperar(tester, pasos: 10);
    await tester.tap(find.text('Datos del negocio'));
    await _esperar(tester, pasos: 20);
    await tester.drag(
      find.byType(SingleChildScrollView).last,
      const Offset(0, -500),
    );
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'app-negocio-tesorero');
  });

  // --- Atender, Cobrar y precios ---

  /// Una bodega con lo de todos los días: uno sin precio (lo pone el
  /// administrador), uno sin stock y uno con el precio debajo del costo más
  /// el IGV. Entran ayer, para que la venta de hoy salga después.
  Future<void> conProductos(WidgetTester tester) async {
    final estado = tester.element(find.byType(Inicio)).read<EstadoCaja>();
    final ayer = DateTime.now().subtract(const Duration(days: 1));
    for (final p in _bodega) {
      await estado.crearProducto(p, fecha: ayer);
    }
    await _esperar(tester, pasos: 5);
  }

  Future<void> abrirAtender(WidgetTester tester) async {
    await tester.tap(find.text('Atender').first);
    await _esperar(tester, pasos: 20);
  }

  Future<void> llevar(
    WidgetTester tester,
    String producto, [
    int veces = 1,
  ]) async {
    for (var i = 0; i < veces; i++) {
      await tester.tap(find.text(producto).first);
      await _esperar(tester, pasos: 3);
    }
  }

  Finder campoConHint(String hint) => find.byWidgetPredicate(
    (w) => w is TextField && w.decoration?.hintText == hint,
  );

  testWidgets('venta: atender, descuento y cobro en efectivo', (tester) async {
    _tamano(tester, const Size(1280, 720));
    await tester.pumpWidget(_app(inicio, cajas: _unaCajaAbierta()));
    await _esperar(tester, pasos: 10);
    await conProductos(tester);
    await abrirAtender(tester);
    await llevar(tester, 'Arroz extra 5 kg', 2);
    await llevar(tester, 'Aceite vegetal 1 L');
    await llevar(tester, 'Leche evaporada 400 g', 3);

    // Tocando la línea: la cantidad exacta o un descuento.
    await tester.tap(find.text('Leche evaporada 400 g').last);
    await _esperar(tester, pasos: 10);
    await tester.enterText(campoConHint('0.00'), '0.50');
    await _esperar(tester, pasos: 5);
    await _capturar(tester, 'venta-editar-linea');
    await tester.tap(find.text('Listo'));
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'venta-atender');

    await tester.tap(find.text('Cobrar S/ 75.30'));
    await _esperar(tester, pasos: 20);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Efectivo'));
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'venta-cobrar');

    await tester.tap(find.text('Continuar'));
    await _esperar(tester, pasos: 10);
    Future<void> poner(int indice, String valor) async {
      final campo = campoConHint('0').at(indice);
      await tester.ensureVisible(campo);
      await tester.enterText(campo, valor);
      await _esperar(tester, pasos: 3);
    }

    // Paga con S/ 100: el vuelto de S/ 24.70.
    await poner(1, '1'); // S/ 100
    await poner(14, '1'); // S/ 20 de vuelto
    await poner(17, '2'); // S/ 2 de vuelto
    await poner(19, '1'); // S/ 0.50 de vuelto
    await poner(20, '1'); // S/ 0.20 de vuelto
    await _esperar(tester, pasos: 5);
    await _capturar(tester, 'venta-cobrar-vuelto');
  });

  testWidgets('venta: lo que falta para cobrar', (tester) async {
    _tamano(tester, const Size(1280, 720));
    await tester.pumpWidget(_app(inicio, cajas: _unaCajaAbierta()));
    await _esperar(tester, pasos: 10);
    await conProductos(tester);
    await abrirAtender(tester);

    // Sin precio no se vende: se pone ahí mismo y queda en Inventario.
    await tester.tap(find.text('Detergente 1 kg'));
    await _esperar(tester, pasos: 10);
    await tester.enterText(campoConHint('0.00'), '8.90');
    await _esperar(tester, pasos: 5);
    await _capturar(tester, 'venta-ponle-precio');
    await tester.tap(find.text('Cancelar'));
    await _esperar(tester, pasos: 10);

    await tester.tap(find.text('Agregar servicio'));
    await _esperar(tester, pasos: 10);
    await tester.enterText(
      campoConHint('Ej. Delivery, instalación, inyectable'),
      'Delivery',
    );
    await tester.enterText(campoConHint('0.00'), '5');
    await _esperar(tester, pasos: 5);
    await _capturar(tester, 'venta-servicio');
    await tester.tap(find.text('Cancelar'));
    await _esperar(tester, pasos: 10);

    // Hasta S/ 5.00 puede ir sin comprobante.
    await llevar(tester, 'Galletas de soda', 3);
    await tester.tap(find.text('Cobrar S/ 3.00'));
    await _esperar(tester, pasos: 20);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Efectivo'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Sin nota'));
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'venta-sin-comprobante');
  });

  testWidgets('venta: factura por Yape', (tester) async {
    _tamano(tester, const Size(1280, 720));
    await tester.pumpWidget(_app(inicio, cajas: _unaCajaAbierta()));
    await _esperar(tester, pasos: 10);
    await conProductos(tester);
    await abrirAtender(tester);
    await llevar(tester, 'Arroz extra 5 kg', 4);
    await tester.tap(find.text('Cobrar S/ 103.60'));
    await _esperar(tester, pasos: 20);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Yape / Plin'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Nota con RUC'));
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'venta-factura');
    await tester.tap(find.text('Continuar'));
    await _esperar(tester, pasos: 20);
    await _capturar(tester, 'venta-factura-voucher');
  });

  testWidgets('venta en el celular', (tester) async {
    _tamano(tester, const Size(390, 844));
    await tester.pumpWidget(_app(inicio, cajas: _unaCajaAbierta()));
    await _esperar(tester, pasos: 10);
    await conProductos(tester);
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'venta-celular-inicio');
    await abrirAtender(tester);
    // Los de la primera fila: la grilla arma sólo lo que se ve.
    await llevar(tester, 'Arroz extra 5 kg');
    await llevar(tester, 'Aceite vegetal 1 L', 2);
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'venta-celular');
    await tester.tap(find.textContaining('· ver'));
    await _esperar(tester, pasos: 20);
    await _capturar(tester, 'venta-celular-cuenta');
  });

  testWidgets('inicio con Atender y el aviso de precios', (tester) async {
    _tamano(tester, const Size(1280, 720));
    await tester.pumpWidget(_app(inicio, cajas: _unaCajaAbierta()));
    await _esperar(tester, pasos: 10);
    await conProductos(tester);
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'inicio-atender');
  });

  testWidgets('entró sin ventas y «Más opciones»', (tester) async {
    _tamano(tester, const Size(1280, 720));
    await tester.pumpWidget(_app(inicio, cajas: _unaCajaAbierta()));
    await _esperar(tester, pasos: 10);
    await tester.tap(find.text('Entró'));
    await _esperar(tester, pasos: 20);
    await _capturar(tester, 'entro-categorias');
    await tester.tap(find.text('Más opciones'));
    await _esperar(tester, pasos: 10);
    await tester.tap(find.text('Activos y financiamiento'));
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'entro-mas-opciones');
  });

  testWidgets('precios en el inventario', (tester) async {
    _tamano(tester, const Size(1280, 720));
    await tester.pumpWidget(_app(inicio, cajas: _unaCajaAbierta()));
    await _esperar(tester, pasos: 10);
    await conProductos(tester);
    InventarioVentana.abrir(tester.element(find.byType(Inicio)));
    await _esperar(tester, pasos: 20);
    await _capturar(tester, 'inventario-productos');
    // Las fichas llevan la cuenta: «Sin precio · 1».
    Finder filtro(String nombre) => find.ancestor(
      of: find.textContaining('$nombre ·'),
      matching: find.byType(ChoiceChip),
    );
    await tester.tap(filtro('Sin precio'));
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'inventario-sin-precio');
    await tester.tap(filtro('Precio bajo'));
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'inventario-precio-bajo');
    await tester.tap(find.byTooltip('Acciones del producto').first);
    await _esperar(tester, pasos: 10);
    await tester.tap(find.text('Editar producto'));
    await _esperar(tester, pasos: 20);
    // El precio, con la ayuda: está debajo del costo más el IGV.
    final precio = find.byWidgetPredicate(
      (w) =>
          w is TextField &&
          w.decoration?.labelText == 'Precio de venta (con IGV)',
    );
    await tester.ensureVisible(precio);
    await tester.drag(
      find.byType(SingleChildScrollView).last,
      const Offset(0, -120),
    );
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'producto-precio');
  });

  // --- Fiado, servicios, boleta del día y corregir una venta ---

  testWidgets('inicio: lo que te deben y la boleta del día', (tester) async {
    _tamano(tester, const Size(1280, 720));
    await tester.pumpWidget(
      _app(inicio, datos: _datosConFiado(), cajas: _unaCajaAbierta()),
    );
    // Las cifras cuentan hasta su valor: se espera a que terminen.
    await _esperar(tester);
    await _capturar(tester, 'inicio-fiado-boleta-dia');

    await tester.tap(find.textContaining('Te deben'));
    await _esperar(tester, pasos: 20);
    await _capturar(tester, 'fiados-lista');
    await tester.tap(find.text('Rosa Quispe'));
    await _esperar(tester, pasos: 20);
    await _capturar(tester, 'fiados-detalle');
    await tester.tap(find.byTooltip('Cerrar').last);
    await _esperar(tester, pasos: 20);

    await tester.tap(find.widgetWithText(FilledButton, 'Emitir'));
    await _esperar(tester, pasos: 20);
    await _capturar(tester, 'boleta-dia-confirmar');
    await tester.tap(find.widgetWithText(FilledButton, 'Emitir').last);
    await _esperar(tester, pasos: 30);
    await _capturar(tester, 'boleta-dia');
  });

  testWidgets('venta: servicio en la cuenta y fiado al cobrar', (tester) async {
    _tamano(tester, const Size(1280, 720));
    await tester.pumpWidget(
      _app(inicio, datos: _datosConFiado(), cajas: _unaCajaAbierta()),
    );
    await _esperar(tester, pasos: 10);
    await conProductos(tester);
    await abrirAtender(tester);
    await llevar(tester, 'Arroz extra 5 kg');
    await llevar(tester, 'Aceite vegetal 1 L');
    await tester.tap(find.text('Agregar servicio'));
    await _esperar(tester, pasos: 10);
    await tester.enterText(
      campoConHint('Ej. Delivery, instalación, inyectable'),
      'Delivery',
    );
    await tester.enterText(campoConHint('0.00'), '3');
    await _esperar(tester, pasos: 5);
    await tester.tap(find.text('Agregar a la venta'));
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'venta-con-servicio');

    await tester.tap(find.textContaining('Cobrar S/'));
    await _esperar(tester, pasos: 20);
    final fiado = find.widgetWithText(ChoiceChip, 'Fiado');
    await tester.ensureVisible(fiado);
    await tester.tap(fiado);
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'venta-fiado');
    final nombre = campoConHint('Nombre del cliente');
    await tester.ensureVisible(nombre);
    await tester.enterText(nombre, 'Rosa Quispe');
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'venta-fiado-cliente');
  });

  testWidgets('entró: cobro de fiado, ¿quién paga?', (tester) async {
    _tamano(tester, const Size(1280, 720));
    await tester.pumpWidget(
      _app(inicio, datos: _datosConFiado(), cajas: _unaCajaAbierta()),
    );
    await _esperar(tester, pasos: 10);
    await tester.tap(find.text('Entró').first);
    await _esperar(tester, pasos: 20);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Cobros de fiado'));
    await _esperar(tester, pasos: 10);
    await tester.tap(find.text('Rosa Quispe · S/ 26.00'));
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'cobro-fiado-quien-paga');
  });

  testWidgets('historial: papeles y corregir una venta en Atender', (
    tester,
  ) async {
    _tamano(tester, escritorio);
    await tester.pumpWidget(
      _app(inicio, datos: _datosConFiado(), cajas: _unaCajaAbierta()),
    );
    await _esperar(tester, pasos: 10);
    await conProductos(tester);
    await tester.tap(find.text('Historial'));
    await _esperar(tester);
    await _capturar(tester, 'historial-fiado');

    final papeles = find.byTooltip('Recibo, nota de venta y voucher');
    await tester.tap(papeles.at(1));
    await _esperar(tester, pasos: 20);
    await _capturar(tester, 'papeles-sin-comprobante');
    await tester.tap(find.byTooltip('Cerrar').last);
    await _esperar(tester, pasos: 20);
    await tester.tap(papeles.at(2));
    await _esperar(tester, pasos: 20);
    await _capturar(tester, 'papeles-fiado');
    await tester.tap(find.byTooltip('Cerrar').last);
    await _esperar(tester, pasos: 20);

    await tester.tap(papeles.first);
    await _esperar(tester, pasos: 20);
    final corregir = find.text('Anular y volver a registrar');
    await tester.ensureVisible(corregir);
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'papeles-venta-servicios');
    await tester.tap(corregir);
    await _esperar(tester, pasos: 20);
    await _capturar(tester, 'venta-corregir');
  });

  testWidgets('fiado y boleta del día en el celular', (tester) async {
    _tamano(tester, const Size(390, 844));
    await tester.pumpWidget(
      _app(inicio, datos: _datosConFiado(), cajas: _unaCajaAbierta()),
    );
    await _esperar(tester);
    await _capturar(tester, 'celular-inicio-fiado');
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -260));
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'celular-inicio-fiado-abajo');
    await tester.tap(find.textContaining('Te deben'));
    await _esperar(tester, pasos: 20);
    await _capturar(tester, 'celular-fiados');
    await tester.tap(find.text('Rosa Quispe'));
    await _esperar(tester, pasos: 20);
    await _capturar(tester, 'celular-fiados-detalle');
  });

  testWidgets('compra: el precio de venta en la línea', (tester) async {
    _tamano(tester, const Size(1280, 720));
    await tester.pumpWidget(_app(inicio, cajas: _unaCajaAbierta()));
    await _esperar(tester, pasos: 10);
    await conProductos(tester);
    await tester.tap(find.text('Salió'));
    await _esperar(tester, pasos: 20);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Yape / Plin'));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Mercadería'));
    await tester.enterText(find.byType(TextField).first, '64');
    await _esperar(tester, pasos: 10);
    await tester.tap(find.text('Continuar'));
    await _esperar(tester, pasos: 20);
    await tester.tap(find.text('Agregar producto'));
    await _esperar(tester, pasos: 10);
    final selector = find.byType(SelectorProducto).first;
    await tester.ensureVisible(selector);
    await tester.tap(selector);
    await _esperar(tester, pasos: 10);
    await tester.tap(find.text('Detergente 1 kg').last);
    await _esperar(tester, pasos: 10);
    Finder campo(String etiqueta) => find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.labelText == etiqueta,
    );
    await tester.enterText(campo('Cantidad').first, '10');
    await tester.enterText(campo('Importe de la línea').first, '64');
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'compra-precio-venta');
  });

  // --- Usuarios y roles ---

  /// La bodega con tres personas: el administrador de fábrica, Rosa (cajera
  /// de la semana) y Pedro (almacenero). Sus contraseñas las puso el
  /// administrador, que puede verlas. Lo de hoy en efectivo lo registró
  /// Rosa, menos la compra: las compras las hace el administrador.
  Future<
    ({_RepositorioEnMemoria repo, Usuario admin, Usuario rosa, Usuario pedro})
  >
  conEquipo({bool conAbierta = true}) async {
    final repo = _RepositorioEnMemoria(
      [
        ..._datos(),
        if (conAbierta)
          for (final m in deHoy(registradoPor: 'rosa'))
            if (m.categoriaId != 'mercaderia') m,
      ],
      _negocio,
      cajas: cajasDePrueba(conAbierta: conAbierta),
      fondo: _fondo(),
    );
    final admin = (await repo.leerUsuarios()).single;
    // La cuenta de fábrica entra con usuario123: con eso arma su llave.
    final llave = (
      id: admin.id,
      llave: Llavero.llaveDe('usuario123', admin.clave)!,
    );
    final rosa = await repo.crearUsuario(
      nombre: 'Rosa Quispe',
      usuario: 'rosa',
      clave: 'clave-rosa',
      rol: Rol.cajero,
      ventana: VentanaCajero.semana,
      creadoPor: admin.usuario,
      llave: llave,
    );
    final pedro = await repo.crearUsuario(
      nombre: 'Pedro Huamán',
      usuario: 'pedro',
      clave: 'clave-pedro',
      rol: Rol.almacenero,
      creadoPor: admin.usuario,
      llave: llave,
    );
    await repo.importarProductos(
      _bodega,
      fecha: DateTime.now().subtract(const Duration(days: 1)),
    );
    return (repo: repo, admin: admin, rosa: rosa, pedro: pedro);
  }

  Future<void> montarCon(
    WidgetTester tester,
    _RepositorioEnMemoria repo,
    Usuario quien, {
    Size tamano = const Size(1280, 720),
  }) async {
    _tamano(tester, tamano);
    await tester.pumpWidget(
      _app(
        Inicio(sesion: quien, onSalir: () {}),
        repo: repo,
      ),
    );
    await _esperar(tester);
  }

  testWidgets('usuarios: el menú, la lista y uno nuevo', (tester) async {
    final equipo = await conEquipo();
    await montarCon(tester, equipo.repo, equipo.admin);
    await tester.tap(find.byType(MenuUsuario));
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'usuarios-menu');

    await tester.tap(find.text('Usuarios').last);
    await _esperar(tester, pasos: 20);
    await _capturar(tester, 'usuarios-lista');

    await tester.tap(find.text('Nuevo usuario'));
    await _esperar(tester, pasos: 20);
    await tester.enterText(
      find.widgetWithText(TextField, 'Nombre'),
      'Lucía Ramos',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Usuario para entrar'),
      'lucia',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Contraseña'),
      'lucia-2026',
    );
    await tester.tap(find.text(Rol.cajero.etiqueta).last);
    await _esperar(tester, pasos: 20);
    await _capturar(tester, 'usuarios-nuevo');

    await tester.ensureVisible(find.text(VentanaCajero.semana.etiqueta));
    await tester.tap(find.text(VentanaCajero.semana.etiqueta));
    await _esperar(tester, pasos: 20);
    await _capturar(tester, 'usuarios-nuevo-ventana');
  });

  testWidgets('usuarios: ver la contraseña que puso', (tester) async {
    final equipo = await conEquipo();
    await montarCon(tester, equipo.repo, equipo.admin);
    await tester.tap(find.byType(MenuUsuario));
    await _esperar(tester, pasos: 10);
    await tester.tap(find.text('Usuarios').last);
    await _esperar(tester, pasos: 20);
    await tester.tap(find.text('Rosa Quispe'));
    await _esperar(tester, pasos: 20);
    await tester.ensureVisible(find.text('Ver contraseña'));
    await tester.tap(find.text('Ver contraseña'));
    await _esperar(tester, pasos: 20);
    await tester.enterText(
      find.widgetWithText(TextField, 'Tu contraseña'),
      'usuario123',
    );
    await _esperar(tester, pasos: 5);
    await _capturar(tester, 'usuarios-confirmar');

    await tester.tap(find.text('Confirmar'));
    await _esperar(tester, pasos: 20);
    await tester.ensureVisible(find.text('clave-rosa'));
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'usuarios-clave-vista');
  });

  testWidgets('cajero: su caja y su menú', (tester) async {
    final equipo = await conEquipo();
    await montarCon(tester, equipo.repo, equipo.rosa);
    await _capturar(tester, 'cajero-arqueo');

    await tester.tap(find.byType(MenuUsuario));
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'cajero-menu');
  });

  testWidgets('cajero: abre la caja sin ver lo guardado', (tester) async {
    final equipo = await conEquipo(conAbierta: false);
    await montarCon(
      tester,
      equipo.repo,
      equipo.rosa,
      tamano: const Size(1280, 900),
    );
    await tester.tap(find.text('Con otro monto'));
    await _esperar(tester, pasos: 20);
    await _capturar(tester, 'cajero-abrir-caja');
  });

  testWidgets('cajero: su historial', (tester) async {
    final equipo = await conEquipo();
    await montarCon(tester, equipo.repo, equipo.rosa);
    await tester.tap(find.text('Historial').first);
    await _esperar(tester);
    await _capturar(tester, 'cajero-historial');
  });

  testWidgets('cajero: un gasto chico en «Salió»', (tester) async {
    final equipo = await conEquipo();
    await montarCon(tester, equipo.repo, equipo.rosa);
    await tester.tap(find.text('Salió').first);
    await _esperar(tester, pasos: 20);
    await tester.enterText(find.byType(TextField).first, '5.50');
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'cajero-salio');
  });

  testWidgets('cajero: sin precio, avisa al administrador', (tester) async {
    final equipo = await conEquipo();
    await montarCon(tester, equipo.repo, equipo.rosa);
    await abrirAtender(tester);
    await tester.tap(find.text('Detergente 1 kg').first);
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'cajero-falta-precio');
  });

  testWidgets('cajero: en el celular', (tester) async {
    final equipo = await conEquipo();
    await montarCon(
      tester,
      equipo.repo,
      equipo.rosa,
      tamano: const Size(390, 844),
    );
    await _capturar(tester, 'cajero-celular');
    await tester.tap(find.byTooltip('Secciones'));
    await _esperar(tester, pasos: 20);
    await _capturar(tester, 'cajero-celular-menu');
  });

  testWidgets('almacenero: directo al inventario', (tester) async {
    final equipo = await conEquipo();
    await montarCon(tester, equipo.repo, equipo.pedro);
    await _capturar(tester, 'almacenero-inventario');

    await tester.tap(find.byType(MenuUsuario));
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'almacenero-menu');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await _esperar(tester, pasos: 10);

    // Ve el costo, pero el precio lo pone el administrador.
    await tester.tap(find.byTooltip('Acciones del producto').first);
    await _esperar(tester, pasos: 10);
    await tester.tap(find.text('Editar producto'));
    await _esperar(tester, pasos: 20);
    await tester.ensureVisible(find.textContaining('el administrador'));
    await _esperar(tester, pasos: 10);
    await _capturar(tester, 'almacenero-producto');
  });
}
