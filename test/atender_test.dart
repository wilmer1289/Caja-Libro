import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mi_caja/core/tema.dart';
import 'package:mi_caja/datos/repositorio/repositorio_demo.dart';
import 'package:mi_caja/datos/repositorio/repositorio_movimientos.dart';
import 'package:mi_caja/dominio/almacen.dart';
import 'package:mi_caja/dominio/carrito.dart';
import 'package:mi_caja/dominio/categoria.dart';
import 'package:mi_caja/dominio/enums.dart';
import 'package:mi_caja/dominio/igv.dart';
import 'package:mi_caja/dominio/mercaderia.dart';
import 'package:mi_caja/dominio/movimiento.dart';
import 'package:mi_caja/dominio/pcge.dart';
import 'package:mi_caja/dominio/precio.dart';
import 'package:mi_caja/dominio/servicio.dart';
import 'package:mi_caja/estado/estado_caja.dart';
import 'package:mi_caja/ui/atender/atender_pagina.dart';
import 'package:mi_caja/ui/historial/acciones_movimiento.dart';
import 'package:mi_caja/ui/inicio.dart';
import 'package:mi_caja/ui/registro/registro_hoja.dart';
import 'package:provider/provider.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('es_PE');
    Pcge.cargarDeTexto(File('assets/pcge.json').readAsStringSync());
  });

  group('Carrito', () {
    Mercaderia producto(String id, {int? precio = 1000}) => Mercaderia(
      id: id,
      nombre: id,
      creadoEn: DateTime(2026),
      codigo: id,
      precioVenta: precio,
    );

    test('las líneas sin IGV suman exacto el valor de venta', () {
      final azar = math.Random(7);
      for (var vuelta = 0; vuelta < 500; vuelta++) {
        final lineas = [
          for (var i = 0; i < 1 + azar.nextInt(5); i++)
            LineaCarrito(
              producto: producto('p$i'),
              cantidad: (1 + azar.nextInt(4000)) * 10,
              precio: 1 + azar.nextInt(9000),
            ),
        ];
        final total = Carrito.total(lineas);
        final sinIgv = Carrito.lineasSinIgv(lineas);
        expect(
          sinIgv.fold(0, (s, l) => s + l.importe),
          Igv.desagregar(total).base,
          reason: 'vuelta $vuelta',
        );
        expect(sinIgv.every((l) => l.importe >= 0), isTrue);
      }
    });

    test('cada línea se lleva su parte y el descuento sin IGV', () {
      final lineas = [
        LineaCarrito(producto: producto('a'), cantidad: 2000, precio: 590),
        LineaCarrito(
          producto: producto('b'),
          cantidad: 1000,
          precio: 1180,
          descuento: 118,
        ),
      ];
      expect(Carrito.total(lineas), 2242);
      final sinIgv = Carrito.lineasSinIgv(lineas);
      expect(sinIgv.map((l) => l.importe), [1000, 900]);
      expect(sinIgv.last.descuento, 100);
      expect(sinIgv.map((l) => l.cantidad), [2000, 1000]);
    });

    test('kilos y litros: el precio por cantidad se redondea al céntimo', () {
      final linea = LineaCarrito(
        producto: producto('queso'),
        cantidad: 1500,
        precio: 999,
      );
      expect(linea.bruto, 1499);
      expect(linea.copiarCon(cantidad: 250).bruto, 250);
    });

    test('dice qué falta para poder cobrar', () {
      expect(
        Carrito.problema(const []),
        'Agrega al menos un producto o un servicio.',
      );
      expect(
        Carrito.problema([
          LineaCarrito(
            producto: producto('Arroz', precio: null),
            cantidad: 1000,
            precio: 500,
          ),
        ]),
        'Arroz no tiene precio de venta.',
      );
      expect(
        Carrito.problema([
          LineaCarrito(
            producto: producto('Arroz'),
            cantidad: 1000,
            precio: 500,
            descuento: 500,
          ),
        ]),
        contains('El descuento de Arroz'),
      );
      expect(
        Carrito.problema([
          LineaCarrito(
            producto: producto('Arroz'),
            cantidad: 1000,
            precio: 500,
          ),
        ]),
        isNull,
      );
    });
  });

  group('Precio de venta', () {
    test(
      'el mínimo es el costo más el IGV; la sugerencia suma la ganancia',
      () {
        expect(ReglasPrecio.minimo(3000), 3540);
        expect(ReglasPrecio.conGanancia(3000, 20), 4248);
        expect(ReglasPrecio.bajoElCosto(3539, 3000), isTrue);
        expect(ReglasPrecio.bajoElCosto(3540, 3000), isFalse);
        // Un costo con fracción de céntimo se redondea hacia arriba: así el
        // mínimo nunca deja una pérdida escondida.
        expect(ReglasPrecio.minimo(208.3333), Igv.agregar(209));
        expect(ReglasPrecio.costoUnitario(13000, Cantidad.de(20)), 650);
        expect(ReglasPrecio.costoUnitario(0, Cantidad.de(20)), isNull);
        expect(ReglasPrecio.ganancia(4248, 3000), closeTo(600, 0.5));
      },
    );
  });

  group('Sin comprobante', () {
    test('sólo una venta de hasta S/ 5 puede quedar sin comprobante', () async {
      final repo = RepositorioDemo();
      final estado = EstadoCaja(repo)..usuario = 'Ana';
      await estado.cargar();
      final caramelo = await estado.crearProducto(
        const ProductoPorImportar(
          nombre: 'Caramelo',
          cantidad: 100000,
          costoTotal: 2000,
          precioVenta: 50,
        ),
      );

      Future<void> vender(int cantidad, {required bool sinComprobante}) {
        final lineas = [
          LineaCarrito(
            producto: caramelo,
            cantidad: Cantidad.de(cantidad),
            precio: 50,
          ),
        ];
        return estado.registrar(
          tipo: Tipo.entro,
          centavos: Carrito.total(lineas),
          categoriaId: Categoria.ventas.id,
          concepto: '',
          medio: MedioPago.yape,
          numeroTransaccion: '0001',
          fecha: DateTime.now(),
          lineas: Carrito.lineasSinIgv(lineas),
          sinComprobante: sinComprobante,
        );
      }

      await vender(10, sinComprobante: true);
      final venta = (await repo.listar()).single;
      expect(venta.centavos, 500);
      expect(venta.sinComprobante, isTrue);
      expect(venta.numeroBoleta, isNull);
      expect(venta.comprobante, isNull);
      expect(venta.igvCentavos, 76);

      await expectLater(
        vender(11, sinComprobante: true),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('hasta S/ 5.00'),
          ),
        ),
      );
      expect(await repo.listar(), hasLength(1));
      estado.dispose();
    });
  });

  group('Atender', () {
    late RepositorioDemo repo;
    late EstadoCaja estado;
    late Mercaderia arroz;
    late Mercaderia azucar;

    Future<void> preparar() async {
      repo = RepositorioDemo();
      estado = EstadoCaja(repo)..usuario = 'Ana';
      await estado.cargar();
      estado.ultimoMedio = MedioPago.yape;
      arroz = await estado.crearProducto(
        const ProductoPorImportar(
          nombre: 'Arroz Costeño',
          cantidad: 10000,
          costoTotal: 4000,
          precioVenta: 590,
        ),
      );
      azucar = await estado.crearProducto(
        const ProductoPorImportar(
          nombre: 'Azúcar rubia',
          cantidad: 5000,
          costoTotal: 1500,
        ),
      );
      await estado.guardarProducto(nombre: 'Fideos', precioVenta: 250);
    }

    /// Monta la app con un botón que abre «Atender», o lo que diga `abrir`.
    Future<void> montar(
      WidgetTester tester, {
      Size tamano = const Size(1280, 800),
      Future<Object?> Function(BuildContext context)? abrir,
    }) async {
      tester.view.physicalSize = tamano;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: estado,
          child: MaterialApp(
            theme: construirTema(),
            locale: const Locale('es', 'PE'),
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            supportedLocales: const [Locale('es', 'PE')],
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: FilledButton(
                    onPressed: () => abrir == null
                        ? AtenderPagina.abrir(context)
                        : abrir(context),
                    child: const Text('Ir a atender'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Ir a atender'));
      await tester.pumpAndSettle();
    }

    Future<void> desmontar(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox.shrink());
      estado.dispose();
    }

    Finder campoPorHint(String prefijo) => find.byWidgetPredicate(
      (w) =>
          w is TextField && (w.decoration?.hintText ?? '').startsWith(prefijo),
    );

    /// Por Yape se pasa al voucher, que pide el número de operación.
    Future<void> alVoucher(WidgetTester tester) async {
      await tester.ensureVisible(find.text('Continuar'));
      await tester.tap(find.text('Continuar'));
      await tester.pumpAndSettle();
      final numero = campoPorHint('El número del voucher');
      await tester.ensureVisible(numero);
      await tester.enterText(numero, '04512378');
      await tester.pumpAndSettle();
    }

    /// El botón del pie: «Cobrar» en lugar de «Guardar».
    Future<void> cobrar(WidgetTester tester) async {
      final boton = find.text('Cobrar').last;
      await tester.ensureVisible(boton);
      await tester.tap(boton);
      await tester.pumpAndSettle();
    }

    Future<void> cobrarConVoucher(WidgetTester tester) async {
      await alVoucher(tester);
      await cobrar(tester);
    }

    testWidgets('se tocan los productos, el total sale solo y se cobra', (
      tester,
    ) async {
      await preparar();
      await montar(tester);

      expect(find.text('Lo que lleva el cliente'), findsOneWidget);
      expect(find.text('S/ 5.90'), findsOneWidget);
      expect(find.text('Hay 10 und · ${arroz.codigo}'), findsOneWidget);
      expect(find.text('Falta precio'), findsOneWidget);

      await tester.tap(find.text('Arroz Costeño'));
      await tester.pump();
      await tester.tap(find.text('Arroz Costeño').first);
      await tester.pump();
      expect(find.text('Lo que lleva · 1'), findsOneWidget);
      expect(find.text('Cobrar S/ 11.80'), findsOneWidget);

      await tester.tap(find.text('Cobrar S/ 11.80'));
      await tester.pumpAndSettle();
      expect(find.text('Total a cobrar'), findsOneWidget);
      expect(find.text('IGV incluido: S/ 1.80'), findsOneWidget);
      expect(find.text('2 und · Arroz Costeño'), findsOneWidget);
      // El total no se escribe y la categoría no se elige: es una venta.
      expect(find.text('¿Cuánto fue?'), findsNothing);
      expect(find.text('¿En qué?'), findsNothing);
      expect(find.widgetWithText(ChoiceChip, 'Nota de venta'), findsOneWidget);

      await cobrarConVoucher(tester);
      final venta = (await repo.listar()).single;
      expect(venta.tipo, Tipo.entro);
      expect(venta.categoriaId, Categoria.ventas.id);
      expect(venta.centavos, 1180);
      expect(venta.baseCentavos, 1000);
      expect(venta.igvCentavos, 180);
      expect(venta.comprobante?.tipo, '03');
      expect(venta.comprobante?.serie, 'B001');
      expect(venta.sinComprobante, isFalse);
      final lineas = await repo.lineasDeMovimiento(venta.id);
      expect(lineas.single.cantidad, Cantidad.de(2));
      expect(lineas.single.importe, 1000);
      expect(estado.stockDe(arroz.id), Cantidad.de(8));

      // La venta queda limpia para el siguiente cliente.
      expect(find.text('Lo que lleva el cliente'), findsOneWidget);
      expect(find.textContaining('Cobrado S/ 11.80'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await desmontar(tester);
    });

    testWidgets('sin precio no se vende: se le pone uno y entra a la venta', (
      tester,
    ) async {
      await preparar();
      await montar(tester);

      await tester.tap(find.text('Azúcar rubia'));
      await tester.pumpAndSettle();
      expect(find.text('Ponle precio'), findsOneWidget);
      // El costo del kardex dice cuánto es lo mínimo.
      expect(find.textContaining('Debe ser mayor a S/ 3.54'), findsOneWidget);
      await tester.tap(find.text('Guardar y agregar'));
      await tester.pumpAndSettle();
      expect(find.text('Escribe el precio: ej. 3.50'), findsOneWidget);

      expect(find.text('Precio de venta por und (con IGV)'), findsOneWidget);
      await tester.enterText(campoPorHint('0.00'), '4.50');
      await tester.tap(find.text('Guardar y agregar'));
      await tester.pumpAndSettle();
      expect(estado.producto(azucar.id)!.precioVenta, 450);
      expect(find.text('Lo que lleva · 1'), findsOneWidget);
      expect(find.text('Cobrar S/ 4.50'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await desmontar(tester);
    });

    testWidgets('sin stock avisa; la cantidad no pasa de lo que hay', (
      tester,
    ) async {
      await preparar();
      await montar(tester);

      await tester.tap(find.text('Fideos'));
      await tester.pump();
      expect(find.text('Fideos está sin stock.'), findsOneWidget);
      expect(find.text('Lo que lleva el cliente'), findsOneWidget);

      await tester.tap(find.text('Arroz Costeño'));
      await tester.pumpAndSettle();
      // Tocando la línea se escribe la cantidad exacta o un descuento.
      await tester.tap(find.text('Arroz Costeño').last);
      await tester.pumpAndSettle();
      expect(find.text('Cantidad (und)'), findsOneWidget);
      await tester.enterText(campoPorHint('Ej. 3'), '11');
      await tester.pump();
      expect(find.text('Sólo hay 10 und'), findsOneWidget);
      await tester.tap(find.text('Listo'));
      await tester.pumpAndSettle();
      expect(find.text('Sólo hay 10 und'), findsOneWidget);

      await tester.enterText(campoPorHint('Ej. 3'), '3');
      await tester.enterText(campoPorHint('0.00'), '1.70');
      await tester.pump();
      expect(find.text('S/ 16.00'), findsOneWidget);
      await tester.tap(find.text('Listo'));
      await tester.pumpAndSettle();
      expect(find.text('Cobrar S/ 16.00'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await desmontar(tester);
    });

    testWidgets('hasta S/ 5 puede ir sin comprobante; más, no', (tester) async {
      await preparar();
      await estado.cambiarPrecio(azucar.id, 250);
      await montar(tester);

      await tester.tap(find.text('Azúcar rubia'));
      await tester.pump();
      await tester.tap(find.text('Azúcar rubia').first);
      await tester.pump();
      await tester.tap(find.text('Cobrar S/ 5.00'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(ChoiceChip, 'Sin nota'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Hasta S/ 5.00, si el cliente no la pide'),
        findsOneWidget,
      );
      await cobrarConVoucher(tester);

      final venta = (await repo.listar()).single;
      expect(venta.sinComprobante, isTrue);
      expect(venta.numeroBoleta, isNull);
      expect(venta.comprobante, isNull);
      expect(find.textContaining('sin nota'), findsOneWidget);

      // Con S/ 5.90 ya no se puede.
      await tester.tap(find.text('Arroz Costeño'));
      await tester.pump();
      await tester.tap(find.text('Cobrar S/ 5.90'));
      await tester.pumpAndSettle();
      final chip = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, 'Sin nota'),
      );
      expect(chip.onSelected, isNull);
      expect(tester.takeException(), isNull);
      await desmontar(tester);
    });

    testWidgets('con factura pide razón social y RUC', (tester) async {
      await preparar();
      await montar(tester);

      await tester.tap(find.text('Arroz Costeño'));
      await tester.pump();
      await tester.tap(find.text('Cobrar S/ 5.90'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Nota con RUC'));
      await tester.pumpAndSettle();

      // Por Yape, quién pagó va con el voucher: ahí se piden los datos.
      await alVoucher(tester);
      expect(
        find.text('Razón social del cliente (obligatorio)'),
        findsOneWidget,
      );
      expect(find.text('RUC del cliente (obligatorio)'), findsOneWidget);
      await cobrar(tester);
      expect(
        find.text('Para la nota con RUC escribe la razón social del cliente'),
        findsOneWidget,
      );
      expect(
        find.text(
          'Para la nota con RUC escribe el RUC del cliente: 11 dígitos',
        ),
        findsOneWidget,
      );
      expect(await repo.listar(), isEmpty);

      await tester.enterText(
        campoPorHint('Nombre o razón social'),
        'Bodega Lucía SAC',
      );
      await tester.enterText(campoPorHint('Yape no lo muestra'), '20123456789');
      await tester.pumpAndSettle();
      await cobrar(tester);

      final venta = (await repo.listar()).single;
      expect(venta.comprobante?.tipo, '01');
      expect(venta.comprobante?.serie, 'F001');
      expect(venta.contraparte, 'Bodega Lucía SAC');
      expect(venta.documentoContraparte, '20123456789');
      // Por dentro es factura (F001); el papel dice nota de venta.
      expect(find.textContaining('Nota de venta F001'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await desmontar(tester);
    });

    /// «Agregar servicio» en la cabecera: se escribe qué es y cuánto.
    Future<void> agregarServicio(
      WidgetTester tester,
      String descripcion,
      String monto,
    ) async {
      await tester.tap(find.text('Agregar servicio'));
      await tester.pumpAndSettle();
      await tester.enterText(campoPorHint('Ej. Delivery'), descripcion);
      await tester.enterText(campoPorHint('0.00'), monto);
      await tester.pump();
      await tester.tap(find.text('Agregar a la venta'));
      await tester.pumpAndSettle();
    }

    testWidgets('un servicio se cobra sin tocar el inventario', (tester) async {
      await preparar();
      await montar(tester);

      await tester.tap(find.text('Agregar servicio'));
      await tester.pumpAndSettle();
      expect(find.text('Agregar un servicio'), findsOneWidget);
      await tester.tap(find.text('Agregar a la venta'));
      await tester.pumpAndSettle();
      expect(find.text('Escribe qué servicio es'), findsOneWidget);
      expect(find.text('Escribe cuánto cobras: ej. 5'), findsOneWidget);

      await tester.enterText(campoPorHint('Ej. Delivery'), 'Delivery');
      await tester.enterText(campoPorHint('0.00'), '5.90');
      await tester.pump();
      expect(find.text('IGV incluido: S/ 0.90'), findsOneWidget);
      await tester.tap(find.text('Agregar a la venta'));
      await tester.pumpAndSettle();
      expect(find.text('Servicio · no sale del almacén'), findsOneWidget);
      expect(find.text('Lo que lleva · 1'), findsOneWidget);

      await tester.tap(find.text('Cobrar S/ 5.90'));
      await tester.pumpAndSettle();
      expect(find.text('Total a cobrar'), findsOneWidget);
      expect(find.text('Servicio'), findsOneWidget);
      await cobrarConVoucher(tester);

      final venta = (await repo.listar()).single;
      expect(venta.centavos, 590);
      expect(venta.concepto, 'Delivery');
      expect(venta.costoCentavos, 0);
      expect(venta.servicios, const [
        ServicioVendido(descripcion: 'Delivery', importe: 500),
      ]);
      expect(venta.comprobante?.serie, 'B001');
      expect(await repo.lineasDeMovimiento(venta.id), isEmpty);
      expect(estado.stockDe(arroz.id), Cantidad.de(10));
      expect(tester.takeException(), isNull);
      await desmontar(tester);
    });

    testWidgets('productos y servicios van en la misma venta y boleta', (
      tester,
    ) async {
      await preparar();
      await montar(tester);

      await tester.tap(find.text('Arroz Costeño'));
      await tester.pump();
      await agregarServicio(tester, 'Delivery', '2.36');
      expect(find.text('Lo que lleva · 2'), findsOneWidget);
      expect(find.text('Cobrar S/ 8.26'), findsOneWidget);

      // Tocando el servicio se cambia; con el tacho se quita.
      await tester.tap(find.text('Delivery'));
      await tester.pumpAndSettle();
      expect(find.text('Cambiar el servicio'), findsOneWidget);
      await tester.enterText(campoPorHint('0.00'), '3.54');
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(find.text('Cobrar S/ 9.44'), findsOneWidget);

      await tester.tap(find.text('Cobrar S/ 9.44'));
      await tester.pumpAndSettle();
      expect(find.text('1 und · Arroz Costeño'), findsOneWidget);
      // En el total, el servicio lleva su nota.
      expect(find.text('Servicio'), findsOneWidget);
      await cobrarConVoucher(tester);

      final venta = (await repo.listar()).single;
      expect(venta.centavos, 944);
      expect(venta.baseCentavos, 800);
      expect(venta.servicios.single.importe, 300);
      expect(venta.mercaderiaNombre, 'Arroz Costeño y Delivery');
      expect(venta.comprobante?.tipo, '03');
      final lineas = await repo.lineasDeMovimiento(venta.id);
      // Las líneas del kardex llevan el valor de venta menos los servicios.
      expect(lineas.single.importe, 500);
      expect(estado.stockDe(arroz.id), Cantidad.de(9));
      final items = estado.itemsDeBoleta(venta);
      expect(items.map((i) => i.descripcion), ['Arroz Costeño', 'Delivery']);
      expect(tester.takeException(), isNull);
      await desmontar(tester);
    });

    testWidgets('fiado: se anota a nombre del cliente y no entra a la caja', (
      tester,
    ) async {
      await preparar();
      await montar(tester);

      await tester.tap(find.text('Arroz Costeño'));
      await tester.pump();
      await tester.tap(find.text('Cobrar S/ 5.90'));
      await tester.pumpAndSettle();
      expect(find.text('¿Cómo paga?'), findsOneWidget);
      final fiado = find.widgetWithText(ChoiceChip, 'Fiado');
      await tester.ensureVisible(fiado);
      await tester.tap(fiado);
      await tester.pumpAndSettle();
      expect(find.textContaining('no entra plata a la caja'), findsOneWidget);
      // La boleta va igual: se emite al entregar, aunque pague después.
      expect(find.widgetWithText(ChoiceChip, 'Nota de venta'), findsOneWidget);

      final boton = find.text('Anotar fiado').last;
      await tester.ensureVisible(boton);
      await tester.tap(boton);
      await tester.pumpAndSettle();
      expect(
        find.text('Para fiar escribe a quién: es la cuenta de lo que te debe'),
        findsOneWidget,
      );
      expect(await repo.listar(), isEmpty);

      final nombre = campoPorHint('Nombre del cliente');
      await tester.ensureVisible(nombre);
      await tester.enterText(nombre, 'Doña Rosa');
      await tester.pumpAndSettle();
      await tester.ensureVisible(boton);
      await tester.tap(boton);
      await tester.pumpAndSettle();

      final venta = (await repo.listar()).single;
      expect(venta.medio, MedioPago.fiado);
      expect(venta.clienteFiado, 'Doña Rosa');
      expect(venta.contraparte, 'Doña Rosa');
      expect(venta.comprobante?.serie, 'B001');
      expect(venta.numeroTransaccion, isNull);
      expect(estado.stockDe(arroz.id), Cantidad.de(9));
      expect(estado.totalFiado, 590);
      expect(estado.deudores.single.nombre, 'Doña Rosa');
      expect(find.textContaining('Fiado a Doña Rosa'), findsOneWidget);

      // La siguiente vez, el nombre se ofrece con lo que ya debe.
      await tester.tap(find.text('Arroz Costeño'));
      await tester.pump();
      await tester.tap(find.text('Cobrar S/ 5.90'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(fiado);
      await tester.tap(fiado);
      await tester.pumpAndSettle();
      expect(find.text('Quienes te deben:'), findsOneWidget);
      await tester.tap(find.text('Doña Rosa · S/ 5.90'));
      await tester.pumpAndSettle();
      expect(find.textContaining('ya debe S/ 5.90'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await desmontar(tester);
    });

    /// Una venta guardada de 2 arroces y un delivery: S/ 14.16 por Yape.
    Future<Movimiento> ventaGuardada({
      MedioPago medio = MedioPago.yape,
      String? cliente,
    }) {
      final cobro = Cobro(
        lineas: [
          LineaCarrito(producto: arroz, cantidad: Cantidad.de(2), precio: 590),
        ],
        servicios: const [ServicioCarrito(descripcion: 'Delivery', monto: 236)],
      );
      final sinIgv = cobro.sinIgv;
      return estado.registrar(
        tipo: Tipo.entro,
        centavos: cobro.total,
        categoriaId: Categoria.ventas.id,
        concepto: '',
        medio: medio,
        numeroTransaccion: medio == MedioPago.yape ? '0001' : null,
        fecha: DateTime.now(),
        contraparte: cliente,
        clienteFiado: medio == MedioPago.fiado ? cliente : null,
        lineas: sinIgv.lineas,
        servicios: sinIgv.servicios,
      );
    }

    testWidgets(
      'corregir una venta: vuelve al carrito y reemplaza la original',
      (tester) async {
        await preparar();
        final original = await ventaGuardada();
        expect(estado.stockDe(arroz.id), Cantidad.de(8));
        await montar(
          tester,
          abrir: (context) => AccionesMovimiento.abrir(context, original),
        );

        // Con boleta, voucher y corrección, la ventana se desplaza.
        final corregir = find.text('Anular y volver a registrar');
        await tester.ensureVisible(corregir);
        await tester.pumpAndSettle();
        await tester.tap(corregir);
        await tester.pumpAndSettle();
        expect(
          find.text('Corregir la venta N° ${original.numero}'),
          findsOneWidget,
        );
        expect(
          find.textContaining('Al cobrar, esa venta queda anulada'),
          findsOneWidget,
        );
        // Lo que llevaba el cliente ya está en la cuenta, con el servicio.
        expect(find.text('Lo que lleva · 2'), findsOneWidget);
        expect(find.text('Servicio · no sale del almacén'), findsOneWidget);
        expect(find.text('Cobrar y reemplazar S/ 14.16'), findsOneWidget);

        // Lo de la venta original cuenta como disponible: hay 10, no 8.
        await tester.tap(find.byTooltip('Uno más'));
        await tester.pumpAndSettle();
        expect(find.text('Cobrar y reemplazar S/ 20.06'), findsOneWidget);
        await tester.tap(find.text('Cobrar y reemplazar S/ 20.06'));
        await tester.pumpAndSettle();
        // «Cobrar» arranca con el medio de la original.
        expect(
          tester
              .widget<ChoiceChip>(
                find.widgetWithText(ChoiceChip, 'Yape / Plin'),
              )
              .selected,
          isTrue,
        );
        await cobrarConVoucher(tester);

        expect(estado.anulados.single.id, original.id);
        final nueva = estado.movimientos.single;
        expect(nueva.id, isNot(original.id));
        expect(nueva.centavos, 2006);
        expect(nueva.servicios.single.descripcion, 'Delivery');
        expect(
          (await repo.lineasDeMovimiento(nueva.id)).single.cantidad,
          Cantidad.de(3),
        );
        expect(estado.stockDe(arroz.id), Cantidad.de(7));
        // Atender se cierra y vuelve a donde estaba.
        expect(
          find.text('Corregir la venta N° ${original.numero}'),
          findsNothing,
        );
        expect(find.text('Ir a atender'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      },
    );

    testWidgets(
      'cobro de fiado: se elige quién paga y no pasa de lo que debe',
      (tester) async {
        await preparar();
        await ventaGuardada(medio: MedioPago.fiado, cliente: 'Rosa');
        expect(estado.totalFiado, 1416);
        await montar(
          tester,
          abrir: (context) => RegistroHoja.abrir(
            context,
            Tipo.entro,
            categoriaInicialId: Categoria.cobrosFiado.id,
          ),
        );

        expect(find.text('¿Quién paga?'), findsOneWidget);
        // Sin elegir, es una deuda de antes de la app.
        ChoiceChip chip(String texto) =>
            tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, texto));
        expect(chip('Una deuda de antes').selected, isTrue);

        await tester.tap(find.text('Rosa · S/ 14.16'));
        await tester.pumpAndSettle();
        expect(chip('Rosa · S/ 14.16').selected, isTrue);
        expect(find.textContaining('Debe S/ 14.16 desde el'), findsOneWidget);
        // Propone lo que debe.
        expect(find.widgetWithText(TextField, '14.16'), findsOneWidget);

        await tester.enterText(find.widgetWithText(TextField, '14.16'), '20');
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Continuar'));
        await tester.tap(find.text('Continuar'));
        await tester.pumpAndSettle();
        expect(
          find.text('Rosa te debe S/ 14.16: no se cobra más que eso'),
          findsOneWidget,
        );

        // Paga una parte.
        await tester.enterText(find.widgetWithText(TextField, '20'), '10');
        await tester.pumpAndSettle();
        await alVoucher(tester);
        final guardar = find.text('Guardar').last;
        await tester.ensureVisible(guardar);
        await tester.tap(guardar);
        await tester.pumpAndSettle();

        final pago = estado.movimientos.firstWhere(
          (m) => m.categoriaId == Categoria.cobrosFiado.id,
        );
        expect(pago.clienteFiado, 'Rosa');
        expect(pago.centavos, 1000);
        expect(estado.cuentaFiadoDe('rosa')!.debe, 416);
        expect(estado.totalFiado, 416);
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      },
    );

    testWidgets('el inicio avisa lo fiado y la boleta del día que falta', (
      tester,
    ) async {
      await preparar();
      await ventaGuardada(medio: MedioPago.fiado, cliente: 'Rosa');
      // Unas copias de S/ 1.50 sin comprobante: esperan su boleta del día.
      final copias = Cobro.servicio(descripcion: 'Copias', monto: 150);
      await estado.registrar(
        tipo: Tipo.entro,
        centavos: copias.total,
        categoriaId: Categoria.ventas.id,
        concepto: '',
        medio: MedioPago.yape,
        numeroTransaccion: '0002',
        fecha: DateTime.now(),
        servicios: copias.sinIgv.servicios,
        sinComprobante: true,
      );
      expect(estado.diasSinBoleta.single.centavos, 150);

      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: estado,
          child: MaterialApp(
            theme: construirTema(),
            locale: const Locale('es', 'PE'),
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            supportedLocales: const [Locale('es', 'PE')],
            home: Inicio(usuario: 'Ana', onSalir: () {}),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Te deben S/ 14.16 · 1 cliente'), findsOneWidget);
      expect(find.text('Boleta del día de hoy'), findsOneWidget);

      // Se emite: una sola boleta B001 por esas ventas.
      await tester.tap(find.widgetWithText(FilledButton, 'Emitir'));
      await tester.pumpAndSettle();
      expect(find.text('Emitir la boleta del día'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Emitir').last);
      await tester.pumpAndSettle();
      final boleta = estado.boletasDia.single;
      // La venta fiada se llevó la B001-1: la del día sigue la numeración.
      expect(boleta.numeroTexto, 'B001-00000002');
      expect(boleta.centavos, 150);
      expect(find.textContaining('Boleta del día · 1 venta'), findsOneWidget);
      await tester.tap(find.text('Cerrar').last);
      await tester.pumpAndSettle();
      expect(find.text('Boleta del día de hoy'), findsNothing);

      // «Te deben» abre las cuentas; cada una, su detalle.
      await tester.tap(find.text('Te deben S/ 14.16 · 1 cliente'));
      await tester.pumpAndSettle();
      expect(find.text('Lo que te deben'), findsOneWidget);
      await tester.tap(find.text('Rosa'));
      await tester.pumpAndSettle();
      expect(find.text('Debe S/ 14.16'), findsOneWidget);
      expect(find.text('Registrar un pago'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await desmontar(tester);
    });

    testWidgets(
      'en el celular la venta va en una barra y se revisa en una hoja',
      (tester) async {
        await preparar();
        await montar(tester, tamano: const Size(390, 844));

        expect(find.text('Lo que lleva el cliente'), findsNothing);
        await tester.tap(find.text('Arroz Costeño'));
        await tester.pump();
        expect(find.text('1 producto · ver'), findsOneWidget);
        expect(find.text('S/ 5.90'), findsWidgets);

        await tester.tap(find.text('1 producto · ver'));
        await tester.pumpAndSettle();
        expect(find.text('Lo que lleva · 1'), findsOneWidget);
        await tester.tap(find.byTooltip('Uno más'));
        await tester.pumpAndSettle();
        expect(find.text('Cobrar S/ 11.80'), findsOneWidget);
        await tester.tap(find.byTooltip('Uno menos'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Quitar'));
        await tester.pumpAndSettle();
        // Sin productos, la hoja se cierra sola y la barra desaparece.
        expect(find.text('Lo que lleva · 1'), findsNothing);
        expect(find.text('1 producto · ver'), findsNothing);
        expect(tester.takeException(), isNull);
        await desmontar(tester);
      },
    );
  });
}
