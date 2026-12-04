import 'dart:convert';

/// Un servicio cobrado en una venta: lo que no sale del almacén, como un
/// delivery, una instalación o una inyección.
///
/// Se guarda con la venta y con su importe sin IGV: los productos del
/// kardex y los servicios suman juntos el valor de venta, y la boleta los
/// lista uno por uno.
class ServicioVendido {
  const ServicioVendido({required this.descripcion, required this.importe});

  final String descripcion;

  /// Sin IGV, en centavos.
  final int importe;

  static int total(Iterable<ServicioVendido> servicios) =>
      servicios.fold(0, (suma, s) => suma + s.importe);

  /// Lo que se guarda en la columna `servicios`: null si no hay ninguno.
  static String? aTexto(List<ServicioVendido> servicios) => servicios.isEmpty
      ? null
      : jsonEncode([
          for (final s in servicios)
            {'descripcion': s.descripcion, 'importe': s.importe},
        ]);

  /// Tolerante a propósito: una fila vieja o dañada no debe tumbar el
  /// historial; se lee como una venta sin servicios.
  static List<ServicioVendido> desdeTexto(String? texto) {
    if (texto == null || texto.trim().isEmpty) return const [];
    try {
      final lista = jsonDecode(texto);
      if (lista is! List) return const [];
      return List.unmodifiable([
        for (final s in lista)
          if (s is Map && s['descripcion'] is String && s['importe'] is int)
            ServicioVendido(
              descripcion: s['descripcion'] as String,
              importe: s['importe'] as int,
            ),
      ]);
    } on FormatException {
      return const [];
    }
  }

  @override
  bool operator ==(Object other) =>
      other is ServicioVendido &&
      other.descripcion == descripcion &&
      other.importe == importe;

  @override
  int get hashCode => Object.hash(descripcion, importe);

  @override
  String toString() => 'ServicioVendido($descripcion, $importe)';
}
