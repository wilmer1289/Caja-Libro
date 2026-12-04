import '../core/formato.dart';
import 'almacen.dart';
import 'categoria.dart';
import 'movimiento.dart';
import 'reglas_mercaderia.dart';
import 'tablas_sunat.dart';

/// La boleta que se emite al final del día por las ventas de hasta S/ 5 que
/// se hicieron sin comprobante.
///
/// Hasta ese monto, si el cliente no la pide, no hace falta darle boleta;
/// pero al cerrar el día se emite una sola por el total de esas ventas
/// (Reglamento de Comprobantes de Pago, artículo 4). Lleva el número que le
/// toca en la serie B001, como cualquier boleta, y no cambia los libros: las
/// ventas ya están anotadas una por una.
class BoletaDia {
  const BoletaDia({
    required this.id,
    required this.fecha,
    required this.numero,
    required this.centavos,
    required this.igvCentavos,
    required this.movimientos,
    required this.emitidaEn,
    this.serie = ReglasMercaderia.serieBoleta,
    this.emitidaPor,
  });

  final String id;

  /// El día de las ventas, a las 00:00. Es la fecha de la boleta.
  final DateTime fecha;
  final String serie;
  final int numero;

  /// El total de las ventas, con IGV.
  final int centavos;

  /// La suma del IGV de cada venta.
  final int igvCentavos;

  /// Los ids de las ventas que resume.
  final List<String> movimientos;

  final DateTime emitidaEn;
  final String? emitidaPor;

  int get baseCentavos => centavos - igvCentavos;
  int get operaciones => movimientos.length;

  /// "B001-00000123".
  String get numeroTexto => '$serie-${numero.toString().padLeft(8, '0')}';

  Comprobante get comprobante =>
      Comprobante(tipo: TablasSunat.boleta, serie: serie, numero: '$numero');

  bool cubre(String movimientoId) => movimientos.contains(movimientoId);

  /// La única línea de la boleta.
  String get descripcion =>
      'Ventas de hasta S/ 5.00 sin comprobante del ${Formato.fecha(fecha)} '
      '(${operaciones == 1 ? '1 operación' : '$operaciones operaciones'})';

  Map<String, Object?> aMapa() => {
    'id': id,
    'fecha': fecha.millisecondsSinceEpoch,
    'serie': serie,
    'numero': numero,
    'centavos': centavos,
    'igv_centavos': igvCentavos,
    'movimientos': movimientos.join(','),
    'emitida_en': emitidaEn.millisecondsSinceEpoch,
    'emitida_por': emitidaPor,
  };

  factory BoletaDia.desdeMapa(Map<String, Object?> m) {
    DateTime fecha(Object? v) => DateTime.fromMillisecondsSinceEpoch(v! as int);
    final ids = (m['movimientos'] as String? ?? '').trim();
    return BoletaDia(
      id: m['id']! as String,
      fecha: fecha(m['fecha']),
      serie: m['serie']! as String,
      numero: m['numero']! as int,
      centavos: m['centavos']! as int,
      igvCentavos: (m['igv_centavos'] as int?) ?? 0,
      movimientos: ids.isEmpty ? const [] : List.unmodifiable(ids.split(',')),
      emitidaEn: fecha(m['emitida_en']),
      emitidaPor: m['emitida_por'] as String?,
    );
  }
}

/// Las ventas sin comprobante de un día que todavía no van en ninguna
/// boleta del día.
class DiaSinBoleta {
  const DiaSinBoleta({required this.fecha, required this.ventas});

  /// El día, a las 00:00.
  final DateTime fecha;

  /// De la primera a la última.
  final List<Movimiento> ventas;

  int get centavos => ventas.fold(0, (suma, m) => suma + m.centavos);
  int get igvCentavos => ventas.fold(0, (suma, m) => suma + m.igvCentavos);
  int get cantidad => ventas.length;
}

/// Qué ventas sin comprobante faltan resumir y en qué boleta va cada una.
class BoletasDelDia {
  BoletasDelDia._();

  static DateTime diaDe(DateTime fecha) =>
      DateTime(fecha.year, fecha.month, fecha.day);

  /// Una venta de hasta S/ 5 que se hizo sin comprobante y cuenta.
  static bool vaEnBoletaDelDia(Movimiento m) =>
      m.sinComprobante &&
      !m.eliminado &&
      !m.anulado &&
      m.categoriaId == Categoria.ventas.id;

  /// Los días con ventas sin comprobante que ninguna boleta cubre todavía,
  /// del más viejo al más nuevo.
  static List<DiaSinBoleta> pendientes(
    Iterable<Movimiento> movimientos,
    Iterable<BoletaDia> boletas,
  ) {
    final cubiertas = {for (final b in boletas) ...b.movimientos};
    final porDia = <DateTime, List<Movimiento>>{};
    for (final m in movimientos) {
      if (!vaEnBoletaDelDia(m) || cubiertas.contains(m.id)) continue;
      porDia.putIfAbsent(diaDe(m.fecha), () => []).add(m);
    }
    final dias = porDia.keys.toList()..sort();
    return [
      for (final dia in dias)
        DiaSinBoleta(
          fecha: dia,
          ventas: List.unmodifiable(
            porDia[dia]!..sort((a, b) {
              final numero = a.numero.compareTo(b.numero);
              return numero != 0 ? numero : a.creadoEn.compareTo(b.creadoEn);
            }),
          ),
        ),
    ];
  }

  /// La boleta del día en que va una venta, si ya se emitió.
  static BoletaDia? de(String movimientoId, Iterable<BoletaDia> boletas) {
    for (final b in boletas) {
      if (b.cubre(movimientoId)) return b;
    }
    return null;
  }
}
