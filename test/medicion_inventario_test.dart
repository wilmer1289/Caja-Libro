@Tags(['medicion'])
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mi_caja/core/tema.dart';
import 'package:mi_caja/datos/db/base_datos.dart';
import 'package:mi_caja/datos/local/categoria_dao.dart';
import 'package:mi_caja/datos/local/fondo_dao.dart';
import 'package:mi_caja/datos/local/jornada_dao.dart';
import 'package:mi_caja/datos/local/movimiento_dao.dart';
import 'package:mi_caja/datos/local/negocio_dao.dart';
import 'package:mi_caja/datos/repositorio/repositorio_demo.dart';
import 'package:mi_caja/datos/repositorio/repositorio_movimientos.dart';
import 'package:mi_caja/dominio/almacen.dart';
import 'package:mi_caja/dominio/kardex.dart';
import 'package:mi_caja/estado/estado_caja.dart';
import 'package:mi_caja/ui/inventario/productos_seccion.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Cuánto tarda el inventario con muchos productos. No verifica nada: mide.
///
///   flutter test test/medicion_inventario_test.dart --tags medicion --run-skipped
void main() {
  setUpAll(sqfliteFfiInit);

  String ms(Stopwatch r) => '${r.elapsedMilliseconds} ms';

  void anotar(String texto) {
    // ignore: avoid_print
    print('MEDICION $texto');
  }

  List<ProductoPorImportar> filas(int n) => [
    for (var i = 0; i < n; i++)
      ProductoPorImportar(
        nombre: 'Producto de prueba $i',
        cantidad: Cantidad.de(10 + i % 40),
        costoTotal: 650 * (10 + i % 40),
      ),
  ];

  /// Los productos uno por uno: lo que pasa al crearlos desde el formulario.
  Future<Duration> unoPorUno(EstadoCaja estado, int n) async {
    final reloj = Stopwatch()..start();
    for (var i = 0; i < n; i++) {
      final p = await estado.guardarProducto(
        nombre: 'Producto de prueba $i',
        codigo: 'X${i.toString().padLeft(5, '0')}',
      );
      await estado.registrarEnAlmacen(
        operacion: OperacionAlmacen.saldoInicial,
        mercaderiaId: p.id,
        fecha: DateTime.now(),
        cantidad: Cantidad.de(10 + i % 40),
        costoTotal: 650 * (10 + i % 40),
      );
    }
    return reloj.elapsed;
  }

  Future<(Database, Directory)> baseEnDisco() async {
    final carpeta = await Directory.systemTemp.createTemp('mi_caja_medicion');
    final db = await databaseFactoryFfi.openDatabase(
      '${carpeta.path}/medicion.db',
      options: BaseDatos.opciones,
    );
    return (db, carpeta);
  }

  RepositorioMovimientos sqlite(Database db) => RepositorioMovimientos(
    dao: MovimientoDao(database: db),
    negocioDao: NegocioDao(database: db),
    categoriaDao: CategoriaDao(database: db),
    jornadaDao: JornadaDao(database: db),
    fondoDao: FondoDao(database: db),
  );

  test('crear 200 productos uno por uno (demo en memoria)', () async {
    final estado = EstadoCaja(RepositorioDemo())..usuario = 'Medición';
    await estado.cargar();
    final t = await unoPorUno(estado, 200);
    anotar('uno-por-uno demo n=200: ${t.inMilliseconds} ms');
  }, timeout: const Timeout(Duration(minutes: 10)));

  test('crear 200 productos uno por uno (SQLite en disco)', () async {
    final (db, carpeta) = await baseEnDisco();
    try {
      final estado = EstadoCaja(sqlite(db))..usuario = 'Medición';
      await estado.cargar();
      final t = await unoPorUno(estado, 200);
      anotar('uno-por-uno sqlite n=200: ${t.inMilliseconds} ms');
    } finally {
      await db.close();
      await carpeta.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 10)));

  for (final n in const [200, 1000, 10000]) {
    test('importar $n productos del Excel (demo en memoria)', () async {
      final estado = EstadoCaja(RepositorioDemo())..usuario = 'Medición';
      await estado.cargar();
      final reloj = Stopwatch()..start();
      await estado.importarProductos(filas(n));
      anotar('importar demo n=$n: ${ms(reloj)}');
    }, timeout: const Timeout(Duration(minutes: 10)));
  }

  for (final n in const [200, 1000, 10000]) {
    test('importar $n productos del Excel (SQLite en disco)', () async {
      final (db, carpeta) = await baseEnDisco();
      try {
        final estado = EstadoCaja(sqlite(db))..usuario = 'Medición';
        await estado.cargar();
        final reloj = Stopwatch()..start();
        await estado.importarProductos(filas(n));
        anotar('importar sqlite n=$n: ${ms(reloj)}');

        // Lo que tarda una operación suelta con ese catálogo: una merma.
        final p = estado.productos.first;
        reloj
          ..reset()
          ..start();
        await estado.registrarEnAlmacen(
          operacion: OperacionAlmacen.merma,
          mercaderiaId: p.id,
          fecha: DateTime.now(),
          cantidad: Cantidad.de(1),
          glosa: 'Medición',
        );
        final kardex = estado.kardex;
        anotar('una merma con n=$n en sqlite: ${ms(reloj)}');
        reloj
          ..reset()
          ..start();
        for (final q in estado.productos) {
          estado.kardex.saldo(q.id);
          estado.stockDe(q.id);
        }
        anotar(
          'saldo y stock de los $n productos (caché): ${ms(reloj)} '
          '· kardex igual: ${identical(kardex, estado.kardex)}',
        );
      } finally {
        await db.close();
        await carpeta.delete(recursive: true);
      }
    }, timeout: const Timeout(Duration(minutes: 10)));
  }

  for (final n in const [200, 10000]) {
    test('armar el kardex de $n productos', () {
      final lineas = [
        for (var i = 0; i < n; i++)
          LineaAlmacen(
            id: 'L$i',
            mercaderiaId: 'p$i',
            fecha: DateTime(2026, 12, 1),
            numero: i + 1,
            operacion: OperacionAlmacen.saldoInicial,
            entrada: true,
            cantidad: Cantidad.de(10),
            costoTotal: 6500,
          ),
      ];
      final reloj = Stopwatch()..start();
      Kardex.de(lineas);
      anotar('kardex n=$n: ${ms(reloj)}');
    });
  }

  for (final n in const [200, 2000, 10000]) {
    testWidgets('dibujar Productos con $n productos', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final estado = await tester.runAsync(() async {
        final estado = EstadoCaja(RepositorioDemo())..usuario = 'Medición';
        await estado.cargar();
        await estado.importarProductos(filas(n));
        return estado;
      });

      final reloj = Stopwatch()..start();
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: estado!,
          child: MaterialApp(
            theme: construirTema(),
            home: const Scaffold(body: ProductosSeccion()),
          ),
        ),
      );
      final primera = reloj.elapsedMilliseconds;

      // Escribir en el buscador y esperar a que la lista se filtre.
      reloj
        ..reset()
        ..start();
      await tester.enterText(find.byType(TextField).first, 'prueba 1');
      await tester.pump(const Duration(milliseconds: 300));
      final buscar = reloj.elapsedMilliseconds;
      anotar('productos n=$n: abrir $primera ms · buscar $buscar ms');
    }, timeout: const Timeout(Duration(minutes: 10)));
  }
}
