import 'package:flutter/material.dart';

import '../../core/busqueda.dart';
import '../../core/formato.dart';
import '../../core/tema.dart';
import '../../dominio/fiado.dart';
import '../registro/registro_componentes.dart';

String _soles(int centavos) => Formato.soles(centavos / 100);

/// «Debe S/ 12.00 desde el 28 nov.» o «Está al día».
String estadoDeCuenta(CuentaFiado cuenta) {
  final desde = cuenta.desde;
  if (cuenta.alDia || desde == null) return 'Está al día';
  return 'Debe ${_soles(cuenta.debe)} desde el ${Formato.fechaCorta(desde)}';
}

/// Al fiar en «Cobrar», debajo del nombre: si el cliente ya tiene cuenta,
/// cuánto debe; y los que se parecen a lo escrito, para tocar uno y que todo
/// vaya a la misma cuenta. Con el nombre vacío, quienes deben.
class SugerenciasFiado extends StatelessWidget {
  const SugerenciasFiado({
    super.key,
    required this.texto,
    required this.cuentas,
    required this.onElegir,
  });

  final String texto;
  final List<CuentaFiado> cuentas;
  final ValueChanged<CuentaFiado> onElegir;

  static const _maximo = 4;

  @override
  Widget build(BuildContext context) {
    final clave = CuentaFiado.claveDe(texto);
    final palabras = palabrasDe(texto);
    CuentaFiado? exacta;
    final parecidas = <CuentaFiado>[];
    for (final c in cuentas) {
      if (clave.isNotEmpty && c.clave == clave) {
        exacta = c;
      } else if (palabras.isEmpty ? !c.alDia : coincide(c.clave, palabras)) {
        parecidas.add(c);
      }
    }

    final hijos = <Widget>[
      if (exacta != null)
        _Nota(
          icono: Icons.account_circle_outlined,
          texto: exacta.alDia
              ? '${exacta.nombre} ya tiene cuenta y está al día: esto se '
                    'anota en ella.'
              : '${exacta.nombre} ya debe ${_soles(exacta.debe)}: esto se '
                    'suma a su cuenta.',
        ),
      if (parecidas.isNotEmpty) ...[
        if (exacta != null) const SizedBox(height: 8),
        Text(
          palabras.isEmpty ? 'Quienes te deben:' : '¿Es alguno de ellos?',
          style: const TextStyle(fontSize: 12, color: Tokens.texto2),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final c in parecidas.take(_maximo))
              ActionChip(
                avatar: const Icon(
                  Icons.person_outline_rounded,
                  size: 16,
                  color: Tokens.fiado,
                ),
                label: Text(
                  c.alDia
                      ? '${c.nombre} · al día'
                      : '${c.nombre} · ${_soles(c.debe)}',
                ),
                onPressed: () => onElegir(c),
              ),
          ],
        ),
      ],
    ];
    if (hijos.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: hijos,
      ),
    );
  }
}

/// Lo que se aclara al elegir «Fiado» como medio.
class AvisoFiado extends StatelessWidget {
  const AvisoFiado({super.key});

  @override
  Widget build(BuildContext context) {
    return const _Nota(
      icono: Icons.handshake_outlined,
      texto:
          'Se lo lleva ahora y lo paga después: no entra plata a la caja. '
          'Queda en «Lo que te deben» hasta que lo cobres en Entró → Cobros '
          'de fiado.',
    );
  }
}

class _Nota extends StatelessWidget {
  const _Nota({required this.icono, required this.texto});

  final IconData icono;
  final String texto;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: Tokens.fiadoSuave,
        borderRadius: BorderRadius.circular(Tokens.radio),
        border: Border.all(color: Tokens.fiado.withValues(alpha: .25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icono, size: 18, color: Tokens.fiado),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              texto,
              style: const TextStyle(fontSize: 12.5, color: Tokens.texto),
            ),
          ),
        ],
      ),
    );
  }
}

/// En Entró → «Cobros de fiado»: de quién es el pago. Cada cliente que
/// debe, con cuánto; o una deuda de antes de la app, que no tiene cuenta
/// aquí. Con muchos clientes aparece un buscador.
class SelectorDeudor extends StatefulWidget {
  const SelectorDeudor({
    super.key,
    required this.cuentas,
    required this.elegido,
    required this.onElegir,
    this.error,
  });

  /// Todas las cuentas: se ofrecen las que deben y la elegida.
  final List<CuentaFiado> cuentas;

  /// El nombre elegido; null es una deuda de antes.
  final String? elegido;
  final ValueChanged<CuentaFiado?> onElegir;
  final String? error;

  static const _sinBuscador = 8;

  @override
  State<SelectorDeudor> createState() => _SelectorDeudorState();
}

class _SelectorDeudorState extends State<SelectorDeudor> {
  final _buscar = TextEditingController();

  @override
  void dispose() {
    _buscar.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final elegida = widget.elegido == null
        ? null
        : CuentaFiado.claveDe(widget.elegido!);
    final ofrecidas = [
      for (final c in widget.cuentas)
        if (!c.alDia || c.clave == elegida) c,
    ];
    final conBuscador = ofrecidas.length > SelectorDeudor._sinBuscador;
    final palabras = palabrasDe(_buscar.text);
    final visibles = [
      for (final c in ofrecidas)
        if (c.clave == elegida || coincide(c.clave, palabras)) c,
    ];
    final cuenta = elegida == null
        ? null
        : CuentasFiado.buscar(widget.cuentas, widget.elegido!);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const EtiquetaRegistro('¿Quién paga?'),
        if (conBuscador) ...[
          TextField(
            controller: _buscar,
            decoration: const InputDecoration(
              hintText: 'Buscar cliente',
              prefixIcon: Icon(Icons.search_rounded, size: 20),
              isDense: true,
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
        ],
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final c in visibles)
              ChoiceChip(
                label: Text(
                  c.alDia
                      ? '${c.nombre} · al día'
                      : '${c.nombre} · ${_soles(c.debe)}',
                ),
                selected: c.clave == elegida,
                onSelected: (_) => widget.onElegir(c),
              ),
            ChoiceChip(
              label: const Text('Una deuda de antes'),
              selected: widget.elegido == null,
              onSelected: (_) => widget.onElegir(null),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          widget.elegido == null
              ? ofrecidas.isEmpty
                    ? 'Nadie te debe en la app. Si es una deuda de antes, sólo '
                          'anota el monto.'
                    : 'Una deuda anotada antes de usar la app: no se '
                          'descuenta de ninguna cuenta.'
              : cuenta == null
              ? 'Se descuenta de la cuenta de ${widget.elegido}.'
              : '${estadoDeCuenta(cuenta)}. Puede pagar una parte.',
          style: const TextStyle(fontSize: 12, color: Tokens.texto2),
        ),
        if (widget.error != null) ...[
          const SizedBox(height: 6),
          Text(
            widget.error!,
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.error,
            ),
          ),
        ],
      ],
    );
  }
}
