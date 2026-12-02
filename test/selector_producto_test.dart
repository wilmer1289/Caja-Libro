import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mi_caja/core/tema.dart';
import 'package:mi_caja/dominio/mercaderia.dart';
import 'package:mi_caja/ui/widgets/selector_producto.dart';

void main() {
  final creado = DateTime(2026, 12, 1);
  Mercaderia producto(String id, String codigo, String nombre) =>
      Mercaderia(id: id, codigo: codigo, nombre: nombre, creadoEn: creado);

  final catalogo = [
    producto('a', 'P001', 'Arroz Costeño 5 kg'),
    producto('b', 'P002', 'Azúcar rubia'),
    producto('c', 'P003', 'Bolsa para arroz'),
    producto('d', 'P004', 'Piña golden'),
  ];

  Future<List<String>> montar(
    WidgetTester tester, {
    List<Mercaderia>? productos,
    String? valor,
    Map<String, String> ocupados = const {},
    Future<String?> Function(String nombre)? alCrear,
  }) async {
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final elegidos = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: construirTema(),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(24),
            child: StatefulBuilder(
              builder: (context, setState) => Column(
                children: [
                  SelectorProducto(
                    productos: productos ?? catalogo,
                    valor: valor,
                    ocupados: ocupados,
                    alCrear: alCrear,
                    detalle: (p) => textoStock(p, p.id == 'a' ? 0 : 5000),
                    alElegir: (id) => setState(() {
                      elegidos.add(id);
                      valor = id;
                    }),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return elegidos;
  }

  Finder buscador() => find.byWidgetPredicate(
    (w) =>
        w is TextField &&
        w.decoration?.hintText == 'Buscar por nombre o código',
  );

  testWidgets('filtra sin tildes, elige con el dedo y muestra el elegido', (
    tester,
  ) async {
    final elegidos = await montar(tester);
    await tester.tap(find.byType(SelectorProducto));
    await tester.pumpAndSettle();

    expect(buscador(), findsOneWidget);
    expect(find.text('Arroz Costeño 5 kg'), findsOneWidget);
    expect(find.text('P001 · Sin stock'), findsOneWidget);
    expect(find.text('P002 · Hay 5 und'), findsOneWidget);

    await tester.enterText(buscador(), 'pina');
    await tester.pump();
    expect(find.text('Piña golden'), findsOneWidget);
    expect(find.text('Azúcar rubia'), findsNothing);

    await tester.tap(find.text('Piña golden'));
    await tester.pumpAndSettle();
    expect(elegidos, ['d']);
    expect(buscador(), findsNothing);
    expect(find.text('Piña golden'), findsOneWidget);
  });

  testWidgets('primero los que empiezan con la palabra; Enter elige', (
    tester,
  ) async {
    final elegidos = await montar(tester);
    await tester.tap(find.byType(SelectorProducto));
    await tester.pumpAndSettle();

    await tester.enterText(buscador(), 'ARROZ');
    await tester.pump();
    final arroz = tester.getTopLeft(find.text('Arroz Costeño 5 kg')).dy;
    final bolsa = tester.getTopLeft(find.text('Bolsa para arroz')).dy;
    expect(arroz, lessThan(bolsa));

    // La flecha baja a «Bolsa para arroz» y Enter la elige.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(elegidos, ['c']);
  });

  testWidgets('los que ya están en otra línea no se pueden elegir', (
    tester,
  ) async {
    final elegidos = await montar(
      tester,
      ocupados: {'a': 'Ya está en el producto 1'},
    );
    await tester.tap(find.byType(SelectorProducto));
    await tester.pumpAndSettle();

    expect(find.text('P001 · und · Ya está en el producto 1'), findsOneWidget);
    await tester.tap(find.text('Arroz Costeño 5 kg'));
    await tester.pump();
    expect(elegidos, isEmpty);
    expect(buscador(), findsOneWidget, reason: 'la lista sigue abierta');

    // Enter salta al primero libre: Azúcar.
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(elegidos, ['b']);
  });

  testWidgets('ofrece crear lo que no existe y elige lo creado', (
    tester,
  ) async {
    String? pedido;
    final elegidos = await montar(
      tester,
      alCrear: (nombre) async {
        pedido = nombre;
        return 'nuevo';
      },
      productos: [...catalogo, producto('nuevo', 'P005', 'Fideos')],
    );
    await tester.tap(find.byType(SelectorProducto));
    await tester.pumpAndSettle();

    await tester.enterText(buscador(), 'azucar rubia');
    await tester.pump();
    expect(find.textContaining('Crear'), findsNothing, reason: 'ya existe');

    await tester.enterText(buscador(), '  Leche   evaporada ');
    await tester.pump();
    expect(
      find.text('Ningún producto coincide con «Leche   evaporada».'),
      findsOneWidget,
    );
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(pedido, 'Leche evaporada');
    expect(elegidos, ['nuevo']);
  });

  testWidgets('con el campo enfocado, escribir abre la lista buscando', (
    tester,
  ) async {
    await montar(tester, valor: 'b');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
    await tester.pumpAndSettle();

    expect(buscador(), findsOneWidget);
    expect(tester.widget<TextField>(buscador()).controller!.text, 'b');
    expect(find.text('Bolsa para arroz'), findsOneWidget);
    expect(find.text('Piña golden'), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(buscador(), findsNothing);
    expect(find.text('Azúcar rubia'), findsOneWidget, reason: 'no cambió');
  });

  testWidgets('diez mil productos abren y filtran sin dibujarlos todos', (
    tester,
  ) async {
    final muchos = [
      for (var i = 0; i < 10000; i++)
        producto('p$i', 'P${i.toString().padLeft(5, '0')}', 'Producto $i'),
    ];
    final elegidos = await montar(tester, productos: muchos);
    await tester.tap(find.byType(SelectorProducto));
    await tester.pumpAndSettle();
    expect(find.textContaining('Producto ').evaluate().length, lessThan(30));

    await tester.enterText(buscador(), '9999');
    await tester.pump();
    await tester.tap(find.text('Producto 9999'));
    await tester.pumpAndSettle();
    expect(elegidos, ['p9999']);
  });
}
