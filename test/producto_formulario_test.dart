import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mi_caja/core/tema.dart';
import 'package:mi_caja/datos/db/base_datos.dart';
import 'package:mi_caja/datos/db/esquema.dart';
import 'package:mi_caja/datos/local/categoria_dao.dart';
import 'package:mi_caja/datos/local/fondo_dao.dart';
import 'package:mi_caja/datos/local/jornada_dao.dart';
import 'package:mi_caja/datos/local/movimiento_dao.dart';
import 'package:mi_caja/datos/local/negocio_dao.dart';
import 'package:mi_caja/datos/repositorio/repositorio_demo.dart';
import 'package:mi_caja/datos/repositorio/repositorio_movimientos.dart';
import 'package:mi_caja/dominio/almacen.dart';
import 'package:mi_caja/dominio/mercaderia.dart';
import 'package:mi_caja/estado/estado_caja.dart';
import 'package:mi_caja/ui/inventario/producto_dialogo.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// La tabla de productos como era en la v9, antes de «99 Otros».
const _mercaderiasV9 = '''
  CREATE TABLE mercaderias (
    id              TEXT    PRIMARY KEY,
    nombre          TEXT    NOT NULL,
    nombre_clave    TEXT    NOT NULL UNIQUE,
    creado_en       INTEGER NOT NULL,
    codigo          TEXT,
    tipo_existencia TEXT    NOT NULL DEFAULT '01',
    unidad          TEXT    NOT NULL DEFAULT '07',
    stock_minimo    INTEGER NOT NULL DEFAULT 0 CHECK (stock_minimo >= 0),
    precio_sugerido INTEGER CHECK (precio_sugerido > 0),
    activo          INTEGER NOT NULL DEFAULT 1,
    unidad_compra   TEXT,
    factor_compra   INTEGER CHECK (factor_compra > 0),
    unidad_factura  TEXT    NOT NULL DEFAULT 'NIU'
  )
''';

/// Lo mínimo de las tablas que tocan las migraciones desde la v10.
const _otrasV9 = [
  'CREATE TABLE movimientos (id TEXT PRIMARY KEY, '
      'exportacion INTEGER NOT NULL DEFAULT 0)',
  'CREATE TABLE negocio (id INTEGER PRIMARY KEY)',
];

