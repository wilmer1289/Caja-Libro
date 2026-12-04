import 'package:flutter/material.dart';

import '../../core/formato.dart';
import '../../core/tema.dart';
import '../../dominio/almacen.dart';
import '../../dominio/boleta.dart';
import '../../dominio/carrito.dart';
import '../../dominio/igv.dart';
import 'registro_componentes.dart';

/// El papel que se elige al cobrar. Mientras la app no mande nada a SUNAT,
/// todo sale como nota de venta: «Nota con RUC» sólo pide los datos de la
/// empresa. Por dentro siguen siendo boleta (B001) y factura (F001), que es
/// lo que serán cuando se conecte SUNAT. La serie y el número los pone la
/// app al guardar.
enum ComprobanteCobro {
  boleta('Nota de venta'),
  factura('Nota con RUC'),
  ninguno('Sin nota');

  const ComprobanteCobro(this.etiqueta);
  final String etiqueta;
}

/// Lo primero de «Cobrar»: cuánto se cobra y por qué. El total no se
/// escribe: sale de lo que lleva el cliente.
class TotalCobro extends StatelessWidget {
  const TotalCobro({
    super.key,
    required this.cobro,
    required this.centavos,
    required this.exportacion,
    required this.bloqueaBancarizacion,
  });

  final Cobro cobro;

  /// Lo que se cobra de verdad: el total, o sin IGV si es exportación.
  final int centavos;
  final bool exportacion;
  final bool bloqueaBancarizacion;

  static const _maximoLineas = 4;

  @override
  Widget build(BuildContext context) {
    final lineas = cobro.lineas;
    final servicios = cobro.servicios;
    final visibles = lineas.take(_maximoLineas).toList();
    final serviciosVisibles = servicios
        .take(_maximoLineas - visibles.length)
        .toList();
    final ocultas =
        lineas.length +
        servicios.length -
        visibles.length -
        serviciosVisibles.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        const EtiquetaRegistro('Total a cobrar'),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          decoration: BoxDecoration(
            color: Tokens.entroSuave,
            borderRadius: BorderRadius.circular(Tokens.radio),
            border: Border.all(color: Tokens.entro.withValues(alpha: .25)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                Formato.soles(centavos / 100),
                style: const TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.6,
                  color: Tokens.entro,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 2),
              Text(
                exportacion
                    ? 'Venta de exportación: no lleva IGV.'
                    : 'IGV incluido: '
                          '${Formato.soles(Igv.desagregar(centavos).igv / 100)}',
                style: const TextStyle(fontSize: 12.5, color: Tokens.texto2),
              ),
              const Divider(height: 22, color: Tokens.borde),
              for (final l in visibles)
                _Fila(
                  izquierda:
                      '${Cantidad.texto(l.cantidad)} '
                      '${l.producto.abreviaturaUnidad} · ${l.producto.nombre}',
                  derecha: Formato.soles(l.total / 100),
                  nota: l.descuento > 0
                      ? 'Descuento ${Formato.soles(l.descuento / 100)}'
                      : null,
                ),
              for (final s in serviciosVisibles)
                _Fila(
                  izquierda: s.descripcion,
                  derecha: Formato.soles(s.monto / 100),
                  nota: 'Servicio',
                ),
              if (ocultas > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    ocultas == 1 ? 'y 1 más' : 'y $ocultas más',
                    style: const TextStyle(fontSize: 12, color: Tokens.texto2),
                  ),
                ),
            ],
          ),
        ),
        if (bloqueaBancarizacion) ...[
          const SizedBox(height: 10),
          const AvisoRegistro(
            'Desde S/ 2,000 no se puede en efectivo (Ley de Bancarización). '
            'Elige Yape / Plin, transferencia, depósito o tarjeta para poder '
            'cobrar.',
            bloquea: true,
          ),
        ],
      ],
    );
  }
}

class _Fila extends StatelessWidget {
  const _Fila({required this.izquierda, required this.derecha, this.nota});

  final String izquierda;
  final String derecha;
  final String? nota;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  izquierda,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, color: Tokens.texto),
                ),
                if (nota != null)
                  Text(
                    nota!,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Tokens.texto2,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            derecha,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: Tokens.texto,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// Qué comprobante lleva la venta y, si el negocio vende al exterior, la
/// exportación escondida en «Más opciones».
class OpcionesCobro extends StatelessWidget {
  const OpcionesCobro({
    super.key,
    required this.comprobante,
    required this.onComprobante,
    required this.centavos,
    required this.totalConIgv,
    required this.puedeExportar,
    required this.exportacion,
    required this.onExportacion,
    this.esServicio = false,
  });

  final ComprobanteCobro comprobante;
  final ValueChanged<ComprobanteCobro> onComprobante;

  /// Lo que se cobra ahora; decide si se puede ir sin comprobante.
  final int centavos;

  /// El total con IGV, para decir cuánto queda sin él.
  final int totalConIgv;
  final bool puedeExportar;
  final bool exportacion;
  final ValueChanged<bool> onExportacion;
  final bool esServicio;

  @override
  Widget build(BuildContext context) {
    final puedeSinComprobante =
        centavos <= Boleta.topeSinComprobanteCentavos && !exportacion;

    // La app todavía no manda nada a SUNAT: lo que se imprime es una nota
    // de venta, y la boleta o factura válida se emite aparte. La de la nota
    // simple se lee en cada venta: va corta, en una línea.
    final ayuda = exportacion
        ? 'Una exportación va con los datos del comprador (F001). Si '
              'necesita factura, se emite aparte.'
        : switch (comprobante) {
            ComprobanteCobro.boleta =>
              'Si el cliente da su RUC, elige «Nota con RUC».',
            ComprobanteCobro.factura =>
              'Va con el RUC y la razón social del cliente (F001). Si '
                  'necesita factura, se emite aparte.',
            ComprobanteCobro.ninguno =>
              'Hasta S/ 5.00, si el cliente no la pide. Va en la boleta del '
                  'día.',
          };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const EtiquetaRegistro('Papel para el cliente'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final opcion in ComprobanteCobro.values)
              if (opcion == ComprobanteCobro.ninguno && !puedeSinComprobante)
                Tooltip(
                  message: 'Sólo en ventas de hasta S/ 5.00',
                  child: ChoiceChip(
                    label: Text(ComprobanteCobro.ninguno.etiqueta),
                    selected: false,
                    onSelected: null,
                  ),
                )
              else
                ChoiceChip(
                  label: Text(opcion.etiqueta),
                  selected: exportacion
                      ? opcion == ComprobanteCobro.factura
                      : comprobante == opcion,
                  onSelected: exportacion ? null : (_) => onComprobante(opcion),
                ),
          ],
        ),
        const SizedBox(height: 6),
        Text(ayuda, style: const TextStyle(fontSize: 12, color: Tokens.texto2)),
        if (puedeExportar && !esServicio) ...[
          const SizedBox(height: 10),
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: EdgeInsets.zero,
              childrenPadding: EdgeInsets.zero,
              initiallyExpanded: exportacion,
              title: const Text(
                'Más opciones',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: Tokens.texto,
                ),
              ),
              children: [
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: exportacion,
                  onChanged: (v) => onExportacion(v ?? false),
                  title: const Text(
                    'Venta de exportación',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    'No lleva IGV: se cobra '
                    '${Formato.soles(Igv.desagregar(totalConIgv).base / 100)}. '
                    'Va con la serie F001 y a la cuenta 70111.',
                    style: const TextStyle(fontSize: 11.5),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
