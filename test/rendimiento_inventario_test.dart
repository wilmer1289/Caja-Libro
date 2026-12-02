import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mi_caja/core/busqueda.dart';
import 'package:mi_caja/datos/db/base_datos.dart';
import 'package:mi_caja/datos/local/categoria_dao.dart';
import 'package:mi_caja/datos/local/fondo_dao.dart';
import 'package:mi_caja/datos/local/jornada_dao.dart';
import 'package:mi_caja/datos/local/movimiento_dao.dart';
import 'package:mi_caja/datos/local/negocio_dao.dart';
import 'package:mi_caja/datos/repositorio/repositorio_demo.dart';
import 'package:mi_caja/datos/repositorio/repositorio_movimientos.dart';
import 'package:mi_caja/dominio/almacen.dart';
import 'package:mi_caja/dominio/enums.dart';
import 'package:mi_caja/dominio/kardex.dart';
import 'package:mi_caja/dominio/mercaderia.dart';
import 'package:mi_caja/dominio/reglas_mercaderia.dart';
import 'package:mi_caja/estado/estado_caja.dart';
import 'package:mi_caja/ui/inventario/importar_productos.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

RepositorioMovimientos _sqlite(Database db) => RepositorioMovimientos(
  dao: MovimientoDao(database: db),
  negocioDao: NegocioDao(database: db),
  categoriaDao: CategoriaDao(database: db),
  jornadaDao: JornadaDao(database: db),
  fondoDao: FondoDao(database: db),
);

/// La demo en memoria y SQLite: lo mismo tiene que valer en las dos.
final _bases =
    <
      (
        String,
        Future<(RepositorioMovimientos, Future<void> Function())> Function(),
      )
    >[
      (
        'demo',
        () async => (RepositorioDemo() as RepositorioMovimientos, () async {}),
      ),
      (
        'SQLite',
        () async {
          final db = await databaseFactoryFfi.openDatabase(
            inMemoryDatabasePath,
            options: BaseDatos.opciones,
          );
          return (_sqlite(db), db.close);
        },
      ),
    ];

/// Lo que la app guarda en memoria tiene que dar lo mismo que calcularlo de
/// cero con lo que hay en la base, y lo mismo que un estado recién cargado.
Future<void> _igualQueDeCero(
  EstadoCaja estado,
  RepositorioMovimientos repo,
) async {
  final lineas = await repo.leerLineasAlmacen();
  final deCero = Kardex.de(lineas);
  expect(
    estado.lineasAlmacen.map((l) => l.id).toList(),
    lineas.map((l) => l.id).toList(),
  );
  expect(estado.kardex.valorTotal(), deCero.valorTotal());

  final catalogo = await repo.leerMercaderias();
  expect(
    estado.productos.map((p) => p.id).toSet(),
    catalogo.map((p) => p.id).toSet(),
  );
  for (final p in catalogo) {
    final guardado = estado.kardex.saldo(p.id);
    final fresco = deCero.saldo(p.id);
    expect(guardado.cantidad, fresco.cantidad, reason: p.nombre);
    expect(guardado.costo, fresco.costo, reason: p.nombre);
    expect(
      estado.stockDe(p.id),
      StockAlmacen.saldo(lineas, p.id),
      reason: p.nombre,
    );
    expect(estado.producto(p.id)?.nombre, p.nombre);
  }

  final recien = EstadoCaja(repo);
  await recien.cargar();
  expect(
    estado.alertasInventario.map((a) => (a.producto.id, a.cantidad)).toList(),
    recien.alertasInventario.map((a) => (a.producto.id, a.cantidad)).toList(),
  );
  final inventario = estado.inventarioHasta();
  final inventarioRecien = recien.inventarioHasta();
  for (final p in catalogo) {
    expect(inventario.saldo(p.id), inventarioRecien.saldo(p.id));
    expect(inventario.comprado(p.id), inventarioRecien.comprado(p.id));
    expect(inventario.costoVendido(p.id), inventarioRecien.costoVendido(p.id));
    expect(
      estado.tieneMovimientosAlmacen(p.id),
      recien.tieneMovimientosAlmacen(p.id),
    );
  }
}

