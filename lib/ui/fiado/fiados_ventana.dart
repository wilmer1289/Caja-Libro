import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/formato.dart';
import '../../core/tema.dart';
import '../../dominio/categoria.dart';
import '../../dominio/enums.dart';
import '../../dominio/fiado.dart';
import '../../dominio/movimiento.dart';
import '../../estado/estado_caja.dart';
import '../historial/acciones_movimiento.dart';
import '../registro/registro_hoja.dart';
import 'fiado_componentes.dart';

String _soles(int centavos) => Formato.soles(centavos / 100);

/// «Lo que te deben»: las cuentas de fiado.
///
/// Quién debe cuánto y desde cuándo, de la deuda más vieja a la más nueva.
/// Cada cuenta muestra lo que se llevó y lo que fue pagando, y desde ahí se
/// registra un pago: un cobro de fiado con su nombre.
class FiadosVentana extends StatefulWidget {
  const FiadosVentana({super.key, this.cliente});

  /// Abre directo la cuenta de este nombre.
  final String? cliente;

  static Future<void> abrir(BuildContext context, {String? cliente}) {
    return showDialog<void>(
      context: context,
      barrierColor: Tokens.cromo.withValues(alpha: 0.40),
      builder: (_) => Dialog(
        insetPadding: const EdgeInsets.all(20),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560, maxHeight: 720),
          child: FiadosVentana(cliente: cliente),
        ),
      ),
    );
  }

  @override
  State<FiadosVentana> createState() => _FiadosVentanaState();
}

class _FiadosVentanaState extends State<FiadosVentana> {
  /// La clave de la cuenta abierta; null muestra la lista.
  String? _abierta;

  @override
  void initState() {
    super.initState();
    final cliente = widget.cliente;
    if (cliente != null) _abierta = CuentaFiado.claveDe(cliente);
  }

  @override
  Widget build(BuildContext context) {
    final cuentas = context.watch<EstadoCaja>().cuentasFiado;
    CuentaFiado? abierta;
    for (final c in cuentas) {
      if (c.clave == _abierta) abierta = c;
    }
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 180),
      child: abierta == null
          ? _Lista(
              key: const ValueKey('lista'),
              cuentas: cuentas,
              onAbrir: (c) => setState(() => _abierta = c.clave),
            )
          : _Detalle(
              key: ValueKey(abierta.clave),
              cuenta: abierta,
              onVolver: () => setState(() => _abierta = null),
            ),
    );
  }
}

class _Cabeza extends StatelessWidget {
  const _Cabeza({required this.titulo, required this.detalle, this.onVolver});

  final String titulo;
  final String detalle;
  final VoidCallback? onVolver;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(onVolver == null ? 20 : 8, 16, 12, 14),
      color: Tokens.fiadoSuave,
      child: Row(
        children: [
          if (onVolver != null)
            IconButton(
              tooltip: 'Volver',
              onPressed: onVolver,
              icon: const Icon(Icons.chevron_left_rounded),
            )
          else
            Container(
              width: 42,
              height: 42,
              margin: const EdgeInsets.only(right: 12),
              decoration: BoxDecoration(
                color: Tokens.fiado,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.handshake_outlined,
                color: Colors.white,
                size: 22,
              ),
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  titulo,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: Tokens.texto,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detalle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12.5, color: Tokens.texto2),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Cerrar',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded, size: 20),
          ),
        ],
      ),
    );
  }
}

class _Lista extends StatelessWidget {
  const _Lista({super.key, required this.cuentas, required this.onAbrir});

  final List<CuentaFiado> cuentas;
  final ValueChanged<CuentaFiado> onAbrir;

  @override
  Widget build(BuildContext context) {
    final deben = [
      for (final c in cuentas)
        if (!c.alDia) c,
    ];
    final alDia = [
      for (final c in cuentas)
        if (c.alDia) c,
    ];
    final total = CuentasFiado.total(cuentas);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Cabeza(
          titulo: 'Lo que te deben',
          detalle: deben.isEmpty
              ? 'Nadie te debe nada.'
              : '${_soles(total)} entre '
                    '${deben.length == 1 ? '1 cliente' : '${deben.length} clientes'}',
        ),
        if (cuentas.isEmpty)
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 28, 24, 32),
            child: Text(
              'Cuando fíes al cobrar en «Atender», aquí ves quién te debe, '
              'cuánto y desde cuándo.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.5, color: Tokens.texto2),
            ),
          )
        else
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 14),
              children: [
                for (final c in deben)
                  _FilaCuenta(cuenta: c, onTap: () => onAbrir(c)),
                if (alDia.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 14, 8, 6),
                    child: Text(
                      'Al día · ${alDia.length}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: Tokens.texto2,
                      ),
                    ),
                  ),
                  for (final c in alDia)
                    _FilaCuenta(cuenta: c, onTap: () => onAbrir(c)),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _FilaCuenta extends StatelessWidget {
  const _FilaCuenta({required this.cuenta, required this.onTap});

  final CuentaFiado cuenta;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ventas = cuenta.ventas.length;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Tokens.radio),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: Row(
          children: [
            CircleAvatar(
              radius: 19,
              backgroundColor: cuenta.alDia
                  ? Tokens.fondo
                  : Tokens.fiado.withValues(alpha: .12),
              child: Text(
                cuenta.nombre.isEmpty
                    ? '?'
                    : cuenta.nombre.characters.first.toUpperCase(),
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: cuenta.alDia ? Tokens.texto2 : Tokens.fiado,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    cuenta.nombre,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: Tokens.texto,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    cuenta.alDia
                        ? 'Pagó todo · '
                              '${ventas == 1 ? '1 venta' : '$ventas ventas'}'
                        : 'Desde el ${Formato.fechaCorta(cuenta.desde!)} · '
                              '${ventas == 1 ? '1 venta' : '$ventas ventas'}',
                    style: const TextStyle(fontSize: 12, color: Tokens.texto2),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              cuenta.alDia ? 'Al día' : _soles(cuenta.debe),
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w800,
                color: cuenta.alDia ? Tokens.entro : Tokens.fiado,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: Tokens.texto2),
          ],
        ),
      ),
    );
  }
}

