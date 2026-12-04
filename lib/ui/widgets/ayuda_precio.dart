import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/formato.dart';
import '../../core/tema.dart';
import '../../dominio/igv.dart';
import '../../dominio/negocio.dart';
import '../../dominio/precio.dart';
import '../../estado/estado_caja.dart';

/// Lo que va debajo del campo «Precio de venta»: el mínimo para no perder,
/// cuánto se gana con lo escrito y un precio con la ganancia que usa el
/// negocio. Un precio bajo sólo se avisa: quien decide es el administrador.
class AyudaPrecio extends StatelessWidget {
  const AyudaPrecio({
    super.key,
    required this.costo,
    required this.precio,
    this.onUsar,
    this.unidad = 'und',
    this.avisarSinPrecio = false,
  });

  /// Lo que costó cada unidad, sin IGV, en centavos. Null si no se sabe.
  final double? costo;

  /// Lo escrito, con IGV, en centavos. Null si está vacío o no se entiende.
  final int? precio;

  /// Pone el precio sugerido en el campo.
  final ValueChanged<int>? onUsar;

  /// «und», «kg»: para decir cuánto se gana por cada una.
  final String unidad;

  /// Recuerda, con el campo vacío, que sin precio no se vende.
  final bool avisarSinPrecio;

  static String _soles(num centavos) => Formato.soles(centavos / 100);

  @override
  Widget build(BuildContext context) {
    final costo = this.costo;
    final precio = this.precio;
    final lineas = <Widget>[];

    if (costo == null || costo <= 0) {
      lineas.add(
        _Texto(
          precio == null
              ? 'Lo que paga el cliente, con IGV.'
              : 'Lo que paga el cliente. Sin IGV: '
                    '${_soles(Igv.desagregar(precio).base)}.',
        ),
      );
    } else {
      final minimo = ReglasPrecio.minimo(costo);
      lineas.add(
        _Texto(
          'Debe ser mayor a ${_soles(minimo)}: tu costo '
          '${_soles(costo)} más el IGV.',
        ),
      );
      if (precio != null) {
        final ganancia = ReglasPrecio.ganancia(precio, costo);
        if (precio < minimo) {
          final pierde = -ganancia < 1 ? 1 : -ganancia;
          lineas.add(
            _Aviso(
              'Está debajo del mínimo: pierdes ${_soles(pierde)} por '
              '$unidad.',
            ),
          );
        } else if (ganancia < 0.5) {
          lineas.add(
            const _Aviso(
              'Con este precio no ganas nada: es tu costo más el IGV.',
            ),
          );
        } else {
          final porcentaje = (ganancia / costo * 100).round();
          lineas.add(
            _Texto(
              'Sin IGV ${_soles(Igv.desagregar(precio).base)} · ganas '
              '${_soles(ganancia)} por $unidad ($porcentaje %).',
              color: Tokens.entro,
              peso: FontWeight.w600,
            ),
          );
        }
      }
      lineas.add(_Sugerencia(costo: costo, precio: precio, onUsar: onUsar));
    }
    if (avisarSinPrecio && precio == null) {
      lineas.add(const _Texto('Sin precio, este producto no se puede vender.'));
    }

    return Padding(
      padding: const EdgeInsets.only(top: 6, left: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < lineas.length; i++) ...[
            if (i > 0) const SizedBox(height: 4),
            lineas[i],
          ],
        ],
      ),
    );
  }
}

class _Texto extends StatelessWidget {
  const _Texto(this.texto, {this.color = Tokens.texto2, this.peso});

  final String texto;
  final Color color;
  final FontWeight? peso;

  @override
  Widget build(BuildContext context) => Text(
    texto,
    style: TextStyle(
      fontSize: 12,
      height: 1.35,
      color: color,
      fontWeight: peso,
      fontFeatures: const [FontFeature.tabularFigures()],
    ),
  );
}

/// Un precio que no cubre el costo: ámbar con su ícono, no sólo color.
class _Aviso extends StatelessWidget {
  const _Aviso(this.texto);

  final String texto;

  static const _tinta = Color(0xFF6B520F);

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(8, 6, 10, 6),
    decoration: BoxDecoration(
      color: const Color(0xFFFFF6E5),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: const Color(0xFFF0DCB4)),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.warning_amber_rounded, size: 15, color: _tinta),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            texto,
            style: const TextStyle(
              fontSize: 12,
              height: 1.35,
              fontWeight: FontWeight.w600,
              color: _tinta,
            ),
          ),
        ),
      ],
    ),
  );
}

/// «Con 20 % de ganancia: S/ 42.48 · Usar». El porcentaje se elige de una
/// lista y queda para todo el negocio.
class _Sugerencia extends StatelessWidget {
  const _Sugerencia({required this.costo, required this.precio, this.onUsar});

  final double costo;
  final int? precio;
  final ValueChanged<int>? onUsar;

  @override
  Widget build(BuildContext context) {
    final estado = context.watch<EstadoCaja>();
    final margen = estado.negocio.margenGanancia;
    final sugerido = ReglasPrecio.conGanancia(costo, margen);
    const estilo = TextStyle(fontSize: 12, color: Tokens.texto2);

    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 4,
      runSpacing: 2,
      children: [
        const Text('Con', style: estilo),
        PopupMenuButton<int>(
          tooltip: 'Cambiar la ganancia sugerida',
          initialValue: margen,
          onSelected: (valor) => estado.cambiarMargenGanancia(valor),
          itemBuilder: (_) => [
            for (final m in Negocio.margenes)
              PopupMenuItem(value: m, height: 36, child: Text('$m %')),
          ],
          child: Container(
            padding: const EdgeInsets.fromLTRB(8, 2, 4, 2),
            decoration: BoxDecoration(
              color: Tokens.fondo,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: Tokens.bordeFuerte),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$margen %',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Tokens.texto,
                  ),
                ),
                const Icon(
                  Icons.arrow_drop_down_rounded,
                  size: 18,
                  color: Tokens.texto2,
                ),
              ],
            ),
          ),
        ),
        const Text('de ganancia:', style: estilo),
        Text(
          Formato.soles(sugerido / 100),
          style: const TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            color: Tokens.texto,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
        if (onUsar != null && precio != sugerido)
          TextButton(
            onPressed: () => onUsar!(sugerido),
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: const Size(0, 32),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text('Usar este precio'),
          ),
      ],
    );
  }
}
