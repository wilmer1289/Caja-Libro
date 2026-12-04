import 'package:sqflite/sqflite.dart';

import '../../dominio/boleta_dia.dart';
import '../../dominio/tablas_sunat.dart';
import '../db/base_datos.dart';
import '../db/esquema.dart';
import 'movimiento_dao.dart';

/// Acceso crudo a las boletas del día.
class BoletaDiaDao {
  /// Sin base, usa la de la app. Las pruebas le pasan una en memoria.
  BoletaDiaDao({this.database});
  final Database? database;
  Future<Database> get _db async =>
      database ?? await BaseDatos.instancia.abrir();

  Future<List<BoletaDia>> listar() async {
    final db = await _db;
    final filas = await db.query(
      Esquema.tablaBoletasDia,
      orderBy: 'fecha, numero',
    );
    return filas.map(BoletaDia.desdeMapa).toList();
  }

  /// Le da el número siguiente de su serie y la guarda, en una sola
  /// transacción: ni otra boleta del día ni la boleta de una venta se llevan
  /// el mismo número. `construir` recibe ese número y las boletas del día
  /// que ya hay, para no resumir dos veces la misma venta.
  Future<BoletaDia> insertarNumerada(
    String serie,
    BoletaDia Function(int numero, List<BoletaDia> existentes) construir,
  ) async {
    final db = await _db;
    return db.transaction((txn) async {
      final filas = await txn.query(Esquema.tablaBoletasDia);
      final existentes = filas.map(BoletaDia.desdeMapa).toList();
      final numero = await MovimientoDao.siguienteComprobante(
        txn,
        TablasSunat.boleta,
        serie,
      );
      final boleta = construir(numero, existentes);
      await txn.insert(
        Esquema.tablaBoletasDia,
        boleta.aMapa(),
        conflictAlgorithm: ConflictAlgorithm.abort,
      );
      return boleta;
    });
  }
}
