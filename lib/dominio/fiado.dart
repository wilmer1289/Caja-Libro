import '../core/busqueda.dart';
import 'categoria.dart';
import 'movimiento.dart';

/// Lo que un cliente se llevó fiado, lo que ya pagó y lo que todavía debe.
///
/// No se guarda aparte: se arma de las ventas fiadas y de los cobros de
/// fiado que llevan su nombre. Así un pago anulado o una venta corregida se
/// reflejan solos, sin una cuenta que se pueda descuadrar.
class CuentaFiado {
  const CuentaFiado({
    required this.clave,
    required this.nombre,
    required this.ventas,
    required this.pagos,
    this.documento,
  });

  /// El nombre sin mayúsculas, tildes ni espacios de más: «Rosa  Quíspe» y
  /// «rosa quispe» son la misma cuenta.
  final String clave;

  /// Como se escribió en su última venta fiada.
  final String nombre;

  /// Su DNI o RUC, si se anotó en alguna venta.
  final String? documento;

  /// Las ventas fiadas, de la más vieja a la más nueva.
  final List<Movimiento> ventas;

  /// Lo que fue pagando, de lo más viejo a lo más nuevo.
  final List<Movimiento> pagos;

  int get fiado => ventas.fold(0, (suma, m) => suma + m.centavos);
  int get pagado => pagos.fold(0, (suma, m) => suma + m.centavos);

  /// Lo que falta pagar. Nunca menos de cero.
  int get debe {
    final resto = fiado - pagado;
    return resto < 0 ? 0 : resto;
  }

  bool get alDia => debe == 0;

  /// La venta más vieja que todavía no se termina de pagar: los pagos van
  /// cubriendo lo más antiguo primero. Null si está al día.
  DateTime? get desde {
    var pagadoAun = pagado;
    for (final venta in ventas) {
      if (pagadoAun >= venta.centavos) {
        pagadoAun -= venta.centavos;
        continue;
      }
      return venta.fecha;
    }
    return null;
  }

  /// Lo último que pasó en la cuenta: una venta o un pago.
  DateTime get ultimo {
    var ultimo = ventas.isEmpty ? pagos.first.fecha : ventas.last.fecha;
    for (final m in [...ventas, ...pagos]) {
      if (m.fecha.isAfter(ultimo)) ultimo = m.fecha;
    }
    return ultimo;
  }

  /// La clave con que se agrupa un nombre.
  static String claveDe(String nombre) => paraBuscar(nombre);
}

/// Las cuentas de fiado del negocio.
class CuentasFiado {
  CuentasFiado._();

  /// Una venta fiada que cuenta en la cuenta de su cliente.
  static bool esVentaFiada(Movimiento m) =>
      m.esFiado &&
      m.categoriaId == Categoria.ventas.id &&
      (m.clienteFiado ?? '').trim().isNotEmpty;

  /// Un pago a cuenta de un fiado registrado en la app.
  static bool esPagoDeFiado(Movimiento m) =>
      m.categoriaId == Categoria.cobrosFiado.id &&
      (m.clienteFiado ?? '').trim().isNotEmpty;

