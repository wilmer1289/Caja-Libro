import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../dominio/igv.dart';
import '../../dominio/importe.dart';
import '../../dominio/usuario.dart';
import 'esquema.dart';

/// Abre la base local. Android trae SQLite de fábrica; Windows necesita que
/// se inicialice el motor FFI antes del primer `openDatabase`, así que el
/// arranque se resuelve aquí y el resto de la app no se entera de la diferencia.
class BaseDatos {
  BaseDatos._();
  static final BaseDatos instancia = BaseDatos._();

  Database? _db;
  Future<Database>? _abriendo;

  Future<Database> abrir() {
    final abierta = _db;
    if (abierta != null) return Future.value(abierta);
    return _abriendo ??= _abrir().whenComplete(() => _abriendo = null);
  }

  Future<Database> _abrir() async {
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }

    final carpeta = await getApplicationDocumentsDirectory();
    final ruta = p.join(carpeta.path, 'mi_caja.db');

    return _db = await databaseFactory.openDatabase(ruta, options: opciones);
  }

  /// Cómo se crea y cómo se migra la base. Está aparte para que las pruebas
  /// abran una base de versión vieja con exactamente esta migración, y no
  /// con una copia que se podría desincronizar.
  static final opciones = OpenDatabaseOptions(
    version: Esquema.version,
    onCreate: (db, _) async {
      await db.execute(Esquema.crearMercaderias);
      await db.execute(Esquema.crearMovimientos);
      await db.execute(Esquema.crearNegocio);
      await db.execute(Esquema.crearCategorias);
      await db.execute(Esquema.crearJornadas);
      await db.execute(Esquema.crearFondo);
      await db.execute(Esquema.crearKardex);
      await db.execute(Esquema.crearCierres);
      await db.execute(Esquema.crearBoletasDia);
      await _crearUsuarios(db);
      for (final indice in [...Esquema.indices, ...Esquema.indicesV9]) {
        await db.execute(indice);
      }
    },
    onUpgrade: (db, desde, hasta) async {
      // Migrar y no recrear: el usuario ya tiene movimientos anotados y
      // borrar la base para "empezar limpio" sería perderle la plata.
      if (desde < 2) {
        for (final paso in Esquema.migracionV2) {
          await db.execute(paso);
        }
      }
      // v3 sólo agrega una tabla: lo que ya estaba no se toca.
      if (desde < 3) await db.execute(Esquema.crearCategorias);
      if (desde < 4) {
        for (final paso in Esquema.migracionV4) {
          await db.execute(paso);
        }
      }
      if (desde < 5) {
        for (final paso in Esquema.migracionV5) {
          await db.execute(paso);
        }
      }
      // v6 sólo agrega una tabla. Quien ya tenía cajas cuenta el efectivo
      // del negocio la próxima vez que abra una.
      if (desde < 6) await db.execute(Esquema.crearFondo);
      if (desde < 7) {
        for (final paso in Esquema.migracionV7) {
          await db.execute(paso);
        }
      }
      if (desde < 8) {
        for (final paso in Esquema.migracionV8) {
          await db.execute(paso);
        }
      }
      if (desde < 9) {
        for (final (tabla, columna, definicion) in Esquema.columnasV9) {
          await _agregarSiFalta(db, tabla, columna, definicion);
        }
        for (final paso in Esquema.migracionV9) {
          await db.execute(paso);
        }
      }
      if (desde < 10) {
        for (final (tabla, columna, definicion) in Esquema.columnasV10) {
          await _agregarSiFalta(db, tabla, columna, definicion);
        }
      }
      if (desde < 11) {
        for (final (tabla, columna, definicion) in Esquema.columnasV11) {
          await _agregarSiFalta(db, tabla, columna, definicion);
        }
        await _migrarV11(db);
      }
      // v12 agrega dos columnas y una tabla: lo registrado no cambia.
      if (desde < 12) {
        for (final (tabla, columna, definicion) in Esquema.columnasV12) {
          await _agregarSiFalta(db, tabla, columna, definicion);
        }
        await db.execute(Esquema.crearBoletasDia);
      }
      // v13 agrega los usuarios. Quien ya usaba la app sigue entrando con
      // la cuenta de siempre, que pasa a ser el administrador.
      if (desde < 13) await _crearUsuarios(db);
      // v14 sólo agrega columnas: el logo y la copia de las contraseñas.
      if (desde < 14) {
        for (final (tabla, columna, definicion) in Esquema.columnasV14) {
          await _agregarSiFalta(db, tabla, columna, definicion);
        }
      }
    },
  );

  /// La tabla de usuarios con la cuenta de fábrica adentro.
  static Future<void> _crearUsuarios(Database db) async {
    await db.execute(Esquema.crearUsuarios);
    await db.insert(
      Esquema.tablaUsuarios,
      Usuario.deFabrica(DateTime.now()).aMapa(),
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  /// El precio guardado era sin IGV y desde la v11 es el que paga el
  /// cliente: se le suma el IGV con la misma regla de la app, para que en el
  /// mostrador siga cobrándose lo mismo. Quien ya registró una exportación
  /// sigue viendo esa opción al cobrar.
  static Future<void> _migrarV11(Database db) async {
    final conPrecio = await db.query(
      Esquema.tablaMercaderias,
      columns: ['id', 'precio_sugerido'],
      where: 'precio_sugerido IS NOT NULL',
    );
    for (final fila in conPrecio) {
      final sinIgv = fila['precio_sugerido']! as int;
      final conIgv = Igv.agregar(sinIgv);
      await db.update(
        Esquema.tablaMercaderias,
        {
          'precio_sugerido': conIgv > Importe.maximoCentavos
              ? Importe.maximoCentavos
              : conIgv,
        },
        where: 'id = ?',
        whereArgs: [fila['id']],
      );
    }
    final exportaciones = await db.rawQuery(
      'SELECT 1 FROM ${Esquema.tablaMovimientos} WHERE exportacion = 1 LIMIT 1',
    );
    if (exportaciones.isNotEmpty) {
      await db.update(Esquema.tablaNegocio, {'vende_exterior': 1});
    }
  }

  static Future<void> _agregarSiFalta(
    Database db,
    String tabla,
    String columna,
    String definicion,
  ) async {
    final columnas = await db.rawQuery('PRAGMA table_info($tabla)');
    if (columnas.any((c) => c['name'] == columna)) return;
    await db.execute('ALTER TABLE $tabla ADD COLUMN $columna $definicion');
  }

  Future<void> cerrar() async {
    await _db?.close();
    _db = null;
  }
}