Uint8List _excel(List<List<String>> filas) {
  final hoja = StringBuffer(
    '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData>',
  );
  for (var i = 0; i < filas.length; i++) {
    hoja.write('<row r="${i + 1}">');
    for (var j = 0; j < filas[i].length; j++) {
      if (filas[i][j].isEmpty) continue;
      hoja.write(
        '<c r="${String.fromCharCode(65 + j)}${i + 1}" t="inlineStr">'
        '<is><t>${filas[i][j]}</t></is></c>',
      );
    }
    hoja.write('</row>');
  }
  hoja.write('</sheetData></worksheet>');
  final archivo = Archive()
    ..addFile(ArchiveFile.string('xl/worksheets/sheet1.xml', '$hoja'));
  return ZipEncoder().encodeBytes(archivo);
}

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await initializeDateFormatting('es_PE');
  });

  group('caché del inventario', () {
    for (final (nombre, abrir) in _bases) {
      test(
        'después de cada operación da lo mismo que de cero ($nombre)',
        () async {
          final (repo, cerrar) = await abrir();
          addTearDown(cerrar);
          final estado = EstadoCaja(repo)..usuario = 'Prueba';
          await estado.cargar();
          final hoy = DateTime.now();

          final arroz = await estado.guardarProducto(nombre: 'Arroz');
          await _igualQueDeCero(estado, repo);

          await estado.registrarEnAlmacen(
            operacion: OperacionAlmacen.saldoInicial,
            mercaderiaId: arroz.id,
            fecha: hoy,
            cantidad: Cantidad.de(20),
            costoTotal: 20000,
          );
          await _igualQueDeCero(estado, repo);

          await estado.importarProductos(const [
            ProductoPorImportar(
              nombre: 'Azúcar',
              cantidad: 10000,
              costoTotal: 3000,
            ),
            ProductoPorImportar(nombre: 'Sal'),
          ]);
          await _igualQueDeCero(estado, repo);
          final azucar = estado.productos.firstWhere(
            (p) => p.nombre == 'Azúcar',
          );

          await estado.registrar(
            tipo: Tipo.salio,
            centavos: ReglasMercaderia.montoParaLineas(5000, conIgv: true),
            categoriaId: 'mercaderia',
            concepto: '',
            medio: MedioPago.transferencia,
            fecha: hoy,
            lineas: [
              LineaNueva(
                mercaderiaId: arroz.id,
                cantidad: Cantidad.de(5),
                importe: 5000,
              ),
            ],
          );
          await _igualQueDeCero(estado, repo);
          expect(estado.stockDe(arroz.id), Cantidad.de(25));

          final venta = await estado.registrar(
            tipo: Tipo.entro,
            centavos: ReglasMercaderia.montoParaLineas(4000, conIgv: true),
            categoriaId: 'ventas',
            concepto: '',
            medio: MedioPago.transferencia,
            fecha: hoy,
            contraparte: 'Cliente',
            documentoContraparte: '12345678',
            lineas: [
              LineaNueva(
                mercaderiaId: azucar.id,
                cantidad: Cantidad.de(4),
                importe: 4000,
              ),
            ],
          );
          await _igualQueDeCero(estado, repo);
          expect(estado.stockDe(azucar.id), Cantidad.de(6));

          await estado.registrarEnAlmacen(
            operacion: OperacionAlmacen.merma,
            mercaderiaId: arroz.id,
            fecha: hoy,
            cantidad: Cantidad.de(2),
            glosa: 'Se mojó',
          );
          await _igualQueDeCero(estado, repo);
          expect(estado.stockDe(arroz.id), Cantidad.de(23));

          // Anular la venta y volver a registrarla con 3: queda en 7.
          await estado.corregir(
            venta,
            tipo: Tipo.entro,
            centavos: ReglasMercaderia.montoParaLineas(3000, conIgv: true),
            categoriaId: 'ventas',
            concepto: '',
            medio: MedioPago.transferencia,
            fecha: hoy,
            contraparte: 'Cliente',
            documentoContraparte: '12345678',
            lineas: [
              LineaNueva(
                mercaderiaId: azucar.id,
                cantidad: Cantidad.de(3),
                importe: 3000,
              ),
            ],
          );
          await _igualQueDeCero(estado, repo);
          expect(estado.stockDe(azucar.id), Cantidad.de(7));
        },
      );
    }

    test('el kardex no se rearma si nada cambió', () async {
      final estado = EstadoCaja(RepositorioDemo())..usuario = 'Prueba';
      await estado.cargar();
      final p = await estado.guardarProducto(nombre: 'Arroz');
      await estado.registrarEnAlmacen(
        operacion: OperacionAlmacen.saldoInicial,
        mercaderiaId: p.id,
        fecha: DateTime.now(),
        cantidad: Cantidad.de(5),
        costoTotal: 500,
      );
      final primero = estado.kardex;
      expect(identical(estado.kardex, primero), isTrue);
      expect(identical(estado.productos, estado.productos), isTrue);
      expect(
        identical(estado.alertasInventario, estado.alertasInventario),
        isTrue,
      );

      await estado.registrarEnAlmacen(
        operacion: OperacionAlmacen.merma,
        mercaderiaId: p.id,
        fecha: DateTime.now(),
        cantidad: Cantidad.de(1),
        glosa: 'Rota',
      );
      expect(identical(estado.kardex, primero), isFalse);
      expect(estado.kardex.saldo(p.id).cantidad, Cantidad.de(4));
    });
  });

  group('importar en bloque', () {
    for (final (nombre, abrir) in _bases) {
      test('guarda todo junto, con códigos automáticos ($nombre)', () async {
        final (repo, cerrar) = await abrir();
        addTearDown(cerrar);
        final estado = EstadoCaja(repo)..usuario = 'Prueba';
        await estado.cargar();
        await estado.guardarProducto(nombre: 'Tela', codigo: 'P001');

        var avisos = 0;
        estado.addListener(() => avisos++);
        final avance = <(int, int)>[];
        final hoy = DateTime.now();
        final guardados = await estado.importarProductos(
          const [
            ProductoPorImportar(
              nombre: 'Arroz',
              cantidad: 24000,
              costoTotal: 44400,
              precioVenta: 2200,
            ),
            ProductoPorImportar(
              nombre: 'Azúcar',
              codigo: 'P002',
              unidad: '01',
              cantidad: 2500,
              costoTotal: 800,
            ),
            ProductoPorImportar(nombre: 'Detergente'),
          ],
          fecha: hoy,
          alAvanzar: (hechos, total) => avance.add((hechos, total)),
        );

        expect(avisos, 1, reason: 'la pantalla se redibuja una sola vez');
        expect(avance.last, (3, 3));
        expect(guardados.map((p) => p.codigo), ['P003', 'P002', 'P004']);
        final porNombre = {for (final p in estado.productos) p.nombre: p};
        expect(porNombre['Arroz']!.precioSugerido, 2200);
        expect(porNombre['Azúcar']!.unidad, '01');
        expect(estado.stockDe(porNombre['Arroz']!.id), 24000);
        expect(estado.kardex.saldo(porNombre['Arroz']!.id).costo, 44400);
        expect(estado.stockDe(porNombre['Azúcar']!.id), 2500);
        expect(
          estado.tieneMovimientosAlmacen(porNombre['Detergente']!.id),
          isFalse,
        );
        expect(
          estado.lineasAlmacen.every(
            (l) =>
                l.operacion == OperacionAlmacen.saldoInicial &&
                l.registradoPor == 'Prueba',
          ),
          isTrue,
        );
        expect(estado.lineasAlmacen.map((l) => l.numero), [1, 2]);
        expect(
          estado.negocio.kardexDesde,
          DateTime(hoy.year, hoy.month, hoy.day),
        );
        await _igualQueDeCero(estado, repo);
      });

      test('si una fila no pasa, no se guarda ninguna ($nombre)', () async {
        final (repo, cerrar) = await abrir();
        addTearDown(cerrar);
        final estado = EstadoCaja(repo)..usuario = 'Prueba';
        await estado.cargar();
        await estado.guardarProducto(nombre: 'Tela', codigo: 'P001');

        await expectLater(
          estado.importarProductos(const [
            ProductoPorImportar(
              nombre: 'Arroz',
              cantidad: 1000,
              costoTotal: 100,
            ),
            ProductoPorImportar(nombre: 'tela'),
          ]),
          throwsA(
            isA<ArgumentError>().having(
              (e) => '${e.message}',
              'mensaje',
              contains('Ya existe una mercadería con ese nombre'),
            ),
          ),
        );
        await expectLater(
          estado.importarProductos(const [
            ProductoPorImportar(nombre: 'Arroz', cantidad: 1000),
          ]),
          throwsA(isA<ArgumentError>()),
        );
        expect((await repo.leerMercaderias()).map((p) => p.nombre), ['Tela']);
        expect(await repo.leerLineasAlmacen(), isEmpty);
      });
    }

    test('en SQLite guarda por tandas y avisa el avance', () async {
      final db = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: BaseDatos.opciones,
      );
      addTearDown(db.close);
      final repo = _sqlite(db);
      final avance = <int>[];
      await repo.importarProductos(
        [
          for (var i = 0; i < 600; i++)
            ProductoPorImportar(
              nombre: 'Producto $i',
              cantidad: Cantidad.de(1 + i % 7),
              costoTotal: 100 * (1 + i % 7),
            ),
        ],
        fecha: DateTime.now(),
        alAvanzar: (hechos, _) => avance.add(hechos),
      );
      expect(avance, [250, 500, 600]);
      expect(await repo.leerMercaderias(), hasLength(600));
      final lineas = await repo.leerLineasAlmacen();
      expect(lineas, hasLength(600));
      expect(lineas.map((l) => l.numero).toSet(), hasLength(600));
    });

    test('en SQLite, si falla una tanda no queda ni la primera', () async {
      final db = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: BaseDatos.opciones,
      );
      addTearDown(db.close);
      final repo = _sqlite(db);
      await repo.guardarProducto(nombre: 'Tela', codigo: 'P001');
      final ahora = DateTime.now();
      Mercaderia nuevo(int i, String codigo) => Mercaderia(
        id: 'x$i',
        nombre: 'Nuevo $i',
        creadoEn: ahora,
        codigo: codigo,
      );

      // La tanda 1 entra; la 2 choca con el código P001 de Tela.
      await expectLater(
        repo.insertarImportacion(
          [for (var i = 0; i < 300; i++) nuevo(i, 'N$i'), nuevo(300, 'P001')],
          (numero) => [
            LineaAlmacen(
              id: 'l0',
              mercaderiaId: 'x0',
              fecha: ahora,
              numero: numero,
              operacion: OperacionAlmacen.saldoInicial,
              entrada: true,
              cantidad: 1000,
              costoTotal: 100,
            ),
          ],
          creadoEn: ahora,
        ),
        throwsA(anything),
      );
      expect((await repo.leerMercaderias()).map((p) => p.nombre), ['Tela']);
      expect(await repo.leerLineasAlmacen(), isEmpty);
    });
  });

  group('leer el Excel', () {
    test('código, unidad y precio opcionales; cantidad vacía es sin stock', () {
      final existente = Mercaderia(
        id: 'p1',
        nombre: 'Tela',
        creadoEn: DateTime(2026, 1, 1),
        codigo: 'P001',
      );
      final filas = ImportadorProductosExcel.leer(
        _excel([
          ImportadorProductosExcel.titulos,
          ['', 'Arroz', '', '24', '18.50', '22'],
          ['P003', 'Azúcar', 'kg', '2.5', '3.20', ''],
          ['', 'Detergente', '', '', '', '9.90'],
          ['', 'Fideos', '', '10', '', ''],
          ['', 'Gaseosa', 'und', '1,600', 'S/ 1,250.50', ''],
        ]),
        [existente],
      );

      expect(filas, hasLength(5));
      final [arroz, azucar, detergente, fideos, gaseosa] = filas;
      expect(arroz.valida, isTrue);
      expect(arroz.codigo, 'P002');
      expect(arroz.codigoAutomatico, isTrue);
      expect(arroz.unidadCodigo, '07');
      expect(arroz.costoTotal, 44400);
      expect(arroz.precioVenta, 2200);
      expect(azucar.codigo, 'P003');
      expect(azucar.cantidad, 2500);
      expect(azucar.costoTotal, 800);
      expect(detergente.valida, isTrue);
      expect(detergente.sinStock, isTrue);
      expect(detergente.codigo, 'P004', reason: 'salta el P003 escrito');
      expect(fideos.valida, isFalse);
      expect(fideos.codigo, isEmpty, reason: 'una fila mala no gasta código');
      expect(fideos.errores.single, contains('costo unitario'));
      expect(gaseosa.cantidad, Cantidad.de(1600));
      expect(gaseosa.costoUnitario, 125050);
      expect(gaseosa.codigo, 'P005');
    });

    test(
      'lee los decimales con ruido de Excel y el costo con más decimales',
      () {
        final filas = ImportadorProductosExcel.leer(
          _excel([
            ['', 'Caja de clavos', 'und', '12', '2.0833333333333335', ''],
            ['', 'Pintura', 'l', '3.3000000000000003', '10', ''],
          ]),
          const [],
        );
        expect(filas.first.costoTotal, 2500, reason: '12 × 2.083333 = 25.00');
        expect(filas.last.cantidad, 3300);
        expect(filas.last.costoTotal, 3300);
      },
    );

    test('la plantilla se reconoce: sólo títulos, ninguna fila', () {
      expect(
        () => ImportadorProductosExcel.leer(
          ImportadorProductosExcel.plantilla(),
          const [],
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'mensaje',
            contains('No se encontraron productos'),
          ),
        ),
      );
      final archivo = ZipDecoder().decodeBytes(
        ImportadorProductosExcel.plantilla(),
      );
      expect(
        archivo.files.map((f) => f.name),
        containsAll([
          '[Content_Types].xml',
          'xl/workbook.xml',
          'xl/worksheets/sheet1.xml',
          'xl/worksheets/sheet2.xml',
        ]),
      );
    });

    test('se lee igual en otro hilo', () async {
      final bytes = _excel([
        ['', 'Arroz', '', '24', '18.50', ''],
      ]);
      final filas = await ImportadorProductosExcel.leerAparte(bytes, const []);
      expect(filas.single.codigo, 'P001');
      expect(filas.single.costoTotal, 44400);
    });
  });

  group('buscador', () {
    test('sin tildes, sin mayúsculas y en cualquier orden', () {
      expect(paraBuscar('  Azúcar   RUBIA '), 'azucar rubia');
      expect(paraBuscar('Piña'), 'pina');
      final clave = paraBuscar('P001 Arroz Costeño 5 kg');
      expect(coincide(clave, palabrasDe('arroz 5')), isTrue);
      expect(coincide(clave, palabrasDe('costeno')), isTrue);
      expect(coincide(clave, palabrasDe('p001')), isTrue);
      expect(coincide(clave, palabrasDe('azucar')), isFalse);
      expect(coincide(clave, const []), isTrue);
    });
  });
}