class _Detalle extends StatelessWidget {
  const _Detalle({super.key, required this.cuenta, required this.onVolver});

  final CuentaFiado cuenta;
  final VoidCallback onVolver;

  Future<void> _registrarPago(BuildContext context) => RegistroHoja.abrir(
    context,
    Tipo.entro,
    categoriaInicialId: Categoria.cobrosFiado.id,
    clienteFiadoInicial: cuenta.nombre,
  );

  @override
  Widget build(BuildContext context) {
    final movimientos = [...cuenta.ventas, ...cuenta.pagos]
      ..sort((a, b) {
        final fecha = b.fecha.compareTo(a.fecha);
        return fecha != 0 ? fecha : b.numero.compareTo(a.numero);
      });
    final documento = cuenta.documento;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Cabeza(
          titulo: cuenta.nombre,
          detalle: documento == null
              ? 'Cuenta de fiado'
              : 'Cuenta de fiado · ${documento.length == 11 ? 'RUC' : 'DNI'} '
                    '$documento',
          onVolver: onVolver,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      cuenta.alDia
                          ? 'Está al día'
                          : 'Debe ${_soles(cuenta.debe)}',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.4,
                        color: cuenta.alDia ? Tokens.entro : Tokens.fiado,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Se llevó ${_soles(cuenta.fiado)} · pagó '
                      '${_soles(cuenta.pagado)}'
                      '${cuenta.desde == null ? '' : ' · debe desde el ${Formato.fechaCorta(cuenta.desde!)}'}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: Tokens.texto2,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
          child: FilledButton.icon(
            onPressed: cuenta.alDia ? null : () => _registrarPago(context),
            style: FilledButton.styleFrom(
              backgroundColor: Tokens.fiado,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 48),
            ),
            icon: const Icon(Icons.payments_outlined, size: 19),
            label: const Text('Registrar un pago'),
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(20, 12, 20, 4),
          child: Text(
            'Lo que se llevó y lo que fue pagando',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: Tokens.texto2,
            ),
          ),
        ),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
            children: [
              for (final m in movimientos) _FilaMovimientoFiado(movimiento: m),
            ],
          ),
        ),
      ],
    );
  }
}

class _FilaMovimientoFiado extends StatelessWidget {
  const _FilaMovimientoFiado({required this.movimiento});

  final Movimiento movimiento;

  @override
  Widget build(BuildContext context) {
    final m = movimiento;
    final venta = CuentasFiado.esVentaFiada(m);
    final color = venta ? Tokens.fiado : Tokens.entro;
    return InkWell(
      onTap: () => AccionesMovimiento.abrir(context, m),
      borderRadius: BorderRadius.circular(Tokens.radio),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
        child: Row(
          children: [
            Icon(
              venta ? Icons.shopping_bag_outlined : Icons.payments_outlined,
              size: 19,
              color: color,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    venta
                        ? 'Se llevó · venta N° ${m.numero}'
                        : 'Pagó · ${m.medio.etiqueta}',
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: Tokens.texto,
                    ),
                  ),
                  Text(
                    [
                      Formato.fecha(m.fecha),
                      if ((m.mercaderiaNombre ?? '').trim().isNotEmpty)
                        m.mercaderiaNombre!.trim()
                      else if (m.concepto.trim().isNotEmpty)
                        m.concepto.trim(),
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: Tokens.texto2),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${venta ? '+' : '−'} ${_soles(m.centavos)}',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: color,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// «Fiado a Rosa · debe S/ 12.00 desde el 28 nov.»: lo que muestra la venta
/// fiada en sus papeles.
String resumenFiado(EstadoCaja estado, String cliente) {
  final cuenta = estado.cuentaFiadoDe(cliente);
  return cuenta == null ? 'Cuenta de fiado' : estadoDeCuenta(cuenta);
}
