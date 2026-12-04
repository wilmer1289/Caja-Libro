import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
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
import 'package:mi_caja/dominio/categoria.dart';
import 'package:mi_caja/dominio/efectivo.dart';
import 'package:mi_caja/dominio/enums.dart';
import 'package:mi_caja/dominio/jornada.dart';
import 'package:mi_caja/dominio/movimiento.dart';
import 'package:mi_caja/dominio/pcge.dart';
import 'package:mi_caja/dominio/usuario.dart';
import 'package:mi_caja/estado/estado_caja.dart';
import 'package:mi_caja/ui/atender/atender_pagina.dart';
import 'package:mi_caja/ui/inicio.dart';
import 'package:mi_caja/ui/inventario/inventario_ventana.dart';
import 'package:mi_caja/ui/login/login_pagina.dart';
import 'package:mi_caja/ui/puerta.dart';
import 'package:mi_caja/ui/registro/registro_hoja.dart';
import 'package:mi_caja/ui/shell/encabezado.dart';
import 'package:mi_caja/ui/shell/secciones.dart';
import 'package:mi_caja/ui/usuarios/usuarios_ventana.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Usuarios y roles: el administrador crea las cuentas, el cajero atiende y
/// paga gastos chicos en efectivo viendo sólo lo suyo, y el almacenero lleva
/// el inventario sin tocar la caja ni los precios.
void main() {
  setUpAll(() async {
    await initializeDateFormatting('es_PE');
    sqfliteFfiInit();
    Pcge.cargarDeTexto(File('assets/pcge.json').readAsStringSync());
  });

  Matcher falla(String parte) => throwsA(
    isA<ArgumentError>().having(
      (e) => '${e.message}',
      'message',
      contains(parte),
    ),
  );

  Usuario cuenta(
    String usuario, {
    Rol rol = Rol.cajero,
    VentanaCajero ventana = VentanaCajero.hoy,
    bool activo = true,
  }) => Usuario(
    id: usuario,
    usuario: usuario,
    nombre: usuario,
    rol: rol,
    clave: Clave.deFabrica,
    creadoEn: DateTime(2026, 12),
    ventana: ventana,
    activo: activo,
  );

  group('contraseñas', () {
    String hex(List<int> bytes) =>
        bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

    test('PBKDF2-HMAC-SHA256 da los valores conocidos', () {
      final clave = utf8.encode('password');
      final sal = utf8.encode('salt');
      expect(
        hex(Clave.pbkdf2(clave, sal, 1, 32)),
        '120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b',
      );
      expect(
        hex(Clave.pbkdf2(clave, sal, 2, 32)),
        'ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43',
      );
      expect(
        hex(Clave.pbkdf2(clave, sal, 4096, 32)),
        'c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a',
      );
    });

    test('se guarda la huella con su sal, nunca la contraseña', () {
      final una = Clave.huella('clave-rosa');
      final otra = Clave.huella('clave-rosa');
      expect(una, startsWith('pbkdf2-sha256\$${Clave.iteraciones}\$'));
      expect(una, isNot(contains('clave-rosa')));
      // La sal es al azar: la misma contraseña deja huellas distintas.
      expect(una, isNot(otra));
      expect(Clave.coincide('clave-rosa', una), isTrue);
      expect(Clave.coincide('clave-rosa', otra), isTrue);
      expect(Clave.coincide('Clave-rosa', una), isFalse);
      expect(Clave.coincide('', una), isFalse);
    });

    test('una huella rota o de otro tipo no deja entrar', () {
      for (final rota in [
        '',
        'usuario123',
        'md5\$1\$abc\$def',
        'pbkdf2-sha256\$0\$TWk=\$TWk=',
        'pbkdf2-sha256\$x\$TWk=\$TWk=',
        'pbkdf2-sha256\$10\$no-es-base64\$TWk=',
      ]) {
        expect(Clave.coincide('usuario123', rota), isFalse, reason: rota);
      }
    });

    test('la cuenta de fábrica entra con usuario123', () {
      expect(Clave.coincide('usuario123', Clave.deFabrica), isTrue);
      expect(Clave.coincide('usuario', Clave.deFabrica), isFalse);
      expect(
        Clave.huella('usuario123', sal: utf8.encode('Mi Caja de fabrica')),
        Clave.deFabrica,
      );
      final fabrica = Usuario.deFabrica(DateTime(2026, 12));
      expect(fabrica.usuario, 'usuario');
      expect(fabrica.rol, Rol.administrador);
      expect(fabrica.cambiarClave, isFalse);
    });

    test('pide al menos 6 caracteres y no sólo espacios', () {
      expect(Clave.problema('abc12'), contains('al menos 6'));
      expect(Clave.problema('      '), contains('sólo espacios'));
      expect(Clave.problema('clave-rosa'), isNull);
    });
  });

  group('reglas de usuarios', () {
    test(
      'el usuario va en minúsculas, sin espacios ni tildes, y no se repite',
      () {
        final rosa = cuenta('rosa');
        expect(ReglasUsuario.normalizar('  Rosa '), 'rosa');
        expect(ReglasUsuario.problemaUsuario('ro', []), contains('al menos 3'));
        expect(
          ReglasUsuario.problemaUsuario('a' * 21, []),
          contains('hasta 20'),
        );
        expect(
          ReglasUsuario.problemaUsuario('rosa quispe', []),
          contains('sin espacios'),
        );
        expect(
          ReglasUsuario.problemaUsuario('rosá', []),
          contains('sin tilde'),
        );
        expect(
          ReglasUsuario.problemaUsuario(' ROSA', [rosa]),
          'Ya hay alguien con el usuario «rosa».',
        );
        for (final bueno in ['rosa.q', 'caja2', 'ana_m', 'luis-p']) {
          expect(ReglasUsuario.problemaUsuario(bueno, [rosa]), isNull);
        }
      },
    );

    test('el nombre es obligatorio y corto', () {
      expect(
        ReglasUsuario.problemaNombre('   '),
        contains('Escribe el nombre'),
      );
      expect(ReglasUsuario.problemaNombre('a' * 41), contains('hasta 40'));
      expect(ReglasUsuario.problemaNombre('Rosa Quispe'), isNull);
    });

    test('siempre queda un administrador que pueda entrar', () {
      final jefe = cuenta('jefe', rol: Rol.administrador);
      final rosa = cuenta('rosa');
      final todos = [jefe, rosa];
      expect(
        ReglasUsuario.problemaAdministradores(
          todos,
          jefe.copiarCon(activo: false),
        ),
        contains('al menos un administrador'),
      );
      expect(
        ReglasUsuario.problemaAdministradores(
          todos,
          jefe.copiarCon(rol: Rol.cajero),
        ),
        isNotNull,
      );
      expect(
        ReglasUsuario.problemaAdministradores(
          todos,
          rosa.copiarCon(activo: false),
        ),
        isNull,
      );
      // Con otro administrador activo, el primero sí puede dejar de serlo.
      final otra = cuenta('otra', rol: Rol.administrador);
      expect(
        ReglasUsuario.problemaAdministradores([
          ...todos,
          otra,
        ], jefe.copiarCon(activo: false)),
        isNull,
      );
    });

    test('la ventana del cajero se cuenta desde hoy', () {
      final ahora = DateTime(2026, 12, 3, 15, 30);
      expect(VentanaCajero.hoy.desde(ahora), DateTime(2026, 12, 3));
      expect(VentanaCajero.semana.desde(ahora), DateTime(2026, 11, 27));
      expect(VentanaCajero.mes.desde(ahora), DateTime(2026, 12));
      // Siete días que cruzan el mes.
      expect(
        VentanaCajero.semana.desde(DateTime(2026, 3, 2, 8)),
        DateTime(2026, 2, 24),
      );
    });

    test('un texto que no se reconoce queda en lo que menos ve', () {
      expect(Rol.desdeTexto('jefe'), Rol.cajero);
      expect(Rol.desdeTexto(null), Rol.cajero);
      expect(Rol.desdeTexto('almacenero'), Rol.almacenero);
      expect(VentanaCajero.desdeTexto('anio'), VentanaCajero.hoy);
      expect(VentanaCajero.desdeTexto('mes'), VentanaCajero.mes);
    });

    test('se guarda y se lee igual', () {
      final rosa = Usuario(
        id: 'u1',
        usuario: 'rosa',
        nombre: 'Rosa Quispe',
        rol: Rol.cajero,
        clave: Clave.deFabrica,
        creadoEn: DateTime(2026, 12, 3, 9, 15),
        ventana: VentanaCajero.semana,
        activo: false,
        cambiarClave: true,
        creadoPor: 'usuario',
      );
      final leida = Usuario.desdeMapa(rosa.aMapa());
      expect(leida.aMapa(), rosa.aMapa());
      expect(leida.inicial, 'R');
      expect(leida.permisos.esCajero, isTrue);
      expect(leida.permisos.ventana, VentanaCajero.semana);
      expect(leida.permisos.usuario, 'rosa');
    });
  });

  group('permisos', () {
    final ahora = DateTime(2026, 12, 3, 15, 30);
    Movimiento mov(String? quien, DateTime fecha) => Movimiento(
      id: '$quien-${fecha.day}',
      numero: 1,
      tipo: Tipo.salio,
      centavos: 500,
      categoriaId: 'suministros',
      concepto: 'Bolsa de hielo',
      medio: MedioPago.efectivo,
      fecha: fecha,
      creadoEn: fecha,
      actualizadoEn: fecha,
      sync: EstadoSync.local,
      registradoPor: quien,
    );

    test('el administrador hace y ve todo', () {
      const p = Permisos.administrador;
      for (final c in Categoria.todas) {
        expect(p.usaCategoria(c), isTrue, reason: c.id);
      }
      expect(p.usaMedio(Tipo.salio, MedioPago.yape), isTrue);
      expect(p.desde(ahora), isNull);
      expect(p.alcanza(mov('rosa', DateTime(2020)), ahora), isTrue);
      expect([
        p.veLibros,
        p.anula,
        p.cambiaFecha,
        p.ponePrecio,
        p.administraUsuarios,
        p.cuentaFondo,
        p.registraCompras,
        p.usaCaja,
        p.veInventario,
      ], everyElement(isTrue));
    });

    test('el cajero cobra y paga gastos chicos, sólo en efectivo', () {
      const p = Permisos(Rol.cajero, usuario: 'rosa');
      bool usa(String id) => p.usaCategoria(Categoria.porId(id));
      for (final id in [
        'ventas',
        'cobros_fiado',
        'anticipos',
        'suministros',
        'servicios',
        'luz',
        'agua',
        'internet',
        'telefono',
      ]) {
        expect(usa(id), isTrue, reason: id);
      }
      for (final id in [
        'otros_ingresos',
        'mercaderia',
        'proveedores',
        'alquiler',
        'sueldos',
        'pago_prestamo',
        'otros_egresos',
      ]) {
        expect(usa(id), isFalse, reason: id);
      }
      expect(p.usaMedio(Tipo.salio, MedioPago.efectivo), isTrue);
      expect(p.usaMedio(Tipo.salio, MedioPago.yape), isFalse);
      expect(p.usaMedio(Tipo.salio, MedioPago.transferencia), isFalse);
      // Cobra como pague el cliente.
      expect(p.usaMedio(Tipo.entro, MedioPago.yape), isTrue);
      expect([
        p.veLibros,
        p.anula,
        p.cambiaFecha,
        p.ponePrecio,
        p.administraUsuarios,
        p.cuentaFondo,
        p.veInventario,
      ], everyElement(isFalse));
      expect(p.usaCaja, isTrue);
    });

    test('el cajero ve lo suyo, por los días que le dieron', () {
      const semana = Permisos(
        Rol.cajero,
        ventana: VentanaCajero.semana,
        usuario: 'rosa',
      );
      expect(semana.desde(ahora), DateTime(2026, 11, 27));
      expect(semana.alcanza(mov('rosa', ahora), ahora), isTrue);
      expect(
        semana.alcanza(mov('rosa', DateTime(2026, 11, 27)), ahora),
        isTrue,
      );
      expect(
        semana.alcanza(mov('rosa', DateTime(2026, 11, 26, 23, 59)), ahora),
        isFalse,
      );
      // Lo que registró otro, aunque sea de hoy, no.
      expect(semana.alcanza(mov('ana', ahora), ahora), isFalse);
      expect(semana.alcanza(mov(null, ahora), ahora), isFalse);

      const hoy = Permisos(Rol.cajero, usuario: 'rosa');
      expect(
        hoy.alcanza(mov('rosa', DateTime(2026, 12, 2, 22)), ahora),
        isFalse,
      );
      expect(hoy.veFecha(DateTime(2026, 12, 3), ahora), isTrue);
      expect(hoy.veFecha(DateTime(2026, 12, 2), ahora), isFalse);
    });

    test('el almacenero lleva el inventario y no toca la caja', () {
      const p = Permisos(Rol.almacenero, usuario: 'pedro');
      expect(p.usaCaja, isFalse);
      expect(p.veInventario, isTrue);
      expect(p.ajustaInventario, isTrue);
      expect([
        p.registraCompras,
        p.ponePrecio,
        p.cierraMes,
        p.importaProductos,
        p.cargaInventarioInicial,
        p.veLibros,
      ], everyElement(isFalse));
      expect(Categoria.todas.where(p.usaCategoria), isEmpty);
      expect(p.alcanza(mov('pedro', ahora), ahora), isFalse);
    });

    test('cada rol ve sus secciones', () {
      expect(Seccion.visiblesPara(Permisos.administrador), [
        for (var i = 0; i < Seccion.todas.length; i++) i,
      ]);
      expect(Seccion.visiblesPara(const Permisos(Rol.cajero)), [
        Seccion.iArqueo,
        Seccion.iHistorial,
      ]);
      expect(Seccion.visiblesPara(const Permisos(Rol.almacenero)), isEmpty);
    });
  });

  for (final web in [false, true]) {
    group(web ? 'usuarios en la demo web' : 'usuarios en SQLite', () {
      late RepositorioMovimientos repo;
      Database? db;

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
      });
      tearDown(() async {
        await db?.close();
        db = null;
      });

      Future<Usuario> crearRosa({
        Rol rol = Rol.cajero,
        VentanaCajero ventana = VentanaCajero.hoy,
      }) => repo.crearUsuario(
        nombre: '  Rosa Quispe ',
        usuario: ' Rosa ',
        clave: 'clave-rosa',
        rol: rol,
        ventana: ventana,
        creadoPor: 'usuario',
      );

      test('trae la cuenta de fábrica, que entra con usuario123', () async {
        final todos = await repo.leerUsuarios();
        expect(todos, hasLength(1));
        expect(todos.single.id, Usuario.idDeFabrica);
        expect(todos.single.rol, Rol.administrador);

        expect(
          (await repo.verificarUsuario('usuario', 'usuario123'))?.id,
          Usuario.idDeFabrica,
        );
        // El teclado del celular pone mayúscula y espacios solo.
        expect(
          await repo.verificarUsuario(' Usuario ', 'usuario123'),
          isNotNull,
        );
        expect(await repo.verificarUsuario('usuario', 'Usuario123'), isNull);
        expect(await repo.verificarUsuario('nadie', 'usuario123'), isNull);
      });

      test(
        'crea un usuario con su huella; la primera vez elige su contraseña',
        () async {
          final rosa = await crearRosa(ventana: VentanaCajero.semana);
          expect(rosa.usuario, 'rosa');
          expect(rosa.nombre, 'Rosa Quispe');
          expect(rosa.rol, Rol.cajero);
          expect(rosa.ventana, VentanaCajero.semana);
          expect(rosa.activo, isTrue);
          expect(rosa.cambiarClave, isTrue);
          expect(rosa.creadoPor, 'usuario');
          expect(rosa.clave, isNot(contains('clave-rosa')));

          final guardada = (await repo.leerUsuarios()).last;
          expect(guardada.aMapa(), rosa.aMapa());
          expect(
            (await repo.verificarUsuario('rosa', 'clave-rosa'))?.id,
            rosa.id,
          );

          await expectLater(
            repo.crearUsuario(
              nombre: 'Otra Rosa',
              usuario: 'ROSA',
              clave: 'otra-clave',
              rol: Rol.cajero,
            ),
            falla('Ya hay alguien con el usuario «rosa»'),
          );
          await expectLater(
            repo.crearUsuario(
              nombre: 'Pedro',
              usuario: 'pe',
              clave: 'clave-pedro',
              rol: Rol.almacenero,
            ),
            falla('al menos 3'),
          );
          await expectLater(
            repo.crearUsuario(
              nombre: 'Pedro',
              usuario: 'pedro',
              clave: 'corta',
              rol: Rol.almacenero,
            ),
            falla('al menos 6'),
          );
          await expectLater(
            repo.crearUsuario(
              nombre: ' ',
              usuario: 'pedro',
              clave: 'clave-pedro',
              rol: Rol.almacenero,
            ),
            falla('Escribe el nombre'),
          );
          expect(await repo.leerUsuarios(), hasLength(2));
        },
      );

      test(
        'cambia nombre, rol y ventana; siempre queda un administrador',
        () async {
          final rosa = await crearRosa();
          final cambiada = await repo.cambiarUsuario(
            rosa.id,
            nombre: ' Rosa Q. ',
            ventana: VentanaCajero.mes,
          );
          expect(cambiada.nombre, 'Rosa Q.');
          expect(cambiada.usuario, 'rosa');
          expect(cambiada.ventana, VentanaCajero.mes);
          expect(cambiada.clave, rosa.clave);
          expect((await repo.leerUsuarios()).last.aMapa(), cambiada.aMapa());

          // Desactivada todavía se encuentra: quien entra le dice que no.
          await repo.cambiarUsuario(rosa.id, activo: false);
          expect(
            (await repo.verificarUsuario('rosa', 'clave-rosa'))?.activo,
            isFalse,
          );

          await expectLater(
            repo.cambiarUsuario(Usuario.idDeFabrica, activo: false),
            falla('al menos un administrador'),
          );
          await expectLater(
            repo.cambiarUsuario(Usuario.idDeFabrica, rol: Rol.cajero),
            falla('al menos un administrador'),
          );
          await expectLater(
            repo.cambiarUsuario(rosa.id, nombre: ''),
            falla('Escribe el nombre'),
          );
          await expectLater(
            repo.cambiarUsuario('no-existe', nombre: 'Nadie'),
            falla('Ese usuario no existe'),
          );

          // Con otra administradora activa, la de fábrica ya se puede apagar.
          await repo.cambiarUsuario(
            rosa.id,
            rol: Rol.administrador,
            activo: true,
          );
          final fabrica = await repo.cambiarUsuario(
            Usuario.idDeFabrica,
            activo: false,
          );
          expect(fabrica.activo, isFalse);
        },
      );

      test('cada uno cambia la suya; el administrador la restablece', () async {
        final rosa = await crearRosa();

        // La primera vez no se pide la actual: la acaba de escribir.
        var r = await repo.cambiarClave(rosa.id, nueva: 'rosa-propia');
        expect(r.cambiarClave, isFalse);
        expect(await repo.verificarUsuario('rosa', 'clave-rosa'), isNull);
        expect(
          (await repo.verificarUsuario('rosa', 'rosa-propia'))?.cambiarClave,
          isFalse,
        );

        // Después sí.
        await expectLater(
          repo.cambiarClave(rosa.id, nueva: 'otra-mas'),
          falla('La contraseña actual no es esa'),
        );
        await expectLater(
          repo.cambiarClave(rosa.id, actual: 'no-es-esa', nueva: 'otra-mas'),
          falla('La contraseña actual no es esa'),
        );
        await expectLater(
          repo.cambiarClave(
            rosa.id,
            actual: 'rosa-propia',
            nueva: 'rosa-propia',
          ),
          falla('tiene que ser distinta'),
        );
        await expectLater(
          repo.cambiarClave(rosa.id, actual: 'rosa-propia', nueva: 'corta'),
          falla('al menos 6'),
        );
        r = await repo.cambiarClave(
          rosa.id,
          actual: 'rosa-propia',
          nueva: 'rosa-2027',
        );
        expect(await repo.verificarUsuario('rosa', 'rosa-2027'), isNotNull);

        // La olvidó: el administrador le pone una y al entrar elige otra.
        r = await repo.restablecerClave(rosa.id, 'temporal-1');
        expect(r.cambiarClave, isTrue);
        expect(await repo.verificarUsuario('rosa', 'rosa-2027'), isNull);
        expect(
          (await repo.verificarUsuario('rosa', 'temporal-1'))?.cambiarClave,
          isTrue,
        );
        await expectLater(
          repo.restablecerClave(rosa.id, '12345'),
          falla('al menos 6'),
        );
      });
    });
  }

  test('una base v12 abre en v13 con la cuenta de fábrica', () async {
    final dir = await Directory.systemTemp.createTemp('mi_caja_v13_');
    final ruta = '${dir.path}/prueba.db';
    Database? db;
    Future<List<Object?>> tablas(Database db) async => [
      for (final f in await db.query('sqlite_master', where: "type = 'table'"))
        f['name'],
    ];
    try {
      db = await databaseFactoryFfi.openDatabase(
        ruta,
        options: OpenDatabaseOptions(
          version: 12,
          onCreate: (db, _) async {
            for (final sql in [
              Esquema.crearMercaderias,
              Esquema.crearMovimientos,
              Esquema.crearNegocio,
              Esquema.crearCategorias,
              Esquema.crearJornadas,
              Esquema.crearFondo,
              Esquema.crearKardex,
              Esquema.crearCierres,
              Esquema.crearBoletasDia,
            ]) {
              await db.execute(sql);
            }
          },
        ),
      );
      expect(await tablas(db), isNot(contains(Esquema.tablaUsuarios)));
      await db.close();

      db = await databaseFactoryFfi.openDatabase(
        ruta,
        options: BaseDatos.opciones,
      );
      expect(await db.getVersion(), Esquema.version);
      expect(await tablas(db), contains(Esquema.tablaUsuarios));
      final filas = await db.query(Esquema.tablaUsuarios);
      expect(filas, hasLength(1));
      final fabrica = Usuario.desdeMapa(filas.single);
      expect(fabrica.id, Usuario.idDeFabrica);
      expect(fabrica.usuario, Usuario.usuarioDeFabrica);
      expect(fabrica.rol, Rol.administrador);
      expect(fabrica.clave, Clave.deFabrica);
      expect(fabrica.cambiarClave, isFalse);

      final repo = RepositorioMovimientos(
        dao: MovimientoDao(database: db),
        negocioDao: NegocioDao(database: db),
        categoriaDao: CategoriaDao(database: db),
        jornadaDao: JornadaDao(database: db),
        fondoDao: FondoDao(database: db),
      );
      expect(
        (await repo.verificarUsuario('usuario', 'usuario123'))?.rol,
        Rol.administrador,
      );
    } finally {
      await db?.close();
      await dir.delete(recursive: true);
    }
  });

  group('lo que la app no deja hacer a cada rol', () {
    late EstadoCaja estado;
    late Usuario admin;
    late Usuario rosa;

    /// El administrador cuenta el efectivo, abre la caja y crea a Rosa.
    setUp(() async {
      estado = EstadoCaja(RepositorioDemo());
      await estado.cargar();
      admin = estado.usuarios.single;
      estado.iniciarSesion(admin);
      await estado.contarFondo(
        const Conteo({10000: 5}),
        usuario: admin.usuario,
      );
      await estado.abrirCaja(
        apertura: 10000,
        inicio: InicioCaja.primera,
        responsable: 'Rosa Quispe',
        usuario: admin.usuario,
      );
      rosa = await estado.crearUsuario(
        nombre: 'Rosa Quispe',
        usuario: 'rosa',
        clave: 'clave-rosa',
        rol: Rol.cajero,
      );
    });
    tearDown(() => estado.dispose());

    Future<Movimiento> gasto({
      String categoria = 'suministros',
      MedioPago medio = MedioPago.efectivo,
      DateTime? fecha,
      int centavos = 500,
    }) => estado.registrar(
      tipo: Tipo.salio,
      centavos: centavos,
      categoriaId: categoria,
      concepto: 'Bolsa de hielo',
      medio: medio,
      numeroTransaccion: medio == MedioPago.efectivo ? null : '0001',
      fecha: fecha ?? DateTime.now(),
    );

    test('el administrador crea usuarios y queda como quien los creó', () {
      expect(rosa.creadoPor, admin.usuario);
      expect(estado.usuarios.map((u) => u.usuario), ['usuario', 'rosa']);
      expect(estado.nombreDe('rosa'), 'Rosa Quispe');
      // Lo anotado antes de que hubiera usuarios queda como se escribió.
      expect(estado.nombreDe('Ana'), 'Ana');
      expect(estado.nombreDe(null), '');
    });

    test('el cajero paga gastos chicos en efectivo y nada más', () async {
      estado.iniciarSesion(rosa);
      expect(estado.nombreUsuario, 'Rosa Quispe');
      final hielo = await gasto();
      expect(hielo.registradoPor, 'rosa');

      await expectLater(
        gasto(medio: MedioPago.yape),
        falla('Los gastos se pagan en efectivo'),
      );
      await expectLater(
        gasto(categoria: 'mercaderia'),
        falla('Eso lo registra el administrador'),
      );
      await expectLater(
        gasto(categoria: 'alquiler'),
        falla('Eso lo registra el administrador'),
      );
      await expectLater(
        estado.registrar(
          tipo: Tipo.entro,
          centavos: 1000,
          categoriaId: 'otros_ingresos',
          concepto: 'Préstamo',
          medio: MedioPago.efectivo,
          fecha: DateTime.now(),
        ),
        falla('Eso lo registra el administrador'),
      );
      await expectLater(
        gasto(fecha: DateTime.now().subtract(const Duration(days: 1))),
        falla('Solo el administrador registra con otra fecha'),
      );
    });

    test(
      'el cajero no anula ni cambia precios, usuarios ni el fondo',
      () async {
        final luz = await gasto(categoria: 'luz', centavos: 1000);
        estado.iniciarSesion(rosa);
        final hielo = await gasto();

        await expectLater(
          estado.eliminar(hielo),
          falla('Solo el administrador anula'),
        );
        await expectLater(
          estado.eliminar(luz),
          falla('Solo el administrador anula'),
        );
        await expectLater(
          estado.crearUsuario(
            nombre: 'Pedro',
            usuario: 'pedro',
            clave: 'clave-pedro',
            rol: Rol.almacenero,
          ),
          falla('Solo el administrador crea usuarios'),
        );
        await expectLater(
          estado.cambiarUsuario(rosa.id, ventana: VentanaCajero.mes),
          falla('Solo el administrador cambia los usuarios'),
        );
        await expectLater(
          estado.restablecerClave(rosa.id, 'otra-clave'),
          falla('Solo el administrador restablece'),
        );
        expect(
          () => estado.corregirFondo(const Conteo({10000: 4}), usuario: 'rosa'),
          falla('lo corrige el administrador'),
        );
        await expectLater(
          estado.guardarProducto(nombre: 'Fideos', precioVenta: 250),
          falla('Solo el administrador pone o cambia el precio'),
        );
      },
    );

    test('el cajero ve lo suyo y las cajas de su ventana', () async {
      await gasto(categoria: 'luz', centavos: 1000);
      expect(estado.periodosCajas, PeriodoCajas.values);

      estado.iniciarSesion(rosa);
      await gasto();
      expect(estado.historial.map((m) => m.registradoPor), ['rosa']);
      expect(estado.periodosCajas, [PeriodoCajas.hoy]);

      estado.iniciarSesion(admin);
      expect(estado.historial, hasLength(2));
      final semana = await estado.cambiarUsuario(
        rosa.id,
        ventana: VentanaCajero.semana,
      );
      estado.iniciarSesion(semana);
      expect(estado.periodosCajas, [PeriodoCajas.hoy, PeriodoCajas.semana]);
    });

    test('el almacenero no registra plata', () async {
      final pedro = await estado.crearUsuario(
        nombre: 'Pedro Huamán',
        usuario: 'pedro',
        clave: 'clave-pedro',
        rol: Rol.almacenero,
      );
      await gasto(categoria: 'luz', centavos: 1000);
      estado.iniciarSesion(pedro);
      expect(estado.historial, isEmpty);
      await expectLater(gasto(), falla('Tu usuario no registra plata'));
    });

    test('nadie se desactiva ni se baja de administrador solo', () async {
      await expectLater(
        estado.cambiarUsuario(admin.id, activo: false),
        falla('No puedes desactivarte'),
      );
      await expectLater(
        estado.cambiarUsuario(admin.id, rol: Rol.cajero),
        falla('No puedes desactivarte'),
      );
      // A otro sí: Rosa deja de entrar.
      final apagada = await estado.cambiarUsuario(rosa.id, activo: false);
      expect(apagada.activo, isFalse);
      expect(estado.usuarios.last.activo, isFalse);
    });

    test('al cambiar su contraseña, la sesión queda con la nueva', () async {
      estado.iniciarSesion(rosa);
      final propia = await estado.cambiarMiClave(nueva: 'rosa-propia');
      expect(estado.sesion?.cambiarClave, isFalse);
      expect(Clave.coincide('rosa-propia', estado.sesion!.clave), isTrue);
      expect(propia.id, rosa.id);
      await expectLater(
        estado.cambiarMiClave(nueva: 'otra-mas'),
        falla('La contraseña actual no es esa'),
      );

      estado.cerrarSesion();
      expect(estado.sesion, isNull);
      expect(estado.usuario, '');
      await expectLater(
        estado.cambiarMiClave(nueva: 'otra-mas'),
        falla('Primero entra con tu usuario'),
      );
    });
  });

  group('pantallas por rol', () {
    /// La app de la demo con el administrador adentro; con caja abierta si
    /// se pide, para registrar en efectivo.
    Future<EstadoCaja> preparar({bool conCaja = false}) async {
      final estado = EstadoCaja(RepositorioDemo());
      await estado.cargar();
      final admin = estado.usuarios.single;
      estado.iniciarSesion(admin);
      if (conCaja) {
        await estado.contarFondo(
          const Conteo({10000: 5}),
          usuario: admin.usuario,
        );
        await estado.abrirCaja(
          apertura: 10000,
          inicio: InicioCaja.primera,
          responsable: 'Rosa Quispe',
          usuario: admin.usuario,
        );
      }
      return estado;
    }

    Future<Usuario> crear(
      EstadoCaja estado,
      String usuario,
      String nombre,
      Rol rol,
    ) => estado.crearUsuario(
      nombre: nombre,
      usuario: usuario,
      clave: 'clave-$usuario',
      rol: rol,
    );

    Future<void> montar(
      WidgetTester tester,
      EstadoCaja estado,
      Widget home, {
      Size tamano = const Size(1280, 800),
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
            home: home,
          ),
        ),
      );
    }

    /// Un botón que abre lo que se quiere probar.
    Widget boton(String texto, void Function(BuildContext context) abrir) =>
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => abrir(context),
                child: Text(texto),
              ),
            ),
          ),
        );

    /// Los personajes del login animan en bucle: `pumpAndSettle` no
    /// terminaría, así que se avanza el reloj a mano.
    Future<void> avanzar(WidgetTester tester, [int veces = 30]) async {
      for (var i = 0; i < veces; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> desmontar(WidgetTester tester, EstadoCaja estado) async {
      await tester.pumpWidget(const SizedBox.shrink());
      estado.dispose();
    }

    testWidgets('el administrador crea un cajero desde «Usuarios»', (
      tester,
    ) async {
      final estado = await preparar();
      await montar(
        tester,
        estado,
        boton('Abrir usuarios', UsuariosVentana.abrir),
      );
      await tester.tap(find.text('Abrir usuarios'));
      await tester.pumpAndSettle();

      expect(find.text('Usuarios'), findsOneWidget);
      expect(
        find.textContaining('todavía entra con la contraseña de fábrica'),
        findsOneWidget,
      );
      expect(find.text('Cambiarla ahora'), findsOneWidget);
      expect(find.text('Tú'), findsOneWidget);

      await tester.tap(find.text('Nuevo usuario'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Nombre'),
        'Rosa Quispe',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Usuario para entrar'),
        'Rosa',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Contraseña para la primera vez'),
        'clave-rosa',
      );
      await tester.ensureVisible(find.text(Rol.cajero.etiqueta));
      await tester.tap(find.text(Rol.cajero.etiqueta));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(VentanaCajero.semana.etiqueta));
      await tester.tap(find.text(VentanaCajero.semana.etiqueta));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Crear usuario'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Listo: Rosa Quispe entra con «rosa»'),
        findsOneWidget,
      );
      expect(find.text('Falta que elija su contraseña'), findsOneWidget);
      final rosa = estado.usuarios.last;
      expect(rosa.usuario, 'rosa');
      expect(rosa.rol, Rol.cajero);
      expect(rosa.ventana, VentanaCajero.semana);
      expect(rosa.cambiarClave, isTrue);
      expect(rosa.creadoPor, 'usuario');
      await desmontar(tester, estado);
    });

    testWidgets('al entrar por primera vez elige su contraseña, o vuelve', (
      tester,
    ) async {
      final estado = await preparar();
      await crear(estado, 'rosa', 'Rosa Quispe', Rol.cajero);
      estado.cerrarSesion();
      await montar(tester, estado, const Puerta());
      await tester.pump();

      Future<void> entrar() async {
        await tester.enterText(find.byType(TextField).first, 'rosa');
        await tester.enterText(find.byType(TextField).last, 'clave-rosa');
        await tester.tap(find.text('Entrar a mi caja'));
        await tester.pump();
        await tester.pump();
        await tester.pump(duracionFestejo + const Duration(milliseconds: 50));
        await avanzar(tester, 10);
      }

      await entrar();
      expect(find.text('Elige tu contraseña'), findsOneWidget);
      // Acaba de escribir la que le dieron: no se la vuelve a pedir.
      expect(find.text('Contraseña actual'), findsNothing);

      // «Salir» vuelve al login, sin nadie adentro.
      await tester.tap(find.text('Salir'));
      await avanzar(tester, 10);
      expect(find.text('Entrar a mi caja'), findsOneWidget);
      expect(estado.sesion, isNull);

      await entrar();
      await tester.enterText(
        find.widgetWithText(TextField, 'Contraseña nueva'),
        'rosa-propia',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Repítela'),
        'rosa-otra',
      );
      await tester.tap(find.text('Guardar y entrar'));
      await avanzar(tester, 5);
      expect(find.text('No es igual a la de arriba.'), findsOneWidget);

      await tester.enterText(
        find.widgetWithText(TextField, 'Repítela'),
        'rosa-propia',
      );
      await tester.tap(find.text('Guardar y entrar'));
      await avanzar(tester);
      expect(find.text('Elige tu contraseña'), findsNothing);
      expect(estado.sesion?.usuario, 'rosa');
      expect(estado.sesion?.cambiarClave, isFalse);
      expect(await estado.verificarUsuario('rosa', 'rosa-propia'), isNotNull);
      // Ya adentro, como cajera.
      expect(find.text('Historial'), findsWidgets);
      expect(find.text('Libro diario'), findsNothing);
      await desmontar(tester, estado);
    });

    testWidgets(
      'el cajero ve su caja y su historial, sin lo del administrador',
      (tester) async {
        final estado = await preparar();
        final rosa = await crear(estado, 'rosa', 'Rosa Quispe', Rol.cajero);
        estado.cerrarSesion();
        await montar(tester, estado, Inicio(sesion: rosa, onSalir: () {}));
        await avanzar(tester);

        expect(find.text('Arqueo de caja'), findsWidgets);
        expect(find.text('Historial'), findsWidgets);
        for (final ajeno in [
          'Resumen',
          'Caja y bancos',
          'Reportes',
          'Libro diario',
          'Formatos oficiales',
          'Inventario',
        ]) {
          expect(find.text(ajeno), findsNothing, reason: ajeno);
        }
        // La saluda por su nombre y espera a que el administrador cuente.
        expect(find.textContaining('Rosa Quispe'), findsWidgets);
        expect(
          find.textContaining(
            'el administrador cuenta el efectivo del negocio',
          ),
          findsOneWidget,
        );

        await tester.tap(find.byType(MenuUsuario));
        await avanzar(tester, 10);
        expect(find.text('Cambiar mi contraseña'), findsOneWidget);
        expect(find.text('Cerrar sesión'), findsOneWidget);
        expect(find.text(Rol.cajero.etiqueta), findsWidgets);
        expect(find.text('Usuarios'), findsNothing);
        expect(find.text('Datos del negocio'), findsNothing);
        await desmontar(tester, estado);
      },
    );

    testWidgets('el cajero abre su caja sin ver lo guardado aparte', (
      tester,
    ) async {
      final estado = await preparar();
      await estado.contarFondo(const Conteo({10000: 5}), usuario: 'usuario');
      final rosa = await crear(estado, 'rosa', 'Rosa Quispe', Rol.cajero);
      estado.cerrarSesion();
      await montar(
        tester,
        estado,
        Inicio(sesion: rosa, onSalir: () {}),
        tamano: const Size(1280, 1000),
      );
      await avanzar(tester);

      expect(find.text('Abre tu primera caja'), findsOneWidget);
      expect(find.text('Lo sacas de lo guardado aparte'), findsOneWidget);
      expect(find.text('Guardado aparte'), findsNothing);
      expect(find.text('Tienes en total'), findsNothing);
      expect(find.text('Efectivo del negocio'), findsNothing);
      await desmontar(tester, estado);
    });

    testWidgets('el almacenero entra directo al inventario, sin la caja', (
      tester,
    ) async {
      final estado = await preparar();
      final pedro = await crear(
        estado,
        'pedro',
        'Pedro Huamán',
        Rol.almacenero,
      );
      estado.cerrarSesion();
      await montar(tester, estado, Inicio(sesion: pedro, onSalir: () {}));
      await avanzar(tester);

      expect(find.byType(InventarioVentana), findsOneWidget);
      expect(find.text('Nuevo producto'), findsOneWidget);
      for (final ajeno in [
        'Mi Caja',
        'Cerrar mes',
        'Registrar compra',
        'Importar Excel',
        'Arqueo de caja',
      ]) {
        expect(find.text(ajeno), findsNothing, reason: ajeno);
      }

      await tester.tap(find.byType(MenuUsuario));
      await avanzar(tester, 10);
      expect(find.text('Cambiar mi contraseña'), findsOneWidget);
      expect(find.text(Rol.almacenero.etiqueta), findsWidgets);
      expect(find.text('Usuarios'), findsNothing);
      await desmontar(tester, estado);
    });

    testWidgets(
      'en «Salió» el cajero sólo paga en efectivo y con fecha de hoy',
      (tester) async {
        final estado = await preparar(conCaja: true);
        final rosa = await crear(estado, 'rosa', 'Rosa Quispe', Rol.cajero);
        estado.iniciarSesion(rosa);
        await montar(
          tester,
          estado,
          boton('Abrir registro', (c) => RegistroHoja.abrir(c, Tipo.salio)),
          tamano: const Size(1280, 1400),
        );
        await tester.tap(find.text('Abrir registro'));
        await tester.pumpAndSettle();

        Finder texto(String t) => find.text(t, skipOffstage: false);
        expect(texto('Luz'), findsOneWidget);
        for (final ajeno in ['Mercadería', 'Alquiler', 'Sueldos']) {
          expect(texto(ajeno), findsNothing, reason: ajeno);
        }
        expect(texto(MedioPago.efectivo.etiqueta), findsWidgets);
        expect(texto(MedioPago.yape.etiqueta), findsNothing);
        expect(texto(MedioPago.transferencia.etiqueta), findsNothing);
        expect(
          texto('Los gastos se pagan con la plata de tu caja.'),
          findsOneWidget,
        );
        expect(
          texto('Sólo el administrador registra con otra fecha.'),
          findsOneWidget,
        );
        await desmontar(tester, estado);
      },
    );

    testWidgets('en «Atender», sin precio el cajero avisa al administrador', (
      tester,
    ) async {
      final estado = await preparar();
      await estado.crearProducto(
        const ProductoPorImportar(
          nombre: 'Azúcar rubia',
          cantidad: 5000,
          costoTotal: 1500,
        ),
      );
      final rosa = await crear(estado, 'rosa', 'Rosa Quispe', Rol.cajero);
      estado.iniciarSesion(rosa);
      await montar(tester, estado, boton('Ir a atender', AtenderPagina.abrir));
      await tester.tap(find.text('Ir a atender'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Azúcar rubia'));
      await tester.pump();
      expect(
        find.text('Falta precio, avisa al administrador.'),
        findsOneWidget,
      );
      expect(find.textContaining('Lo que lleva ·'), findsNothing);
      await desmontar(tester, estado);
    });
  });
}
