import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mi_caja/core/tema.dart';
import 'package:mi_caja/datos/local/selector_logo.dart';
import 'package:mi_caja/datos/repositorio/repositorio_demo.dart';
import 'package:mi_caja/dominio/negocio.dart';
import 'package:mi_caja/estado/estado_caja.dart';
import 'package:mi_caja/ui/negocio/logo_negocio.dart';
import 'package:mi_caja/ui/negocio/negocio_pagina.dart';
import 'package:provider/provider.dart';

/// El logo en «Datos del negocio» (Wilmer, 2026-12-03): se sube, se achica
/// y se guarda con los demás datos. Y el párrafo que explica el promedio
/// ponderado bajo «Método de valuación».
void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await initializeDateFormatting('es_PE');
  });

  group('preparar el logo', () {
    test('una imagen grande se achica a 360 px por lado, en PNG', () async {
      final listo = await LogoNegocio.preparar(await _png(1200, 600));
      expect(await _medidas(listo), (360, 180));
      expect(listo.sublist(0, 4), [137, 80, 78, 71]);
    });

    test('una alta también: manda el lado más largo', () async {
      final listo = await LogoNegocio.preparar(await _png(300, 900));
      expect(await _medidas(listo), (120, 360));
    });

    test('una chica se queda de su tamaño', () async {
      final listo = await LogoNegocio.preparar(await _png(120, 80));
      expect(await _medidas(listo), (120, 80));
    });

    test('un archivo que no es imagen avisa', () async {
      await expectLater(
        LogoNegocio.preparar(Uint8List.fromList(utf8.encode('no soy imagen'))),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'mensaje',
            contains('no es una imagen que se pueda leer'),
          ),
        ),
      );
    });
  });

  test('el negocio copia, quita y guarda su logo', () {
    final logo = Uint8List.fromList([1, 2, 3]);
    const sin = Negocio(razonSocial: 'BODEGA LIBERTAD');
    final con = sin.copiarCon(logo: logo);
    expect(sin.logo, isNull);
    expect(con.logo, logo);
    // Cambiar otro dato no lo borra.
    expect(con.copiarCon(razonSocial: 'OTRA').logo, logo);
    expect(con.copiarCon(quitarLogo: true).logo, isNull);
    expect(Negocio.desdeMapa(con.aMapa()).logo, logo);
    // SQLite puede devolverlo como una lista de enteros; vacío es sin logo.
    expect(
      Negocio.desdeMapa({
        ...con.aMapa(),
        'logo': <int>[1, 2, 3],
      }).logo,
      [1, 2, 3],
    );
    expect(
      Negocio.desdeMapa({...con.aMapa(), 'logo': Uint8List(0)}).logo,
      isNull,
    );
    expect(Negocio.desdeMapa(sin.aMapa()).logo, isNull);
  });

  group('en «Datos del negocio»', () {
    late SelectorLogo deAntes;
    setUp(() => deAntes = SelectorLogo.instancia);
    tearDown(() => SelectorLogo.instancia = deAntes);

    /// La ventana abierta sobre la app, en escritorio, con un negocio que
    /// ya tiene sus datos.
    Future<EstadoCaja> abrir(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repo = RepositorioDemo();
      await repo.guardarNegocio(
        const Negocio(razonSocial: 'BODEGA LIBERTAD', documento: '20304050601'),
      );
      final estado = EstadoCaja(repo);
      await estado.cargar();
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
                    onPressed: () => NegocioPagina.abrir(context),
                    child: const Text('Abrir datos'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Abrir datos'));
      await tester.pumpAndSettle();
      return estado;
    }

    /// Achicar la imagen es trabajo de verdad, fuera del reloj de la
    /// prueba: el toque va dentro de `runAsync` para que todo lo que sigue
    /// corra en tiempo real.
    Future<void> tocarYEsperar(WidgetTester tester, String boton) async {
      await tester.runAsync(() async {
        await tester.tap(find.text(boton));
        await Future<void>.delayed(const Duration(milliseconds: 800));
      });
      await tester.pumpAndSettle();
    }

    testWidgets('sube, quita y vuelve a subir el logo; se guarda con los '
        'demás datos', (tester) async {
      final imagen = (await tester.runAsync(() => _png(900, 300)))!;
      final selector = _SelectorFijo(() async => imagen);
      SelectorLogo.instancia = selector;
      final estado = await abrir(tester);

      // Sin logo: las iniciales, como salen hoy en los papeles.
      expect(find.text('Logo'), findsOneWidget);
      expect(find.text('BL'), findsOneWidget);
      expect(
        find.textContaining('Sin logo, tus papeles llevan las iniciales'),
        findsOneWidget,
      );
      expect(find.text('Quitar'), findsNothing);

      await tocarYEsperar(tester, 'Subir logo');
      expect(selector.veces, 1);
      expect(find.bySemanticsLabel('Logo del negocio'), findsOneWidget);
      expect(find.text('Cambiar logo'), findsOneWidget);
      expect(
        find.text('Sale en tus notas de venta, recibos y actas.'),
        findsOneWidget,
      );
      // Todavía no se guardó: se guarda con «Guardar datos».
      expect(estado.negocio.logo, isNull);

      await tester.tap(find.text('Quitar'));
      await tester.pumpAndSettle();
      expect(find.text('Subir logo'), findsOneWidget);
      expect(find.bySemanticsLabel('Logo del negocio'), findsNothing);

      await tocarYEsperar(tester, 'Subir logo');
      await tester.tap(find.text('Guardar datos'));
      await tester.pumpAndSettle();
      expect(find.byType(NegocioPagina), findsNothing);
      final guardado = estado.negocio.logo;
      expect(guardado, isNotNull);
      expect(await tester.runAsync(() => _medidas(guardado!)), (360, 120));
      // Lo demás no se tocó.
      expect(estado.negocio.razonSocial, 'BODEGA LIBERTAD');

      // Al volver a abrir, está; quitarlo y guardar lo borra.
      await tester.tap(find.text('Abrir datos'));
      await tester.pumpAndSettle();
      expect(find.text('Cambiar logo'), findsOneWidget);
      await tester.tap(find.text('Quitar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar datos'));
      await tester.pumpAndSettle();
      expect(estado.negocio.logo, isNull);
    });

    testWidgets('si no elige nada, no cambia nada', (tester) async {
      SelectorLogo.instancia = _SelectorFijo(() async => null);
      await abrir(tester);
      await tocarYEsperar(tester, 'Subir logo');
      expect(find.text('Subir logo'), findsOneWidget);
      expect(find.text('BL'), findsOneWidget);
    });

    testWidgets('lo que no es una imagen, o pesa mucho, se avisa ahí mismo', (
      tester,
    ) async {
      SelectorLogo.instancia = _SelectorFijo(
        () async => Uint8List.fromList(utf8.encode('esto es un PDF')),
      );
      final estado = await abrir(tester);
      await tocarYEsperar(tester, 'Subir logo');
      expect(
        find.text(
          'Ese archivo no es una imagen que se pueda leer. Usa el logo en '
          'PNG o JPG.',
        ),
        findsOneWidget,
      );
      expect(find.text('Subir logo'), findsOneWidget);

      SelectorLogo.instancia = _SelectorFijo(
        () async => throw const FormatException(
          'La imagen pesa más de 10 MB. Elige una más liviana, como el logo '
          'en PNG o JPG.',
        ),
      );
      await tocarYEsperar(tester, 'Subir logo');
      expect(find.textContaining('pesa más de 10 MB'), findsOneWidget);
      expect(find.textContaining('no es una imagen'), findsNothing);
      expect(estado.negocio.logo, isNull);
    });

    testWidgets('explica el promedio ponderado con un ejemplo', (tester) async {
      SelectorLogo.instancia = _SelectorFijo(() async => null);
      await abrir(tester);
      expect(find.text('Método de valuación'), findsOneWidget);
      expect(find.text('Promedio ponderado'), findsOneWidget);
      final parrafo = find.textContaining('un solo costo por unidad');
      expect(parrafo, findsOneWidget);
      // El ejemplo cuadra: 10 × 5 + 10 × 7 = 120 entre 20 = 6; 4 × 6 = 24.
      final texto = tester.widget<Text>(parrafo).data!;
      expect(texto, contains('10 unidades a S/ 5 más 10 a S/ 7'));
      expect(texto, contains('20 unidades a S/ 6'));
      expect(texto, contains('S/ 24 (S/ 6 cada una)'));
    });
  });
}

/// Un selector de prueba: sin galería ni diálogo de archivos.
class _SelectorFijo implements SelectorLogo {
  _SelectorFijo(this._elegir);

  final Future<Uint8List?> Function() _elegir;
  int veces = 0;

  @override
  Future<Uint8List?> elegir() {
    veces++;
    return _elegir();
  }
}

/// Un PNG de verdad, de un color.
Future<Uint8List> _png(int ancho, int alto) async {
  final grabadora = ui.PictureRecorder();
  ui.Canvas(grabadora).drawRect(
    ui.Rect.fromLTWH(0, 0, ancho.toDouble(), alto.toDouble()),
    ui.Paint()..color = const ui.Color(0xFF1F6F5C),
  );
  final imagen = await grabadora.endRecording().toImage(ancho, alto);
  final datos = await imagen.toByteData(format: ui.ImageByteFormat.png);
  imagen.dispose();
  return datos!.buffer.asUint8List();
}

Future<(int, int)> _medidas(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final cuadro = await codec.getNextFrame();
  final medidas = (cuadro.image.width, cuadro.image.height);
  cuadro.image.dispose();
  codec.dispose();
  return medidas;
}