void main() {
  setUpAll(sqfliteFfiInit);

  Future<EstadoCaja> estadoNuevo() async {
    final estado = EstadoCaja(RepositorioDemo())..usuario = 'Ana';
    await estado.cargar();
    return estado;
  }

  Future<void> montar(
    WidgetTester tester,
    EstadoCaja estado, {
    Mercaderia? producto,
    bool conStock = true,
  }) async {
    tester.view.physicalSize = const Size(1280, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: estado,
        child: MaterialApp(
          theme: construirTema(),
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: FilledButton(
                  onPressed: () => ProductoDialogo.abrir(
                    context,
                    producto: producto,
                    conStock: conStock,
                  ),
                  child: const Text('Abrir'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
  }

  Finder campo(String etiqueta) => find.byWidgetPredicate(
    (w) => w is TextField && w.decoration?.labelText == etiqueta,
  );

  Finder desplegable(String etiqueta) => find.byWidgetPredicate(
    (w) => w is DropdownButtonFormField && w.decoration.labelText == etiqueta,
  );

  Future<void> agregar(WidgetTester tester) async {
    await tester.tap(find.text('Agregar producto'));
    await tester.pumpAndSettle();
  }

  testWidgets('un producto nuevo entra con lo que hay, su costo y su precio', (
    tester,
  ) async {
    final estado = await estadoNuevo();
    await montar(tester, estado);

    expect(campo('Stock mínimo'), findsNothing);
    await tester.enterText(campo('Nombre del producto'), 'Arroz Costeño');
    await tester.enterText(campo('Unidades que hay'), '20');
    await tester.enterText(campo('Costo unitario (sin IGV)'), '3.50');
    await tester.enterText(campo('Precio de venta (con IGV)'), '5.90');
    await tester.pump();
    expect(find.text('Total S/ 70.00'), findsOneWidget);
    // El precio es lo que paga el cliente; debajo, lo mínimo y lo que gana.
    expect(
      find.text('Debe ser mayor a S/ 4.13: tu costo S/ 3.50 más el IGV.'),
      findsOneWidget,
    );
    expect(
      find.text('Sin IGV S/ 5.00 · ganas S/ 1.50 por und (43 %).'),
      findsOneWidget,
    );

    await agregar(tester);
    final p = estado.productos.single;
    expect(p.nombre, 'Arroz Costeño');
    expect(p.codigo, 'P001');
    expect(p.precioVenta, 590);
    expect(estado.stockDe(p.id), Cantidad.de(20));
    expect(estado.kardex.saldo(p.id).costo, 7000);
    expect(estado.kardex.baseDeReposicion(p.id), Cantidad.de(20));
    expect(
      estado.lineasAlmacen.single.operacion,
      OperacionAlmacen.saldoInicial,
    );
    expect(find.text('Nuevo producto'), findsNothing);
  });

  testWidgets('el costo admite seis decimales: 12 a S/ 2.083333 son S/ 25', (
    tester,
  ) async {
    final estado = await estadoNuevo();
    await montar(tester, estado);
    await tester.enterText(campo('Nombre del producto'), 'Galletas');
    await tester.enterText(campo('Unidades que hay'), '12');
    await tester.enterText(campo('Costo unitario (sin IGV)'), '2.083333');
    await agregar(tester);
    expect(estado.kardex.saldo(estado.productos.single.id).costo, 2500);
  });

  testWidgets('avisa al escribir un nombre o un código que ya existen', (
    tester,
  ) async {
    final estado = await estadoNuevo();
    await estado.guardarProducto(nombre: 'Azúcar rubia', codigo: 'P001');
    await montar(tester, estado);

    await tester.enterText(campo('Nombre del producto'), 'azúcar  RUBIA');
    await tester.enterText(campo('Código'), 'p001');
    await tester.pump();
    expect(find.text('Ya existe un producto con este nombre.'), findsOneWidget);
    expect(find.text('Ya existe un producto con este código.'), findsOneWidget);

    await agregar(tester);
    expect(estado.productos, hasLength(1), reason: 'no se guardó');
  });

  testWidgets('con unidades pide el costo; sin unidades entra sin stock', (
    tester,
  ) async {
    final estado = await estadoNuevo();
    await montar(tester, estado);
    await tester.enterText(campo('Nombre del producto'), 'Fideos');
    await tester.enterText(campo('Unidades que hay'), '10');
    await agregar(tester);
    expect(find.text('Escribe cuánto costó cada uno.'), findsOneWidget);
    expect(estado.productos, isEmpty);

    await tester.enterText(campo('Unidades que hay'), '');
    await agregar(tester);
    final p = estado.productos.single;
    expect(estado.stockDe(p.id), 0);
    expect(estado.lineasAlmacen, isEmpty);
    // Sin stock: ya está por reponer.
    expect(estado.porReponer(p.id), isTrue);
  });

  testWidgets('99 Otros pide especificar y se ve como unidad', (tester) async {
    final estado = await estadoNuevo();
    await montar(tester, estado);
    await tester.enterText(campo('Nombre del producto'), 'Huevos');

    final unidad = desplegable('Unidad de stock');
    await tester.ensureVisible(unidad);
    await tester.tap(unidad);
    await tester.pumpAndSettle();
    await tester.tap(find.text('99 · Otros (especificar)').last);
    await tester.pumpAndSettle();
    expect(campo('Especifica la unidad'), findsOneWidget);

    await agregar(tester);
    expect(find.text('Escribe cuál es la unidad.'), findsOneWidget);
    expect(estado.productos, isEmpty);

    await tester.enterText(campo('Especifica la unidad'), ' docena ');
    await tester.enterText(campo('Unidades que hay'), '2.5');
    await tester.enterText(campo('Costo unitario (sin IGV)'), '6');
    await tester.pump();
    expect(find.text('docena'), findsOneWidget, reason: 'sufijo de unidades');
    await agregar(tester);

    final p = estado.productos.single;
    expect(p.unidad, '99');
    expect(p.unidadOtra, 'docena');
    expect(p.abreviaturaUnidad, 'docena');
    expect(p.unidadParaFormato, '99 Otros: docena');
    expect(estado.stockDe(p.id), Cantidad.de(2.5));
  });

  testWidgets('desde una compra no pregunta cuánto hay', (tester) async {
    final estado = await estadoNuevo();
    await montar(tester, estado, conStock: false);
    expect(campo('Unidades que hay'), findsNothing);
    expect(campo('Costo unitario (sin IGV)'), findsNothing);
    expect(campo('Precio de venta (con IGV)'), findsOneWidget);
    expect(
      find.text('Sin precio, este producto no se puede vender.'),
      findsOneWidget,
    );
  });

  testWidgets('un precio debajo del costo más el IGV sólo avisa', (
    tester,
  ) async {
    final estado = await estadoNuevo();
    await montar(tester, estado);
    await tester.enterText(campo('Nombre del producto'), 'Leche');
    await tester.enterText(campo('Unidades que hay'), '10');
    await tester.enterText(campo('Costo unitario (sin IGV)'), '3');
    await tester.enterText(campo('Precio de venta (con IGV)'), '3.20');
    await tester.pump();
    expect(
      find.text('Está debajo del mínimo: pierdes S/ 0.29 por und.'),
      findsOneWidget,
    );

    // La sugerencia usa la ganancia del negocio: 20 % sobre el costo.
    expect(find.textContaining('S/ 4.25'), findsOneWidget);
    await tester.ensureVisible(find.text('Usar este precio'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Usar este precio'));
    await tester.pump();
    expect(
      tester
          .widget<TextField>(campo('Precio de venta (con IGV)'))
          .controller!
          .text,
      '4.25',
    );

    await agregar(tester);
    expect(estado.productos.single.precioVenta, 425);
  });

  testWidgets(
    'al editar uno con movimientos, el stock se ve pero no se escribe',
    (tester) async {
      final estado = await estadoNuevo();
      final p = await estado.crearProducto(
        const ProductoPorImportar(
          nombre: 'Tela',
          cantidad: 20000,
          costoTotal: 13000,
          precioVenta: 1000,
        ),
      );
      await montar(tester, estado, producto: p);

      expect(find.text('Editar producto'), findsOneWidget);
      expect(campo('Unidades que hay'), findsNothing);
      expect(find.textContaining('Hay 20 und'), findsOneWidget);
      expect(find.textContaining('costo promedio S/ 6.50'), findsOneWidget);

      await tester.enterText(campo('Precio de venta (con IGV)'), '12');
      await tester.tap(find.text('Guardar cambios'));
      await tester.pumpAndSettle();
      expect(estado.producto(p.id)!.precioVenta, 1200);
      expect(estado.stockDe(p.id), Cantidad.de(20));
    },
  );

  group('base de datos', () {
    RepositorioMovimientos repo(Database db) => RepositorioMovimientos(
      dao: MovimientoDao(database: db),
      negocioDao: NegocioDao(database: db),
      categoriaDao: CategoriaDao(database: db),
      jornadaDao: JornadaDao(database: db),
      fondoDao: FondoDao(database: db),
    );

    test(
      'guarda y lee lo especificado con 99; sin especificar no pasa',
      () async {
        final db = await databaseFactoryFfi.openDatabase(
          inMemoryDatabasePath,
          options: BaseDatos.opciones,
        );
        addTearDown(db.close);
        final r = repo(db);

        await expectLater(
          r.guardarProducto(nombre: 'Huevos', unidad: '99'),
          throwsArgumentError,
        );
        await expectLater(
          r.guardarProducto(nombre: 'Jabas', tipoExistencia: '99'),
          throwsArgumentError,
        );

        await r.guardarProducto(
          nombre: 'Huevos',
          tipoExistencia: '99',
          tipoOtro: '  Envases   retornables ',
          unidad: '99',
          unidadOtra: 'docena',
        );
        // Con otro tipo y otra unidad, lo especificado no se guarda.
        await r.guardarProducto(
          nombre: 'Arroz',
          unidad: '01',
          unidadOtra: 'sobra',
          tipoOtro: 'sobra',
        );
        final leidos = {for (final m in await r.leerMercaderias()) m.nombre: m};
        expect(leidos['Huevos']!.tipoOtro, 'Envases retornables');
        expect(leidos['Huevos']!.unidadOtra, 'docena');
        expect(
          leidos['Huevos']!.tipoParaFormato,
          '99 Otros: Envases retornables',
        );
        expect(leidos['Arroz']!.unidadOtra, '');
        expect(leidos['Arroz']!.tipoOtro, '');
        expect(leidos['Arroz']!.unidadParaFormato, '01 Kilogramos');
      },
    );

    test('una base v9 llega a la actual: no pierde productos y el precio suma el IGV', () async {
      final carpeta = await Directory.systemTemp.createTemp('mi_caja_v10');
      addTearDown(() => carpeta.delete(recursive: true));
      final ruta = '${carpeta.path}/v9.db';
      var db = await databaseFactoryFfi.openDatabase(
        ruta,
        options: OpenDatabaseOptions(
          version: 9,
          onCreate: (db, _) async {
            await db.execute(_mercaderiasV9);
            for (final tabla in _otrasV9) {
              await db.execute(tabla);
            }
          },
        ),
      );
      await db.insert('mercaderias', {
        'id': 'tela',
        'nombre': 'Tela',
        'nombre_clave': 'tela',
        'creado_en': 0,
        'codigo': 'P001',
        // Hasta la v10 el precio se guardaba sin IGV.
        'precio_sugerido': 1000,
      });
      await db.insert('mercaderias', {
        'id': 'hilo',
        'nombre': 'Hilo',
        'nombre_clave': 'hilo',
        'creado_en': 0,
        'codigo': 'P002',
      });
      await db.insert('negocio', {'id': 1});
      await db.insert('movimientos', {'id': 'm1', 'exportacion': 1});
      await db.close();

      db = await databaseFactoryFfi.openDatabase(
        ruta,
        options: BaseDatos.opciones,
      );
      addTearDown(db.close);
      expect(await db.getVersion(), Esquema.version);
      final productos = {
        for (final f in await db.query('mercaderias'))
          f['id']: Mercaderia.desdeMapa(f),
      };
      final tela = productos['tela']!;
      expect(tela.codigo, 'P001');
      expect(tela.tipoOtro, '');
      expect(tela.unidadOtra, '');
      // En el mostrador se sigue cobrando lo mismo: S/ 10 + IGV.
      expect(tela.precioVenta, 1180);
      expect(productos['hilo']!.precioVenta, isNull);

      final negocio = (await db.query('negocio')).single;
      // Ya vendió al exterior: sigue viendo la opción al cobrar.
      expect(negocio['vende_exterior'], 1);
      expect(negocio['margen_ganancia'], 20);
      final venta = (await db.query('movimientos')).single;
      expect(venta['sin_comprobante'], 0);
      // La v12: una venta de antes no tiene servicios ni es fiada, y las
      // boletas del día empiezan sin ninguna.
      expect(venta.containsKey('servicios'), isTrue);
      expect(venta['servicios'], isNull);
      expect(venta.containsKey('cliente_fiado'), isTrue);
      expect(venta['cliente_fiado'], isNull);
      expect(await db.query('boletas_dia'), isEmpty);
    });
  });
}
