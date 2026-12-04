import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mi_caja/datos/db/base_datos.dart';
import 'package:mi_caja/datos/local/categoria_dao.dart';
import 'package:mi_caja/datos/local/fondo_dao.dart';
import 'package:mi_caja/datos/local/jornada_dao.dart';
import 'package:mi_caja/datos/local/movimiento_dao.dart';
import 'package:mi_caja/datos/local/negocio_dao.dart';
import 'package:mi_caja/datos/repositorio/repositorio_demo.dart';
import 'package:mi_caja/datos/repositorio/repositorio_movimientos.dart';
import 'package:mi_caja/dominio/almacen.dart';
import 'package:mi_caja/dominio/boleta.dart';
import 'package:mi_caja/dominio/boleta_dia.dart';
import 'package:mi_caja/dominio/carrito.dart';
import 'package:mi_caja/dominio/categoria.dart';
import 'package:mi_caja/dominio/enums.dart';
import 'package:mi_caja/dominio/fiado.dart';
import 'package:mi_caja/dominio/igv.dart';
import 'package:mi_caja/dominio/libro_diario.dart';
import 'package:mi_caja/dominio/mercaderia.dart';
import 'package:mi_caja/dominio/movimiento.dart';
import 'package:mi_caja/dominio/negocio.dart';
import 'package:mi_caja/dominio/pcge.dart';
import 'package:mi_caja/dominio/resumen.dart';
import 'package:mi_caja/dominio/servicio.dart';
import 'package:mi_caja/dominio/tablas_sunat.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Lo que quedó fuera de «Atender» y «Cobrar»: el fiado con su cuenta por
/// cobrar, los servicios en la misma venta que los productos, la boleta del
/// día de las ventas sin comprobante y corregir una venta desde «Atender».
void main() {
  setUpAll(() async {
    await initializeDateFormatting('es_PE');
    sqfliteFfiInit();
    Pcge.cargarDeTexto(File('assets/pcge.json').readAsStringSync());
  });
  setUp(() => Categoria.registrarPropias(const []));

  final dia = DateTime(2026, 11, 20, 10);

  Movimiento mov(
    String id, {
    int numero = 1,
    int centavos = 1180,
    String categoria = 'ventas',
    MedioPago medio = MedioPago.fiado,
    DateTime? fecha,
    String? cliente,
    String? documento,
    bool sinComprobante = false,
    DateTime? eliminadoEn,
    DateTime? anuladoEn,
    List<ServicioVendido> servicios = const [],
    String concepto = '',
    int? costoCentavos,
  }) {
    final cat = Categoria.porId(categoria);
    final cuando = fecha ?? dia;
    return Movimiento(
      id: id,
      numero: numero,
      tipo: cat.tipo,
      centavos: centavos,
      categoriaId: categoria,
      concepto: concepto,
      medio: medio,
      fecha: cuando,
      creadoEn: cuando,
      actualizadoEn: cuando,
      cuentaAsociada: cat.cuentaAsociada,
      servicios: servicios,
      costoCentavos: costoCentavos,
      igvCentavos: cat.afectoIgv ? Igv.desagregar(centavos).igv : 0,
      contraparte: cliente,
      documentoContraparte: documento,
      clienteFiado: cliente,
      sinComprobante: sinComprobante,
      eliminadoEn: eliminadoEn,
      anuladoEn: anuladoEn,
      sync: EstadoSync.local,
    );
  }

  Movimiento pago(
    String id,
    int centavos, {
    String? cliente,
    DateTime? fecha,
    int numero = 9,
  }) => mov(
    id,
    numero: numero,
    centavos: centavos,
    categoria: Categoria.cobrosFiado.id,
    medio: MedioPago.efectivo,
    cliente: cliente,
    fecha: fecha,
  );

  group('Carrito con servicios', () {
    Mercaderia producto(String id) => Mercaderia(
      id: id,
      nombre: id,
      creadoEn: DateTime(2026),
      codigo: id,
      precioVenta: 1000,
    );

    test('productos y servicios se reparten exacto el valor de venta', () {
      final azar = math.Random(12);
      for (var vuelta = 0; vuelta < 400; vuelta++) {
        final lineas = [
          for (var i = 0; i < azar.nextInt(4); i++)
            LineaCarrito(
              producto: producto('p$i'),
              cantidad: (1 + azar.nextInt(3000)) * 10,
              precio: 1 + azar.nextInt(9000),
            ),
        ];
        final servicios = [
          for (var j = 0; j < 1 + azar.nextInt(3); j++)
            ServicioCarrito(
              descripcion: 'Servicio $j',
              monto: 1 + azar.nextInt(20000),
            ),
        ];
        final cobro = Cobro(lineas: lineas, servicios: servicios);
        final sinIgv = cobro.sinIgv;
        final suma =
            sinIgv.lineas.fold(0, (s, l) => s + l.importe) +
            ServicioVendido.total(sinIgv.servicios);
        expect(
          suma,
          Igv.desagregar(cobro.total).base,
          reason: 'vuelta $vuelta',
        );
        expect(sinIgv.servicios.length, servicios.length);
        expect(sinIgv.servicios.every((s) => s.importe >= 0), isTrue);
      }
    });

    test('Delivery de S/ 2.36 con arroz de S/ 5.90: S/ 2.00 y S/ 5.00', () {
      final cobro = Cobro(
        lineas: [
          LineaCarrito(
            producto: producto('arroz'),
            cantidad: 1000,
            precio: 590,
          ),
        ],
        servicios: const [
          ServicioCarrito(descripcion: ' Delivery ', monto: 236),
        ],
      );
      expect(cobro.total, 826);
      expect(cobro.esServicio, isFalse);
      expect(cobro.resumen, '1 producto y 1 servicio');
      final sinIgv = cobro.sinIgv;
      expect(sinIgv.lineas.single.importe, 500);
      expect(sinIgv.servicios, const [
        ServicioVendido(descripcion: 'Delivery', importe: 200),
      ]);
      expect(
        Cobro.servicio(descripcion: 'Delivery', monto: 590).resumen,
        'Servicio: Delivery',
      );
      expect(Carrito.resumen(0, 2), '2 servicios');
      expect(
        Carrito.problema(
          const [],
          servicios: const [ServicioCarrito(descripcion: '', monto: 100)],
        ),
        'Un servicio no tiene nombre.',
      );
      expect(
        Carrito.problema(
          const [],
          servicios: const [ServicioCarrito(descripcion: 'Flete', monto: 0)],
        ),
        'Revisa cuánto cobras por Flete.',
      );
    });

    test('una venta guardada vuelve al carrito con sus precios', () {
      final arroz = producto('arroz');
      final queso = producto('queso');
      final original = [
        LineaCarrito(producto: arroz, cantidad: 3000, precio: 590),
        LineaCarrito(
          producto: queso,
          cantidad: 1500,
          precio: 2400,
          descuento: 118,
        ),
      ];
      final servicios = const [
        ServicioCarrito(descripcion: 'Delivery', monto: 354),
      ];
      final sinIgv = Carrito.repartir(original, servicios);
      var siguiente = 0;
      final guardadas = [
        for (final l in sinIgv.lineas)
          LineaAlmacen(
            id: 'l${siguiente++}',
            numero: siguiente,
            mercaderiaId: l.mercaderiaId,
            operacion: OperacionAlmacen.venta,
            entrada: false,
            fecha: dia,
            cantidad: l.cantidad,
            importe: l.importe,
            descuento: l.descuento,
          ),
      ];
      final productos = {'arroz': arroz, 'queso': queso};
      final vuelta = Carrito.desdeVenta(guardadas, (id) => productos[id]);
      expect(vuelta.map((l) => l.producto.id), ['arroz', 'queso']);
      expect(vuelta.map((l) => l.cantidad), [3000, 1500]);
      // Por el redondeo, a lo más un céntimo por línea.
      for (var i = 0; i < vuelta.length; i++) {
        expect(
          (vuelta[i].total - original[i].total).abs(),
          lessThanOrEqualTo(1),
        );
      }
      expect(vuelta.last.descuento, closeTo(118, 1));

      // Un producto que ya no existe no vuelve.
      expect(
        Carrito.desdeVenta(guardadas, (id) => id == 'arroz' ? arroz : null),
        hasLength(1),
      );

      final venta = mov(
        'v',
        medio: MedioPago.efectivo,
        servicios: sinIgv.servicios,
      );
      expect(
        Carrito.serviciosDeVenta(venta).single.monto,
        Igv.agregar(sinIgv.servicios.single.importe),
      );
    });

    test('un servicio de antes, sin lista, vuelve como un solo servicio', () {
      final viejo = mov(
        'v',
        centavos: 590,
        medio: MedioPago.yape,
        concepto: 'Instalación',
        costoCentavos: 0,
      );
      expect(Carrito.serviciosDeVenta(viejo), isEmpty);
      final servicios = Carrito.serviciosDeVenta(viejo, sinProductos: true);
      expect(servicios.single.descripcion, 'Instalación');
      expect(servicios.single.monto, 590);
    });

    test('el texto de los servicios se lee aunque venga dañado', () {
      const servicios = [
        ServicioVendido(descripcion: 'Delivery', importe: 200),
        ServicioVendido(descripcion: 'Armado', importe: 1500),
      ];
      final texto = ServicioVendido.aTexto(servicios);
      expect(ServicioVendido.desdeTexto(texto), servicios);
      expect(ServicioVendido.aTexto(const []), isNull);
      expect(ServicioVendido.desdeTexto('no es json'), isEmpty);
      expect(ServicioVendido.desdeTexto('{"a":1}'), isEmpty);
      expect(ServicioVendido.desdeTexto(null), isEmpty);
    });
  });

  group('Cuentas de fiado', () {
    test('una cuenta por cliente, con lo fiado, lo pagado y lo que debe', () {
      final movimientos = [
        mov('r1', numero: 1, centavos: 1000, cliente: 'Rosa Quispe'),
        mov(
          'r2',
          numero: 2,
          centavos: 500,
          cliente: '  rosa  QUÍSPE ',
          fecha: dia.add(const Duration(days: 2)),
          documento: '41234567',
        ),
        pago(
          'p1',
          1200,
          cliente: 'ROSA QUISPE',
          fecha: dia.add(const Duration(days: 3)),
        ),
        mov(
          'j1',
          numero: 3,
          centavos: 300,
          cliente: 'Juan',
          fecha: dia.subtract(const Duration(days: 5)),
        ),
        pago('j2', 300, cliente: 'Juan', numero: 10),
        mov('a1', numero: 4, centavos: 800, cliente: 'Ana'),
        // No cuentan: borrado, anulado, otro medio o sin nombre.
        mov('b', numero: 5, cliente: 'Ana', eliminadoEn: dia),
        mov('x', numero: 6, cliente: 'Ana', anuladoEn: dia),
        mov('y', numero: 7, medio: MedioPago.efectivo),
        // Un pago de una deuda de antes de la app: no arma cuenta.
        pago('libre', 5000),
        pago('otro', 700, cliente: 'Pedro'),
      ];

      final cuentas = CuentasFiado.de(movimientos);
      expect(cuentas.map((c) => c.nombre), ['Ana', 'rosa  QUÍSPE', 'Juan']);

      final rosa = CuentasFiado.buscar(cuentas, 'rosa quispe')!;
      expect(rosa.fiado, 1500);
      expect(rosa.pagado, 1200);
      expect(rosa.debe, 300);
      expect(rosa.documento, '41234567');
      // El pago cubrió la primera venta: lo que falta es de la segunda.
      expect(rosa.desde, dia.add(const Duration(days: 2)));
      expect(rosa.ultimo, dia.add(const Duration(days: 3)));

      final juan = CuentasFiado.buscar(cuentas, 'Juan')!;
      expect(juan.alDia, isTrue);
      expect(juan.desde, isNull);

      expect(CuentasFiado.total(cuentas), 300 + 800);
      expect(CuentasFiado.buscar(cuentas, 'Pedro'), isNull);
    });

    test('dice qué cuenta queda con más pagado que fiado', () {
      final movimientos = [
        mov('r1', centavos: 1000, cliente: 'Rosa'),
        pago('p1', 600, cliente: 'Rosa'),
      ];
      expect(CuentasFiado.excedida(movimientos, {'rosa'}), isNull);
      expect(
        CuentasFiado.excedida(
          [...movimientos, pago('p2', 500, cliente: 'rosa')],
          {'rosa'},
        ),
        (nombre: 'Rosa', fiado: 1000, pagado: 1100),
      );
      // A un nombre sin nada fiado, cualquier pago ya es de más.
      expect(
        CuentasFiado.excedida([pago('p3', 100, cliente: 'Luis')], {'luis'}),
        (nombre: 'Luis', fiado: 0, pagado: 100),
      );
      // Sólo se revisan las cuentas que se piden.
      expect(
        CuentasFiado.excedida([pago('p3', 100, cliente: 'Luis')], {'rosa'}),
        isNull,
      );
    });
  });

  group('El fiado en los libros', () {
    const negocio = Negocio(
      razonSocial: 'LIBERTAD SA',
      documento: '11902816511',
    );

    test('no mueve la caja ni el banco hasta que se cobra', () {
      final movimientos = [
        mov('f', centavos: 2360, cliente: 'Rosa'),
        pago('p', 1000, cliente: 'Rosa'),
      ];
      final resumen = Resumen.de(movimientos, ahora: dia);
      expect(resumen.saldoCaja, 1000);
      expect(resumen.saldoBanco, 0);
      expect(resumen.entroMes, 1000);
      expect(movimientos.first.mueveDinero, isFalse);
      expect(movimientos.first.efectoEnSaldo, 0);
    });

    test('la venta fiada se reconoce sin cobro; el pago cancela la 1212', () {
      final libro = LibroDiario.armar(
        negocio: negocio,
        movimientos: [
          mov('f', centavos: 2360, cliente: 'Rosa'),
          pago('p', 1000, cliente: 'Rosa', numero: 2),
        ],
        desde: DateTime(2026, 11, 1),
        hasta: DateTime(2026, 11, 30),
      );
      final venta = libro.asientos.first;
      expect(
        venta.etapas.map((e) => e.tipo),
        isNot(contains(EtapaTipo.pagoOCobro)),
      );
      final reconocimiento = venta.etapas.first;
      expect(reconocimiento.lineas.first.codigo, startsWith('1212'));
      expect(reconocimiento.lineas.first.debe, 2360);

      final cobro = libro.asientos.last;
      final lineas = [for (final e in cobro.etapas) ...e.lineas];
      expect(lineas.first.codigo, startsWith('101'));
      expect(lineas.first.debe, 1000);
      expect(
        lineas.any((l) => l.codigo.startsWith('1212') && l.haber == 1000),
        isTrue,
      );
    });

    test('la boleta de una venta fiada dice CRÉDITO', () {
      final boleta = Boleta(
        negocio: negocio,
        movimiento: mov('f', cliente: 'Rosa'),
        items: const [],
      );
      expect(boleta.formaDePago, 'CRÉDITO');
      expect(
        Boleta(
          negocio: negocio,
          movimiento: mov('e', medio: MedioPago.efectivo),
          items: const [],
        ).formaDePago,
        'CONTADO',
      );
    });
  });

  group('Boletas del día', () {
    Movimiento suelta(
      String id, {
      required int numero,
      int centavos = 300,
      DateTime? fecha,
      DateTime? anuladoEn,
    }) => mov(
      id,
      numero: numero,
      centavos: centavos,
      medio: MedioPago.efectivo,
      sinComprobante: true,
      fecha: fecha,
      anuladoEn: anuladoEn,
    );

    test('junta por día las ventas sin comprobante que faltan', () {
      final ayer = dia.subtract(const Duration(days: 1));
      final movimientos = [
        suelta('a', numero: 3, centavos: 500),
        suelta('b', numero: 1, centavos: 250, fecha: ayer),
        suelta('c', numero: 2, centavos: 100),
        suelta('anulada', numero: 4, anuladoEn: dia),
        mov('con-boleta', numero: 5, medio: MedioPago.efectivo),
      ];
      final pendientes = BoletasDelDia.pendientes(movimientos, const []);
      expect(pendientes.map((d) => d.fecha), [
        DateTime(2026, 11, 19),
        DateTime(2026, 11, 20),
      ]);
      final hoy = pendientes.last;
      expect(hoy.ventas.map((m) => m.id), ['c', 'a']);
      expect(hoy.centavos, 600);
      expect(
        hoy.igvCentavos,
        Igv.desagregar(500).igv + Igv.desagregar(100).igv,
      );
      expect(hoy.cantidad, 2);

      final emitida = BoletaDia(
        id: 'bd',
        fecha: DateTime(2026, 11, 20),
        numero: 7,
        centavos: 600,
        igvCentavos: hoy.igvCentavos,
        movimientos: const ['a', 'c'],
        emitidaEn: dia,
      );
      expect(
        BoletasDelDia.pendientes(movimientos, [emitida]).single.fecha,
        DateTime(2026, 11, 19),
      );
      expect(BoletasDelDia.de('a', [emitida]), emitida);
      expect(BoletasDelDia.de('b', [emitida]), isNull);
      expect(emitida.numeroTexto, 'B001-00000007');
      expect(emitida.operaciones, 2);
      expect(emitida.baseCentavos, 600 - hoy.igvCentavos);
      expect(emitida.descripcion, contains('2 operaciones'));

      final leida = BoletaDia.desdeMapa(emitida.aMapa());
      expect(leida.movimientos, ['a', 'c']);
      expect(leida.numero, 7);
      expect(leida.fecha, emitida.fecha);
    });

    test('la boleta del día lleva una sola línea por el total', () {
      final boleta = Boleta.delDia(
        const Negocio(razonSocial: 'LIBERTAD SA', documento: '11902816511'),
        BoletaDia(
          id: 'bd',
          fecha: DateTime(2026, 11, 20),
          numero: 12,
          centavos: 900,
          igvCentavos: 137,
          movimientos: const ['a', 'b', 'c'],
          emitidaEn: dia,
        ),
        medios: 'Efectivo, Yape',
      );
      expect(boleta.items.single.valorVenta, 763);
      expect(boleta.items.single.descripcion, contains('3 operaciones'));
      expect(boleta.movimiento.docTipo, TablasSunat.boleta);
      expect(boleta.movimiento.docSerie, 'B001');
      expect(boleta.movimiento.docNumero, '12');
      expect(boleta.medios, 'Efectivo, Yape');
    });
  });

  for (final web in [false, true]) {
    group(web ? 'Demo web' : 'SQLite', () {
      late RepositorioMovimientos repo;
      Database? db;
      late Mercaderia arroz;

      setUp(() async {
        if (web) {
          repo = RepositorioDemo();
        } else {
          db = await databaseFactoryFfi.openDatabase(
            inMemoryDatabasePath,
            options: BaseDatos.opciones,
          );
          repo = RepositorioMovimientos(
            dao: MovimientoDao(database: db),
            negocioDao: NegocioDao(database: db),
            categoriaDao: CategoriaDao(database: db),
            jornadaDao: JornadaDao(database: db),
            fondoDao: FondoDao(database: db),
          );
        }
        arroz = (await repo.importarProductos(const [
          ProductoPorImportar(
            nombre: 'Arroz',
            cantidad: 100000,
            costoTotal: 40000,
            precioVenta: 590,
          ),
        ], fecha: DateTime(2026, 11, 1))).single;
      });
      tearDown(() async {
        await db?.close();
        db = null;
      });

      /// Una venta de arroz por Yape, con su boleta o sin comprobante.
      Future<Movimiento> vender(
        int unidades, {
        MedioPago medio = MedioPago.yape,
        String? cliente,
        bool sinComprobante = false,
        List<ServicioCarrito> servicios = const [],
        DateTime? fecha,
      }) {
        final cobro = Cobro(
          lineas: [
            if (unidades > 0)
              LineaCarrito(
                producto: arroz,
                cantidad: Cantidad.de(unidades),
                precio: 590,
              ),
          ],
          servicios: servicios,
        );
        final sinIgv = cobro.sinIgv;
        return repo.registrar(
          tipo: Tipo.entro,
          centavos: cobro.total,
          categoriaId: Categoria.ventas.id,
          concepto: '',
          medio: medio,
          numeroTransaccion: medio == MedioPago.yape ? '0001' : null,
          fecha: fecha ?? dia,
          contraparte: cliente,
          clienteFiado: medio == MedioPago.fiado ? cliente : null,
          lineas: sinIgv.lineas,
          servicios: sinIgv.servicios,
          sinComprobante: sinComprobante,
        );
      }

      Future<Movimiento> cobrarFiado(
        int centavos, {
        String? cliente,
        DateTime? fecha,
      }) => repo.registrar(
        tipo: Tipo.entro,
        centavos: centavos,
        categoriaId: Categoria.cobrosFiado.id,
        concepto: '',
        medio: MedioPago.efectivo,
        fecha: fecha ?? dia.add(const Duration(hours: 2)),
        clienteFiado: cliente,
        contraparte: cliente,
      );

      Future<int> stock() async =>
          StockAlmacen.saldo(await repo.leerLineasAlmacen(), arroz.id);

      Matcher error(String texto) => throwsA(
        isA<ArgumentError>().having(
          (e) => '${e.message}',
          'message',
          contains(texto),
        ),
      );

      test('el fiado es sólo de ventas, con nombre y sin recibo', () async {
        await expectLater(
          vender(1, medio: MedioPago.fiado),
          error('Para fiar'),
        );
        await expectLater(
          repo.registrar(
            tipo: Tipo.entro,
            centavos: 1000,
            categoriaId: Categoria.cobrosFiado.id,
            concepto: '',
            medio: MedioPago.fiado,
            fecha: dia,
            contraparte: 'Rosa',
          ),
          error('Solo una venta se puede fiar'),
        );
        await expectLater(
          repo.registrar(
            tipo: Tipo.entro,
            centavos: 590,
            categoriaId: Categoria.ventas.id,
            concepto: '',
            medio: MedioPago.fiado,
            fecha: dia,
            contraparte: 'Rosa',
            conRecibo: true,
            lineas: Carrito.lineasSinIgv([
              LineaCarrito(producto: arroz, cantidad: 1000, precio: 590),
            ]),
          ),
          error('no lleva recibo'),
        );
        // Una venta pagada no lleva cuenta de fiado.
        await expectLater(
          repo.registrar(
            tipo: Tipo.entro,
            centavos: 590,
            categoriaId: Categoria.ventas.id,
            concepto: '',
            medio: MedioPago.efectivo,
            fecha: dia,
            clienteFiado: 'Rosa',
            lineas: Carrito.lineasSinIgv([
              LineaCarrito(producto: arroz, cantidad: 1000, precio: 590),
            ]),
          ),
          error('Solo una venta fiada o su cobro'),
        );
        expect(await repo.listar(), isEmpty);

        final venta = await vender(
          2,
          medio: MedioPago.fiado,
          cliente: ' Rosa ',
        );
        expect(venta.clienteFiado, 'Rosa');
        expect(venta.medio, MedioPago.fiado);
        expect(venta.numeroTransaccion, isNull);
        // La boleta se emite al entregar, aunque se pague después.
        expect(venta.comprobante?.serie, 'B001');
        final leida = (await repo.listar()).single;
        expect(leida.clienteFiado, 'Rosa');
        expect(leida.medio, MedioPago.fiado);
        expect(leida.mueveDinero, isFalse);
        expect(await stock(), Cantidad.de(98));
      });

      test('los pagos van a cuenta y no pasan de lo que se debe', () async {
        await vender(2, medio: MedioPago.fiado, cliente: 'Rosa');
        await expectLater(
          cobrarFiado(100, cliente: 'Luis'),
          error('No hay nada fiado a nombre de Luis.'),
        );
        await expectLater(
          cobrarFiado(1181, cliente: 'rosa'),
          error('Rosa te debe S/ 11.80: no se cobra más que eso.'),
        );

        await cobrarFiado(500, cliente: 'ROSA');
        await expectLater(
          cobrarFiado(681, cliente: 'Rosa'),
          error('te debe S/ 6.80'),
        );
        final ultimo = await cobrarFiado(680, cliente: 'Rosa');
        await expectLater(
          cobrarFiado(1, cliente: 'Rosa'),
          error('Rosa ya está al día: no te debe nada.'),
        );
        final cuenta = CuentasFiado.de(await repo.listar()).single;
        expect(cuenta.alDia, isTrue);
        expect(cuenta.pagos, hasLength(2));

        // Una deuda de antes de la app se cobra sin nombre, sin tope.
        await cobrarFiado(50000);

        // Borrar un pago devuelve la deuda; restaurarlo no deja pasar de más.
        final borrado = await repo.eliminar(ultimo);
        expect(CuentasFiado.de(await repo.listar()).single.debe, 680);
        await cobrarFiado(680, cliente: 'Rosa');
        await expectLater(repo.restaurar(borrado), error('ya está al día'));
      });

      test('lo fiado no queda en menos de lo que ya se pagó', () async {
        // Un servicio fiado: no toca el almacén, así que se podría borrar.
        final venta = await vender(
          0,
          medio: MedioPago.fiado,
          cliente: 'Rosa',
          servicios: const [
            ServicioCarrito(descripcion: 'Instalación', monto: 1180),
          ],
        );
        await cobrarFiado(1000, cliente: 'Rosa');

        await expectLater(
          repo.eliminar(venta),
          error('Rosa ya te pagó S/ 10.00 de lo fiado'),
        );
        Future<Movimiento> corregirPor(int centavos) => repo.corregir(
          venta,
          tipo: Tipo.entro,
          centavos: centavos,
          categoriaId: Categoria.ventas.id,
          concepto: '',
          medio: MedioPago.fiado,
          fecha: dia,
          contraparte: 'Rosa',
          clienteFiado: 'Rosa',
          servicios: [
            ServicioVendido(
              descripcion: 'Instalación',
              importe: Igv.desagregar(centavos).base,
            ),
          ],
        );
        // Corregirla por menos la dejaría pagada de más.
        await expectLater(corregirPor(590), error('ya te pagó S/ 10.00'));
        // Por más, sí.
        final nueva = await corregirPor(1770);
        expect(nueva.clienteFiado, 'Rosa');
        final cuenta = CuentasFiado.de(await repo.listar()).single;
        expect(cuenta.fiado, 1770);
        expect(cuenta.debe, 770);
        expect((await repo.listarAnulados()).single.id, venta.id);

        // Con productos, borrar ya lo frena el inventario.
        final conArroz = await vender(
          1,
          medio: MedioPago.fiado,
          cliente: 'Rosa',
        );
        await expectLater(repo.eliminar(conArroz), error('no se borra'));
      });

      test('productos y servicios en la misma venta', () async {
        final venta = await vender(
          1,
          servicios: const [
            ServicioCarrito(descripcion: 'Delivery', monto: 236),
          ],
        );
        expect(venta.centavos, 826);
        expect(venta.servicios, const [
          ServicioVendido(descripcion: 'Delivery', importe: 200),
        ]);
        expect(venta.mercaderiaNombre, 'Arroz y Delivery');
        final leida = (await repo.listar()).single;
        expect(leida.servicios, venta.servicios);
        final lineas = await repo.lineasDeMovimiento(venta.id);
        expect(lineas.single.importe, 500);
        expect(await stock(), Cantidad.de(99));

        // Sólo servicios: no toca el almacén y su costo es cero.
        final servicio = await vender(
          0,
          servicios: const [
            ServicioCarrito(descripcion: 'Instalación', monto: 1180),
            ServicioCarrito(descripcion: 'Flete', monto: 590),
          ],
        );
        expect(servicio.costoCentavos, 0);
        expect(servicio.mercaderiaNombre, 'Instalación y Flete');
        expect(servicio.comprobante?.serie, 'B001');
        expect(await repo.lineasDeMovimiento(servicio.id), isEmpty);
        expect(await stock(), Cantidad.de(99));
      });

      test('los servicios se revisan antes de guardar', () async {
        Future<Movimiento> conServicios(
          List<ServicioVendido> servicios, {
          int centavos = 1180,
          String categoria = 'ventas',
        }) => repo.registrar(
          tipo: Tipo.entro,
          centavos: centavos,
          categoriaId: categoria,
          concepto: '',
          medio: MedioPago.efectivo,
          fecha: dia,
          servicios: servicios,
        );
        await expectLater(
          conServicios(const [
            ServicioVendido(descripcion: 'X', importe: 100),
          ], categoria: Categoria.cobrosFiado.id),
          error('Solo una venta lleva servicios.'),
        );
        await expectLater(
          conServicios(const [
            ServicioVendido(descripcion: ' ', importe: 1000),
          ]),
          error('Un servicio no tiene nombre.'),
        );
        await expectLater(
          conServicios(const [
            ServicioVendido(descripcion: 'Flete', importe: 0),
          ]),
          error('Revisa cuánto cobras por Flete.'),
        );
        await expectLater(
          conServicios(const [
            ServicioVendido(descripcion: 'Flete', importe: 1001),
          ]),
          error('Los servicios suman más que la venta.'),
        );
        await expectLater(
          conServicios(const [
            ServicioVendido(descripcion: 'Flete', importe: 999),
          ]),
          error('tienen que ser iguales'),
        );
        expect(await repo.listar(), isEmpty);
      });

      test('la boleta del día va en la serie B001 con las demás', () async {
        final primera = await vender(1);
        expect(primera.comprobante?.numero, '1');
        final a = await vender(
          0,
          sinComprobante: true,
          medio: MedioPago.efectivo,
          servicios: const [ServicioCarrito(descripcion: 'Copias', monto: 200)],
        );
        final b = await vender(
          0,
          sinComprobante: true,
          medio: MedioPago.efectivo,
          servicios: const [ServicioCarrito(descripcion: 'Copias', monto: 300)],
        );
        expect(a.comprobante, isNull);
        expect(b.sinComprobante, isTrue);

        await expectLater(
          repo.emitirBoletaDia(dia.add(const Duration(days: 1))),
          error('Ese día no tiene ventas sin comprobante'),
        );

        final boleta = await repo.emitirBoletaDia(dia, emitidaPor: 'Ana');
        expect(boleta.numero, 2);
        expect(boleta.serie, 'B001');
        expect(boleta.fecha, DateTime(2026, 11, 20));
        expect(boleta.centavos, 500);
        expect(boleta.igvCentavos, a.igvCentavos + b.igvCentavos);
        expect(boleta.movimientos.toSet(), {a.id, b.id});
        expect(boleta.emitidaPor, 'Ana');
        expect((await repo.leerBoletasDia()).single.id, boleta.id);

        // Ya no queda nada de ese día por resumir.
        await expectLater(
          repo.emitirBoletaDia(dia),
          error('Ese día no tiene ventas sin comprobante'),
        );
        // La siguiente boleta sigue la numeración.
        final siguiente = await vender(1);
        expect(siguiente.comprobante?.numero, '3');

        // Una venta nueva sin comprobante del mismo día va en otra boleta.
        final c = await vender(
          0,
          sinComprobante: true,
          medio: MedioPago.efectivo,
          servicios: const [ServicioCarrito(descripcion: 'Copias', monto: 100)],
        );
        final otra = await repo.emitirBoletaDia(dia);
        expect(otra.numero, 4);
        expect(otra.movimientos, [c.id]);
        expect((await repo.leerBoletasDia()).map((b) => b.numero), [2, 4]);
        // Escribir a mano un número que ya usó una boleta del día no pasa.
        await expectLater(
          repo.registrar(
            tipo: Tipo.entro,
            centavos: 590,
            categoriaId: Categoria.ventas.id,
            concepto: '',
            medio: MedioPago.efectivo,
            fecha: dia,
            comprobante: const Comprobante(
              tipo: TablasSunat.boleta,
              serie: 'B001',
              numero: '2',
            ),
            lineas: Carrito.lineasSinIgv([
              LineaCarrito(producto: arroz, cantidad: 1000, precio: 590),
            ]),
          ),
          throwsA(isA<ArgumentError>()),
        );
      });

      test(
        'una venta en la boleta del día ya no se anula ni se borra',
        () async {
          final suelta = await vender(
            0,
            sinComprobante: true,
            medio: MedioPago.efectivo,
            servicios: const [
              ServicioCarrito(descripcion: 'Copias', monto: 400),
            ],
          );
          final boleta = await repo.emitirBoletaDia(dia);

          await expectLater(
            repo.eliminar(suelta),
            error('ya va en la boleta del día ${boleta.numeroTexto}'),
          );
          await expectLater(
            repo.corregir(
              suelta,
              tipo: Tipo.entro,
              centavos: 300,
              categoriaId: Categoria.ventas.id,
              concepto: '',
              medio: MedioPago.efectivo,
              fecha: dia,
              sinComprobante: true,
              servicios: const [
                ServicioVendido(descripcion: 'Copias', importe: 254),
              ],
            ),
            error('ya va en la boleta del día'),
          );
          await expectLater(
            repo.editar(
              suelta.copiarCon(fecha: dia.add(const Duration(days: 1))),
            ),
            error('el monto y la fecha quedan como están'),
          );
          // Lo demás sí se corrige: el nombre del cliente, por ejemplo.
          final editada = await repo.editar(
            suelta.copiarCon(contraparte: 'Luis'),
          );
          expect(editada.contraparte, 'Luis');
          expect((await repo.listar()).single.contraparte, 'Luis');
        },
      );
    });
  }
}
