import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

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
      // Nadie le puso la suya: no hay copia que ver.
      expect(fabrica.claveGuardada, isNull);
    });

    test('pide al menos 6 caracteres y no sólo espacios', () {
      expect(Clave.problema('abc12'), contains('al menos 6'));
      expect(Clave.problema('      '), contains('sólo espacios'));
      expect(Clave.problema('clave-rosa'), isNull);
    });
  });

  group('la copia de las contraseñas (llavero)', () {
    final huella = Clave.huella('clave-del-jefe');
    final llave = Llavero.llaveDe('clave-del-jefe', huella)!;

    test('la llave sale de la contraseña y de la sal de su huella', () {
      expect(llave, hasLength(32));
      expect(Llavero.llaveDe('clave-del-jefe', huella), llave);
      // Otra contraseña u otra sal: otra llave.
      expect(Llavero.llaveDe('otra-clave', huella), isNot(llave));
      expect(
        Llavero.llaveDe('clave-del-jefe', Clave.huella('clave-del-jefe')),
        isNot(llave),
      );
      // No es la huella: con la huella guardada no se arma la llave.
      final partes = Clave.partes(huella)!;
      expect(llave, isNot(partes.derivada));
      expect(Llavero.llaveDe('clave-del-jefe', 'no-es-huella'), isNull);
    });

    test('cifra y descifra; cada vez sale distinto', () {
      final una = Llavero.cifrar(llave, 'clave-rosa');
      final otra = Llavero.cifrar(llave, 'clave-rosa');
      expect(una, startsWith('v1\$'));
      expect(una, isNot(contains('clave-rosa')));
      expect(una, isNot(otra));
      expect(Llavero.descifrar(llave, una), 'clave-rosa');
      expect(Llavero.descifrar(llave, otra), 'clave-rosa');
      // Con tildes y eñes también.
      expect(
        Llavero.descifrar(llave, Llavero.cifrar(llave, 'Ñandú-2026')),
        'Ñandú-2026',
      );
    });

    test('con otra llave, o si la tocaron, no se lee', () {
      final guardada = Llavero.cifrar(llave, 'clave-rosa');
      final ajena = Llavero.llaveDe('otra-clave', huella)!;
      expect(Llavero.descifrar(ajena, guardada), isNull);

      final bytes = base64.decode(guardada.substring(3));
      for (final i in [0, 16, bytes.length - 1]) {
        final tocada = [...bytes];
        tocada[i] ^= 1;
        expect(
          Llavero.descifrar(llave, 'v1\$${base64.encode(tocada)}'),
          isNull,
          reason: 'byte $i',
        );
      }
      for (final rota in ['', 'v1\$', 'v1\$no-es-base64', 'v2\$AAAA']) {
        expect(Llavero.descifrar(llave, rota), isNull, reason: rota);
      }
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
        creadoPor: 'usuario',
        claveGuardada: 'v1\$AAAA',
        guardadaPor: 'u0',
      );
      final leida = Usuario.desdeMapa(rosa.aMapa());
      expect(leida.aMapa(), rosa.aMapa());
      expect(leida.claveGuardada, 'v1\$AAAA');
      expect(leida.guardadaPor, 'u0');
      // Una base de la v13 todavía tiene `cambiar_clave`: no molesta.
      expect(
        Usuario.desdeMapa({...rosa.aMapa(), 'cambiar_clave': 1}).aMapa(),
        rosa.aMapa(),
      );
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
        LlaveAdministrador? llave,
      }) => repo.crearUsuario(
        nombre: '  Rosa Quispe ',
        usuario: ' Rosa ',
        clave: 'clave-rosa',
        rol: rol,
        ventana: ventana,
        creadoPor: 'usuario',
        llave: llave,
      );

      /// La llave de la cuenta de fábrica, que entra con usuario123.
      Future<LlaveAdministrador> llaveDeFabrica() async {
        final fabrica = (await repo.leerUsuarios()).single;
        return (
          id: fabrica.id,
          llave: Llavero.llaveDe('usuario123', fabrica.clave)!,
        );
      }

      test('el logo del negocio se guarda y se lee igual', () async {
        final logo = Uint8List.fromList([137, 80, 78, 71, 1, 2, 3, 250]);
        final negocio = await repo.leerNegocio();
        expect(negocio.logo, isNull);
        await repo.guardarNegocio(
          negocio.copiarCon(razonSocial: 'LIBERTAD SA', logo: logo),
        );
        final leido = await repo.leerNegocio();
        expect(leido.razonSocial, 'LIBERTAD SA');
        expect(leido.logo, logo);

        // Cambiar otro dato no lo borra; «Quitar» sí.
        await repo.guardarNegocio(leido.copiarCon(direccion: 'Jr. Lima 123'));
        expect((await repo.leerNegocio()).logo, logo);
        await repo.guardarNegocio(leido.copiarCon(quitarLogo: true));
        expect((await repo.leerNegocio()).logo, isNull);
      });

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

      test('crea un usuario con su huella; la contraseña que le pusieron es '
          'la suya', () async {
        final rosa = await crearRosa(ventana: VentanaCajero.semana);
        expect(rosa.usuario, 'rosa');
        expect(rosa.nombre, 'Rosa Quispe');
        expect(rosa.rol, Rol.cajero);
        expect(rosa.ventana, VentanaCajero.semana);
        expect(rosa.activo, isTrue);
        expect(rosa.creadoPor, 'usuario');
        expect(rosa.clave, isNot(contains('clave-rosa')));
        // Sin la llave de un administrador no queda copia para verla.
        expect(rosa.claveGuardada, isNull);
        expect(rosa.guardadaPor, isNull);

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
      });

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

      test('la contraseña la pone el administrador y guarda una copia con su '
          'llave', () async {
        final llave = await llaveDeFabrica();
        final rosa = await crearRosa(llave: llave);
        expect(rosa.guardadaPor, Usuario.idDeFabrica);
        expect(rosa.claveGuardada, isNot(contains('clave-rosa')));
        expect(
          Llavero.descifrar(llave.llave, rosa.claveGuardada!),
          'clave-rosa',
        );
        // Se guarda y se lee igual.
        final leida = (await repo.leerUsuarios()).last;
        expect(leida.claveGuardada, rosa.claveGuardada);
        expect(leida.guardadaPor, Usuario.idDeFabrica);

        // La olvidó: le pone otra, y desde ya entra con esa.
        var r = await repo.restablecerClave(rosa.id, 'rosa-2027', llave: llave);
        expect(await repo.verificarUsuario('rosa', 'clave-rosa'), isNull);
        expect(await repo.verificarUsuario('rosa', 'rosa-2027'), isNotNull);
        expect(Llavero.descifrar(llave.llave, r.claveGuardada!), 'rosa-2027');

        // Sin llave no queda copia: la de antes ya no sirve.
        r = await repo.restablecerClave(rosa.id, 'rosa-2028');
        expect(r.claveGuardada, isNull);
        expect(r.guardadaPor, isNull);
        expect((await repo.leerUsuarios()).last.claveGuardada, isNull);
        expect(await repo.verificarUsuario('rosa', 'rosa-2028'), isNotNull);

        await expectLater(
          repo.restablecerClave(rosa.id, '12345'),
          falla('al menos 6'),
        );
        await expectLater(
          repo.restablecerClave('no-existe', 'clave-nueva'),
          falla('Ese usuario no existe'),
        );
      });
    });
  }

  test('una base v12 abre en la última con la cuenta de fábrica', () async {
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
      expect(fabrica.claveGuardada, isNull);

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

  test('una base v13 abre en v14 con el logo y la copia de las '
      'contraseñas, sin perder a nadie', () async {
    final dir = await Directory.systemTemp.createTemp('mi_caja_v14_');
    final ruta = '${dir.path}/prueba.db';
    Database? db;
    Future<List<Object?>> columnas(Database db, String tabla) async => [
      for (final f in await db.rawQuery('PRAGMA table_info($tabla)')) f['name'],
    ];
    // Como estaban en la v13.
    const usuariosV13 =
        '''
      CREATE TABLE ${Esquema.tablaUsuarios} (
        id            TEXT    PRIMARY KEY,
        usuario       TEXT    NOT NULL UNIQUE,
        nombre        TEXT    NOT NULL,
        rol           TEXT    NOT NULL,
        clave         TEXT    NOT NULL,
        ventana       TEXT    NOT NULL DEFAULT 'hoy',
        activo        INTEGER NOT NULL DEFAULT 1,
        cambiar_clave INTEGER NOT NULL DEFAULT 0,
        creado_en     INTEGER NOT NULL,
        creado_por    TEXT
      )
    ''';
    final negocioV13 = Esquema.crearNegocio.replaceFirst(
      RegExp(r',\s*logo\s+BLOB'),
      '',
    );
    Map<String, Object?> filaV13(Usuario u, {bool cambiar = false}) =>
        {...u.aMapa(), 'cambiar_clave': cambiar ? 1 : 0}
          ..removeWhere((k, _) => k == 'clave_guardada' || k == 'guardada_por');
    final rosa = Usuario(
      id: 'u-rosa',
      usuario: 'rosa',
      nombre: 'Rosa Quispe',
      rol: Rol.cajero,
      clave: Clave.huella('clave-rosa'),
      creadoEn: DateTime(2026, 12, 2),
      creadoPor: 'usuario',
    );
    try {
      db = await databaseFactoryFfi.openDatabase(
        ruta,
        options: OpenDatabaseOptions(
          version: 13,
          onCreate: (db, _) async {
            for (final sql in [
              Esquema.crearMercaderias,
              Esquema.crearMovimientos,
              negocioV13,
              Esquema.crearCategorias,
              Esquema.crearJornadas,
              Esquema.crearFondo,
              Esquema.crearKardex,
              Esquema.crearCierres,
              Esquema.crearBoletasDia,
              usuariosV13,
            ]) {
              await db.execute(sql);
            }
          },
        ),
      );
      expect(await columnas(db, Esquema.tablaNegocio), isNot(contains('logo')));
      await db.insert(Esquema.tablaNegocio, {
        'id': 1,
        'razon_social': 'LIBERTAD SA',
      });
      await db.insert(
        Esquema.tablaUsuarios,
        filaV13(Usuario.deFabrica(DateTime(2026, 12))),
      );
      // Rosa todavía no había elegido la suya: ahora se queda con esa.
      await db.insert(Esquema.tablaUsuarios, filaV13(rosa, cambiar: true));
      await db.close();

      db = await databaseFactoryFfi.openDatabase(
        ruta,
        options: BaseDatos.opciones,
      );
      expect(await db.getVersion(), Esquema.version);
      expect(
        await columnas(db, Esquema.tablaUsuarios),
        containsAll(['clave_guardada', 'guardada_por']),
      );
      expect(await columnas(db, Esquema.tablaNegocio), contains('logo'));

      final repo = RepositorioMovimientos(
        dao: MovimientoDao(database: db),
        negocioDao: NegocioDao(database: db),
        categoriaDao: CategoriaDao(database: db),
        jornadaDao: JornadaDao(database: db),
        fondoDao: FondoDao(database: db),
      );
      final todos = await repo.leerUsuarios();
      expect(todos.map((u) => u.usuario), ['usuario', 'rosa']);
      // Las de antes no tienen copia: se ven cuando les pongan otra.
      expect(todos.map((u) => u.claveGuardada), everyElement(isNull));
      expect(await repo.verificarUsuario('rosa', 'clave-rosa'), isNotNull);

      // Y se le puede poner otra, con su copia, en la tabla vieja.
      final fabrica = todos.first;
      final llave = (
        id: fabrica.id,
        llave: Llavero.llaveDe('usuario123', fabrica.clave)!,
      );
      final nueva = await repo.restablecerClave(
        rosa.id,
        'rosa-2027',
        llave: llave,
      );
      expect(
        Llavero.descifrar(
          llave.llave,
          (await repo.leerUsuarios()).last.claveGuardada!,
        ),
        'rosa-2027',
      );
      expect(nueva.guardadaPor, fabrica.id);

      final negocio = await repo.leerNegocio();
      expect(negocio.razonSocial, 'LIBERTAD SA');
      expect(negocio.logo, isNull);
      final logo = Uint8List.fromList([137, 80, 78, 71, 9, 9]);
      await repo.guardarNegocio(negocio.copiarCon(logo: logo));
      expect((await repo.leerNegocio()).logo, logo);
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
          falla('Solo el administrador pone contraseñas'),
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

    test(
      'nadie cambia la suya: el administrador pone la de los demás',
      () async {
        await expectLater(
          estado.restablecerClave(admin.id, 'otra-clave-1'),
          falla('Tu contraseña no la cambias tú'),
        );
        final nueva = await estado.restablecerClave(rosa.id, 'rosa-2027');
        expect(Clave.coincide('rosa-2027', nueva.clave), isTrue);
        expect(await estado.verificarUsuario('rosa', 'clave-rosa'), isNull);
        expect(await estado.verificarUsuario('rosa', 'rosa-2027'), isNotNull);

        // Rosa tampoco: ni la suya ni la de otro.
        estado.iniciarSesion(nueva, clave: 'rosa-2027');
        await expectLater(
          estado.restablecerClave(rosa.id, 'rosa-propia'),
          falla('Solo el administrador pone contraseñas'),
        );
        expect(estado.confirmarIdentidad('rosa-2027'), isFalse);
        expect(
          estado.porQueNoSeVe(admin),
          'Sólo el administrador ve las contraseñas.',
        );
      },
    );

    test(
      'el administrador ve las que puso, si antes confirma la suya',
      () async {
        estado.iniciarSesion(admin, clave: 'usuario123');
        final lucia = await estado.crearUsuario(
          nombre: 'Lucía Ramos',
          usuario: 'lucia',
          clave: 'lucia-2026',
          rol: Rol.cajero,
        );
        expect(lucia.guardadaPor, admin.id);
        expect(estado.porQueNoSeVe(lucia), isNull);

        // Sin confirmar, no.
        expect(estado.identidadConfirmada, isFalse);
        expect(estado.claveDe(lucia), isNull);
        expect(estado.confirmarIdentidad('no-es-la-mia'), isFalse);
        expect(estado.identidadConfirmada, isFalse);
        expect(estado.confirmarIdentidad('usuario123'), isTrue);
        expect(estado.identidadConfirmada, isTrue);
        expect(EstadoCaja.vigenciaConfirmacion, const Duration(minutes: 5));
        expect(estado.claveDe(lucia), 'lucia-2026');

        // La de Rosa se puso antes de que hubiera llave: no se guardó.
        expect(estado.porQueNoSeVe(rosa), contains('No se guardó para verla'));
        expect(estado.claveDe(rosa), isNull);
        // Le pone otra, y esa sí se ve.
        final rosaNueva = await estado.restablecerClave(rosa.id, 'rosa-2027');
        expect(estado.claveDe(rosaNueva), 'rosa-2027');

        // Al salir se olvida la llave y la confirmación.
        estado.cerrarSesion();
        expect(estado.identidadConfirmada, isFalse);
        expect(estado.claveDe(lucia), isNull);
        estado.iniciarSesion(admin);
        expect(estado.identidadConfirmada, isFalse);
        expect(estado.claveDe(lucia), isNull);
      },
    );

    test('la llave sigue cuando «Inicio» vuelve a abrir la misma sesión '
        'sin la clave', () async {
      // Así entra en la app: la puerta con la clave, «Inicio» sin ella.
      estado.iniciarSesion(admin, clave: 'usuario123');
      estado.iniciarSesion(admin);
      final lucia = await estado.crearUsuario(
        nombre: 'Lucía Ramos',
        usuario: 'lucia',
        clave: 'lucia-2026',
        rol: Rol.cajero,
      );
      expect(lucia.claveGuardada, isNotNull);

      // Otra cuenta sí la borra: al volver sin clave, ya no hay llave.
      estado.iniciarSesion(rosa);
      estado.iniciarSesion(admin);
      final pedro = await estado.crearUsuario(
        nombre: 'Pedro Huamán',
        usuario: 'pedro',
        clave: 'clave-pedro',
        rol: Rol.almacenero,
      );
      expect(pedro.claveGuardada, isNull);
      // Confirmar su contraseña la vuelve a armar.
      expect(estado.confirmarIdentidad('usuario123'), isTrue);
      expect(estado.claveDe(lucia), 'lucia-2026');
    });

    test(
      'sólo quien la puso la ve; si a él le ponen otra, ya no se lee',
      () async {
        estado.iniciarSesion(admin, clave: 'usuario123');
        final jefa = await estado.crearUsuario(
          nombre: 'Carmen Díaz',
          usuario: 'carmen',
          clave: 'clave-carmen',
          rol: Rol.administrador,
        );
        final lucia = await estado.crearUsuario(
          nombre: 'Lucía Ramos',
          usuario: 'lucia',
          clave: 'lucia-2026',
          rol: Rol.cajero,
        );

        // Carmen no ve la que puso el de fábrica.
        estado.iniciarSesion(jefa, clave: 'clave-carmen');
        expect(estado.confirmarIdentidad('clave-carmen'), isTrue);
        expect(
          estado.porQueNoSeVe(lucia),
          contains('sólo quien la puso puede verla'),
        );
        expect(estado.claveDe(lucia), isNull);
        // Le pone otra: ahora la ve ella y ya no el de fábrica.
        final deCarmen = await estado.restablecerClave(lucia.id, 'lucia-2027');
        expect(deCarmen.guardadaPor, jefa.id);
        expect(estado.claveDe(deCarmen), 'lucia-2027');

        // El de fábrica le pone otra contraseña a Carmen: su llave cambia, y
        // lo que guardó con la anterior ya no se lee.
        estado.iniciarSesion(admin, clave: 'usuario123');
        expect(estado.porQueNoSeVe(deCarmen), contains('Carmen Díaz'));
        final carmenNueva = await estado.restablecerClave(
          jefa.id,
          'carmen-2027',
        );
        estado.iniciarSesion(carmenNueva, clave: 'carmen-2027');
        expect(estado.confirmarIdentidad('carmen-2027'), isTrue);
        expect(estado.porQueNoSeVe(deCarmen), isNull);
        expect(estado.claveDe(deCarmen), isNull);
      },
    );
  });

  group('pantallas por rol', () {
    /// La app de la demo con el administrador adentro, que entró con su
    /// contraseña como en la app; con caja abierta si se pide, para
    /// registrar en efectivo.
    Future<EstadoCaja> preparar({bool conCaja = false}) async {
      final estado = EstadoCaja(RepositorioDemo());
      await estado.cargar();
      final admin = estado.usuarios.single;
      estado.iniciarSesion(admin, clave: 'usuario123');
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
      // La de fábrica no se cambia sola: se crea al administrador del
      // negocio, que la desactiva.
      expect(
        find.textContaining('Entras con la cuenta de fábrica'),
        findsOneWidget,
      );
      expect(find.text('Abrir la cuenta'), findsNothing);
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
      expect(
        find.text(
          'La pones tú y se la das. Nadie cambia la suya: si la '
          'olvida, le pones otra.',
        ),
        findsOneWidget,
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Contraseña'),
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
        find.text(
          'Listo: Rosa Quispe entra con «rosa» y la contraseña que le '
          'pusiste.',
        ),
        findsOneWidget,
      );
      expect(find.text('Falta que elija su contraseña'), findsNothing);
      final rosa = estado.usuarios.last;
      expect(rosa.usuario, 'rosa');
      expect(rosa.rol, Rol.cajero);
      expect(rosa.ventana, VentanaCajero.semana);
      expect(rosa.creadoPor, 'usuario');
      expect(rosa.guardadaPor, Usuario.idDeFabrica);
      await desmontar(tester, estado);
    });

    testWidgets('ve la contraseña que puso, confirmando antes la suya', (
      tester,
    ) async {
      final estado = await preparar();
      await crear(estado, 'rosa', 'Rosa Quispe', Rol.cajero);
      await montar(
        tester,
        estado,
        boton('Abrir usuarios', UsuariosVentana.abrir),
      );
      await tester.tap(find.text('Abrir usuarios'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rosa Quispe'));
      await tester.pumpAndSettle();
      expect(find.text('clave-rosa'), findsNothing);

      await tester.ensureVisible(find.text('Ver contraseña'));
      await tester.tap(find.text('Ver contraseña'));
      await tester.pumpAndSettle();
      expect(find.text('Confirma que eres tú'), findsOneWidget);

      final campo = find.widgetWithText(TextField, 'Tu contraseña');
      await tester.tap(find.text('Confirmar'));
      await tester.pumpAndSettle();
      expect(find.text('Escribe tu contraseña.'), findsOneWidget);
      await tester.enterText(campo, 'no-es-la-mia');
      await tester.tap(find.text('Confirmar'));
      await tester.pumpAndSettle();
      expect(find.text('Esa no es tu contraseña.'), findsOneWidget);
      expect(find.text('clave-rosa'), findsNothing);

      await tester.enterText(campo, 'usuario123');
      await tester.tap(find.text('Confirmar'));
      await tester.pumpAndSettle();
      expect(find.text('Confirma que eres tú'), findsNothing);
      expect(find.text('clave-rosa'), findsOneWidget);
      expect(find.text('Sólo tú la ves; se oculta al cerrar.'), findsOneWidget);

      await tester.tap(find.text('Ocultar contraseña'));
      await tester.pumpAndSettle();
      expect(find.text('clave-rosa'), findsNothing);

      // Le pone otra: la ve sin volver a confirmar, dentro de los 5 minutos.
      await tester.tap(find.text('Ponerle una contraseña nueva'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Contraseña nueva'),
        'rosa-2027',
      );
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Listo: Rosa Quispe entra desde ahora con la contraseña nueva.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Ver contraseña'));
      await tester.pumpAndSettle();
      expect(find.text('Confirma que eres tú'), findsNothing);
      expect(find.text('rosa-2027'), findsOneWidget);
      expect(await estado.verificarUsuario('rosa', 'rosa-2027'), isNotNull);

      // En su propia cuenta no hay nada que ver ni que cambiar.
      await tester.tap(find.byTooltip('Volver'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tú'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Tu contraseña no la cambias tú'),
        findsOneWidget,
      );
      expect(find.text('Ver contraseña'), findsNothing);
      expect(find.text('Ponerle una contraseña nueva'), findsNothing);
      await desmontar(tester, estado);
    });

    testWidgets('una contraseña puesta antes no se puede ver: dice por qué', (
      tester,
    ) async {
      final estado = await preparar();
      // Sin llave, como las que se pusieron antes de la v14.
      final admin = estado.sesion!;
      estado.iniciarSesion(await crear(estado, 'otra', 'Otra', Rol.cajero));
      estado.iniciarSesion(admin);
      await crear(estado, 'rosa', 'Rosa Quispe', Rol.cajero);
      await montar(
        tester,
        estado,
        boton('Abrir usuarios', UsuariosVentana.abrir),
      );
      await tester.tap(find.text('Abrir usuarios'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rosa Quispe'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Ver contraseña'));
      await tester.tap(find.text('Ver contraseña'));
      await tester.pumpAndSettle();
      // No pide confirmar: no hay nada que mostrar.
      expect(find.text('Confirma que eres tú'), findsNothing);
      expect(find.textContaining('No se guardó para verla'), findsOneWidget);
      await desmontar(tester, estado);
    });

    testWidgets('entra directo con la contraseña que le pusieron', (
      tester,
    ) async {
      final estado = await preparar();
      await crear(estado, 'rosa', 'Rosa Quispe', Rol.cajero);
      estado.cerrarSesion();
      await montar(tester, estado, const Puerta());
      await tester.pump();

      Future<void> entrar(String usuario, String clave) async {
        await tester.enterText(find.byType(TextField).first, usuario);
        await tester.enterText(find.byType(TextField).last, clave);
        await tester.tap(find.text('Entrar a mi caja'));
        await tester.pump();
        await tester.pump();
        await tester.pump(duracionFestejo + const Duration(milliseconds: 50));
        await avanzar(tester, 10);
      }

      await entrar('rosa', 'clave-rosa');
      // Nadie elige la suya al entrar: ya está adentro, como cajera.
      expect(find.text('Elige tu contraseña'), findsNothing);
      expect(estado.sesion?.usuario, 'rosa');
      expect(find.text('Historial'), findsWidgets);
      expect(find.text('Libro diario'), findsNothing);
      await desmontar(tester, estado);
    });

    testWidgets('el administrador que entra por la puerta guarda la copia '
        'de las que pone', (tester) async {
      final estado = await preparar();
      estado.cerrarSesion();
      await montar(tester, estado, const Puerta());
      await tester.pump();
      await tester.enterText(find.byType(TextField).first, 'usuario');
      await tester.enterText(find.byType(TextField).last, 'usuario123');
      await tester.tap(find.text('Entrar a mi caja'));
      await tester.pump();
      await tester.pump();
      await tester.pump(duracionFestejo + const Duration(milliseconds: 50));
      await avanzar(tester);
      expect(estado.sesion?.usuario, 'usuario');

      // Su menú ya no ofrece cambiar la suya.
      await tester.tap(find.byType(MenuUsuario));
      await avanzar(tester, 10);
      expect(find.text('Usuarios'), findsOneWidget);
      expect(find.text('Cambiar mi contraseña'), findsNothing);

      final lucia = await estado.crearUsuario(
        nombre: 'Lucía Ramos',
        usuario: 'lucia',
        clave: 'lucia-2026',
        rol: Rol.cajero,
      );
      expect(lucia.claveGuardada, isNotNull);
      expect(estado.confirmarIdentidad('usuario123'), isTrue);
      expect(estado.claveDe(lucia), 'lucia-2026');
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
        expect(find.text('Cambiar mi contraseña'), findsNothing);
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
      expect(find.text('Cambiar mi contraseña'), findsNothing);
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
