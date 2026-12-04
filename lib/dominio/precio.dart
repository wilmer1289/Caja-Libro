import 'almacen.dart';
import 'igv.dart';

/// Las cuentas del precio de venta.
///
/// El precio es el que paga el cliente, con IGV. El costo es el del kardex,
/// sin IGV, en centavos por unidad y con fracción: una caja de 12 a S/ 25
/// deja S/ 2.083333 por unidad.
class ReglasPrecio {
  /// El precio más bajo con el que no se pierde: el costo más el IGV que se
  /// le cobra al cliente y se le paga a SUNAT. Con costo S/ 30 es S/ 35.40.
  static int minimo(double costo) => Igv.agregar(_centavosArriba(costo));

  /// El precio con `margen` % de ganancia sobre el costo sin IGV, y el IGV
  /// encima: costo S/ 30 con 20 % es S/ 36 sin IGV y S/ 42.48 con IGV.
  static int conGanancia(double costo, int margen) =>
      Igv.agregar((costo * (100 + margen) / 100).round());

  /// Lo que queda por unidad: el precio sin IGV menos el costo. Negativo si
  /// se pierde.
  static double ganancia(int precio, double costo) =>
      Igv.desagregar(precio).base - costo;

  /// Lo que costó cada unidad, en centavos: `costoTotal` en centavos y
  /// `cantidad` en milésimas. Null sin cantidad o sin costo.
  static double? costoUnitario(int costoTotal, int cantidad) =>
      cantidad <= 0 || costoTotal <= 0
      ? null
      : costoTotal * Cantidad.escala / cantidad;

  /// Si el precio ya no cubre el costo más el IGV.
  static bool bajoElCosto(int precio, double costo) => precio < minimo(costo);

  /// Redondea hacia arriba sin que el ruido de los decimales sume un
  /// céntimo: 3000.0000000001 sigue siendo 3000.
  static int _centavosArriba(double costo) => (costo - 1e-6).ceil();
}
