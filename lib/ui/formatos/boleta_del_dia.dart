import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/formato.dart';
import '../../dominio/boleta_dia.dart';
import '../../estado/estado_caja.dart';
import 'recibo_hoja.dart';

/// Emitir y ver la boleta del día: una sola boleta por las ventas de hasta
/// S/ 5 que se hicieron sin comprobante.
class BoletaDelDia {
  BoletaDelDia._();

  /// Pregunta, emite la boleta del día de `dia` y la muestra. Devuelve la
  /// boleta emitida, o null si no se emitió.
  static Future<BoletaDia?> emitir(
    BuildContext context,
    DiaSinBoleta dia,
  ) async {
    final estado = context.read<EstadoCaja>();
    final mensajero = ScaffoldMessenger.of(context);
    final ventas = dia.cantidad == 1 ? '1 venta' : 'las ${dia.cantidad} ventas';
    final seguro = await showDialog<bool>(
      context: context,
      builder: (contexto) => AlertDialog(
        title: const Text('Emitir la boleta del día'),
        content: Text(
          'Una sola boleta B001 por $ventas de hasta S/ 5.00 sin comprobante '
          'del ${Formato.fecha(dia.fecha)}: '
          '${Formato.soles(dia.centavos / 100)} con IGV.\n\n'
          'Esas ventas ya están en los libros: la boleta no los cambia.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(contexto).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(contexto).pop(true),
            child: const Text('Emitir'),
          ),
        ],
      ),
    );
    if (seguro != true || !context.mounted) return null;
    try {
      final boleta = await estado.emitirBoletaDelDia(dia.fecha);
      if (context.mounted) await ver(context, boleta);
      return boleta;
    } on ArgumentError catch (e) {
      mensajero.showSnackBar(SnackBar(content: Text('${e.message}')));
      return null;
    }
  }

  /// La boleta del día en pantalla, para verla, imprimirla o descargarla.
  static Future<void> ver(BuildContext context, BoletaDia boleta) {
    final estado = context.read<EstadoCaja>();
    return BoletaDiaHoja.abrir(
      context,
      boleta: boleta,
      negocio: estado.negocio,
      medios: estado.mediosDeBoletaDia(boleta),
    );
  }
}
