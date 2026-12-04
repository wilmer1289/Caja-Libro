import 'package:sqflite/sqflite.dart';

import '../../dominio/usuario.dart';
import '../db/base_datos.dart';
import '../db/esquema.dart';

/// Acceso crudo a los usuarios.
class UsuarioDao {
  /// Sin base, usa la de la app. Las pruebas le pasan una en memoria.
  UsuarioDao({this.database});
  final Database? database;
  Future<Database> get _db async =>
      database ?? await BaseDatos.instancia.abrir();

  /// Todos, también los desactivados, en el orden en que se crearon.
  Future<List<Usuario>> listar() async {
    final db = await _db;
    final filas = await db.query(Esquema.tablaUsuarios, orderBy: 'creado_en');
    return filas.map(Usuario.desdeMapa).toList();
  }

  /// El índice único de `usuario` es la última barrera: dos usuarios con el
  /// mismo nombre de entrada no llegan a guardarse.
  Future<void> insertar(Usuario usuario) async {
    final db = await _db;
    await db.insert(
      Esquema.tablaUsuarios,
      usuario.aMapa(),
      conflictAlgorithm: ConflictAlgorithm.abort,
    );
  }

  Future<void> actualizar(Usuario usuario) async {
    final db = await _db;
    await db.update(
      Esquema.tablaUsuarios,
      usuario.aMapa(),
      where: 'id = ?',
      whereArgs: [usuario.id],
    );
  }
}