  /// Arma las cuentas de los movimientos que cuentan (sin borrados ni
  /// anulados): primero los que deben, de la deuda más vieja a la más
  /// nueva; al final los que ya están al día.
  static List<CuentaFiado> de(Iterable<Movimiento> movimientos) {
    final ventas = <String, List<Movimiento>>{};
    final pagos = <String, List<Movimiento>>{};
    for (final m in movimientos) {
      if (m.eliminado || m.anulado) continue;
      if (esVentaFiada(m)) {
        ventas
            .putIfAbsent(CuentaFiado.claveDe(m.clienteFiado!), () => [])
            .add(m);
      } else if (esPagoDeFiado(m)) {
        pagos
            .putIfAbsent(CuentaFiado.claveDe(m.clienteFiado!), () => [])
            .add(m);
      }
    }

    final cuentas = <CuentaFiado>[];
    for (final clave in {...ventas.keys, ...pagos.keys}) {
      final suyas = (ventas[clave] ?? <Movimiento>[])..sort(_porFecha);
      final pagadas = (pagos[clave] ?? <Movimiento>[])..sort(_porFecha);
      // Un pago sin ninguna venta fiada es de una deuda de antes: no hay
      // cuenta que mostrar.
      if (suyas.isEmpty) continue;
      String? documento;
      for (final venta in suyas.reversed) {
        final doc = (venta.documentoContraparte ?? '').trim();
        if (doc.isNotEmpty) {
          documento = doc;
          break;
        }
      }
      cuentas.add(
        CuentaFiado(
          clave: clave,
          nombre: suyas.last.clienteFiado!.trim(),
          documento: documento,
          ventas: List.unmodifiable(suyas),
          pagos: List.unmodifiable(pagadas),
        ),
      );
    }

    cuentas.sort((a, b) {
      if (a.alDia != b.alDia) return a.alDia ? 1 : -1;
      if (!a.alDia) {
        final desde = a.desde!.compareTo(b.desde!);
        if (desde != 0) return desde;
      }
      return a.nombre.toLowerCase().compareTo(b.nombre.toLowerCase());
    });
    return cuentas;
  }

  /// La primera cuenta de `claves` en que lo pagado pasa de lo fiado, o null
  /// si en ninguna. Cuenta también los pagos a un nombre que no tiene nada
  /// fiado: ahí lo fiado es cero. Es la barrera para no cobrar de más ni
  /// dejar una venta fiada en menos de lo que ya se pagó.
  static ({String nombre, int fiado, int pagado})? excedida(
    Iterable<Movimiento> movimientos,
    Set<String> claves,
  ) {
    final fiado = <String, int>{};
    final pagado = <String, int>{};
    // El nombre es el de la última venta fiada, como en la cuenta; sin
    // ventas, el de un pago.
    final ultimaVenta = <String, Movimiento>{};
    final nombrePago = <String, String>{};
    for (final m in movimientos) {
      if (m.eliminado || m.anulado) continue;
      final venta = esVentaFiada(m);
      if (!venta && !esPagoDeFiado(m)) continue;
      final clave = CuentaFiado.claveDe(m.clienteFiado!);
      if (!claves.contains(clave)) continue;
      if (venta) {
        fiado[clave] = (fiado[clave] ?? 0) + m.centavos;
        final antes = ultimaVenta[clave];
        if (antes == null || _porFecha(m, antes) > 0) ultimaVenta[clave] = m;
      } else {
        pagado[clave] = (pagado[clave] ?? 0) + m.centavos;
        nombrePago.putIfAbsent(clave, () => m.clienteFiado!.trim());
      }
    }
    for (final MapEntry(key: clave, value: pagos) in pagado.entries) {
      final debia = fiado[clave] ?? 0;
      if (pagos > debia) {
        return (
          nombre:
              ultimaVenta[clave]?.clienteFiado!.trim() ?? nombrePago[clave]!,
          fiado: debia,
          pagado: pagos,
        );
      }
    }
    return null;
  }

  /// De lo más viejo a lo más nuevo; el mismo día, por número.
  static int _porFecha(Movimiento a, Movimiento b) {
    final fecha = a.fecha.compareTo(b.fecha);
    return fecha != 0 ? fecha : a.numero.compareTo(b.numero);
  }

  /// Lo que deben todos juntos.
  static int total(Iterable<CuentaFiado> cuentas) =>
      cuentas.fold(0, (suma, c) => suma + c.debe);

  /// La cuenta de un nombre, si tiene una.
  static CuentaFiado? buscar(Iterable<CuentaFiado> cuentas, String nombre) {
    final clave = CuentaFiado.claveDe(nombre);
    for (final c in cuentas) {
      if (c.clave == clave) return c;
    }
    return null;
  }
}
