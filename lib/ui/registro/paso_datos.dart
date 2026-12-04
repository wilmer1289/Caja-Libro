import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/formato.dart';
import '../../core/tema.dart';
import '../../dominio/categoria.dart';
import '../../dominio/enums.dart';
import '../../dominio/fiado.dart';
import '../../dominio/igv.dart';
import '../fiado/fiado_componentes.dart';
import 'campo_cuenta.dart';
import 'registro_componentes.dart';

/// Primer paso del registro: monto, categoría, medio de pago y datos del
/// movimiento. No guarda estado propio; recibe los datos y notifica cambios
/// al coordinador del registro.
class PasoDatos extends StatelessWidget {
  const PasoDatos({
    super.key,
    required this.tipo,
    required this.enDialogo,
    required this.monto,
    required this.centavos,
    required this.mostrarIgv,
    this.traeIgv,
    this.onTraeIgv,
    required this.errorMonto,
    required this.categoria,
    required this.categoriaId,
    required this.errorCategoria,
    required this.cuentaElegida,
    required this.errorCuenta,
    required this.medio,
    required this.fecha,
    required this.concepto,
    required this.contraparte,
    required this.documento,
    required this.exigeCliente,
    required this.errorNombre,
    required this.errorDocumento,
    required this.conRecibo,
    required this.enEfectivo,
    required this.emiteBoleta,
    required this.bloqueaBancarizacion,
    required this.bloqueaCajaCerrada,
    required this.onMontoChanged,
    required this.onMontoSubmitted,
    required this.onContraparteChanged,
    required this.onDocumentoChanged,
    required this.onElegirCategoria,
    required this.onAgregarCategoria,
    required this.onElegirCuenta,
    required this.onElegirMedio,
    required this.onElegirFecha,
    required this.onCambiarRecibo,
    this.encabezado,
    this.opciones,
    this.pideFactura = false,
    this.mostrarCliente = true,
    this.conFiado = false,
    this.soloEfectivo = false,
    this.fiado = false,
    this.cuentasFiado = const [],
    this.mostrarComprobantes = true,
    this.hintDocumento,
    this.debajoDeCategoria,
  });

  final Tipo tipo;

  /// En «Cobrar» se ofrece «Fiado» entre los medios.
  final bool conFiado;

  /// El cajero paga los gastos sólo en efectivo, con la plata de su caja.
  final bool soloEfectivo;

  /// Se está fiando: el nombre es obligatorio y se sugieren las cuentas.
  final bool fiado;

  /// Las cuentas de fiado, para sugerir el nombre al fiar.
  final List<CuentaFiado> cuentasFiado;

  /// El recibo: no va en lo fiado, que no movió plata.
  final bool mostrarComprobantes;

  /// Dónde va impreso el DNI o RUC, si no es en el recibo: en «Cobrar» va
  /// en la boleta o la factura.
  final String? hintDocumento;

  /// Debajo de la categoría: en «Cobros de fiado», quién paga.
  final Widget? debajoDeCategoria;

  /// En «Cobrar», el total ya calculado en lugar de «¿Cuánto fue?».
  final Widget? encabezado;

  /// En «Cobrar», el comprobante en lugar de «¿En qué?»: la categoría es
  /// siempre Ventas.
  final Widget? opciones;

  /// La factura pide la razón social y el RUC del cliente.
  final bool pideFactura;

  /// Sin comprobante no hace falta saber quién compró.
  final bool mostrarCliente;
  final bool enDialogo;
  final TextEditingController monto;
  final int? centavos;
  final bool mostrarIgv;

  /// Si la factura de lo que sale trae IGV; null cuando no se pregunta
  /// (lo que entra, o una categoría que no lleva IGV).
  final bool? traeIgv;
  final ValueChanged<bool>? onTraeIgv;
  final String? errorMonto;
  final Categoria? categoria;
  final String? categoriaId;
  final String? errorCategoria;
  final String? cuentaElegida;
  final String? errorCuenta;
  final MedioPago medio;
  final DateTime fecha;
  final TextEditingController concepto;
  final TextEditingController contraparte;
  final TextEditingController documento;
  final bool exigeCliente;
  final String? errorNombre;
  final String? errorDocumento;
  final bool conRecibo;
  final bool enEfectivo;
  final bool emiteBoleta;
  final bool bloqueaBancarizacion;
  final bool bloqueaCajaCerrada;
  final ValueChanged<String> onMontoChanged;
  final ValueChanged<String> onMontoSubmitted;
  final ValueChanged<String> onContraparteChanged;
  final ValueChanged<String> onDocumentoChanged;
  final ValueChanged<Categoria> onElegirCategoria;
  final VoidCallback? onAgregarCategoria;
  final ValueChanged<String?> onElegirCuenta;
  final ValueChanged<MedioPago> onElegirMedio;

  /// Null: la fecha no se cambia (sólo el administrador registra con otra).
  final VoidCallback? onElegirFecha;
  final ValueChanged<bool> onCambiarRecibo;

  @override
  Widget build(BuildContext context) {
    final entro = tipo == Tipo.entro;
    final color = entro ? Tokens.entro : Tokens.salio;

    final montoWidget = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const EtiquetaRegistro('¿Cuánto fue?'),
        TextField(
          controller: monto,
          autofocus: true,
          textInputAction: TextInputAction.done,
          onSubmitted: onMontoSubmitted,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
          ],
          style: TextStyle(
            fontSize: 30,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
            color: color,
          ),
          decoration: InputDecoration(
            prefixText: 'S/ ',
            prefixStyle: TextStyle(
              fontFamily: Tokens.tipografia,
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: color.withValues(alpha: 0.7),
            ),
            hintText: '0.00',
            errorText: errorMonto,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 14,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(Tokens.radio),
              borderSide: BorderSide(color: color, width: 1.8),
            ),
          ),
          onChanged: onMontoChanged,
        ),
        if (traeIgv != null) ...[
          const SizedBox(height: 10),
          InterruptorIgv(
            valor: traeIgv!,
            onCambiar: onTraeIgv ?? (_) {},
            detalle: !traeIgv!
                ? 'Actívalo si el comprobante separa el IGV.'
                : centavos == null
                ? 'Se separa el 18 % del monto.'
                : 'Incluye IGV '
                      '${Formato.soles(Igv.desagregar(centavos!).igv / 100)}',
          ),
        ] else if (mostrarIgv && centavos != null) ...[
          const SizedBox(height: 10),
          LineaIgv(centavos: centavos!),
        ],
        if (bloqueaBancarizacion) ...[
          const SizedBox(height: 10),
          const AvisoRegistro(
            'Desde S/ 2,000 no se puede en efectivo (Ley de Bancarización). '
            'Elige Yape / Plin, transferencia, depósito o tarjeta para poder '
            'guardar.',
            bloquea: true,
          ),
        ],
      ],
    );

    final categoriasWidget = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const EtiquetaRegistro('¿En qué?'),
        CategoriasRegistro(
          tipo: tipo,
          elegida: categoriaId,
          onElegir: onElegirCategoria,
          onAgregar: onAgregarCategoria,
        ),
        if (errorCategoria != null) ...[
          const SizedBox(height: 6),
          Text(
            errorCategoria!,
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.error,
            ),
          ),
        ],
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: (categoria?.pideCuenta ?? false)
              ? Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const EtiquetaRegistro('¿En qué exactamente?'),
                      CampoCuentaPcge(
                        tipo: tipo,
                        elegida: cuentaElegida,
                        error: errorCuenta,
                        onElegir: onElegirCuenta,
                      ),
                    ],
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );

    final mediosWidget = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        EtiquetaRegistro(conFiado ? '¿Cómo paga?' : '¿Cómo se pagó?'),
        MediosRegistro(
          elegido: medio,
          onElegir: onElegirMedio,
          conFiado: conFiado,
          soloEfectivo: soloEfectivo,
        ),
        if (soloEfectivo) ...[
          const SizedBox(height: 8),
          const Text(
            'Los gastos se pagan con la plata de tu caja.',
            style: TextStyle(fontSize: 12.5, color: Tokens.texto2),
          ),
        ],
        if (fiado) ...[const SizedBox(height: 10), const AvisoFiado()],
        if (bloqueaCajaCerrada) ...[
          const SizedBox(height: 10),
          const AvisoRegistro(
            'La caja está cerrada y el efectivo entra y sale de ella: '
            'primero ábrela, o elige otro medio de pago.',
            bloquea: true,
          ),
        ],
      ],
    );

    final cuandoWidget = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const EtiquetaRegistro('¿Cuándo?'),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: onElegirFecha,
            icon: const Icon(Icons.calendar_today_outlined, size: 18),
            label: Text(Formato.fechaRelativa(fecha)),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 50),
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.symmetric(horizontal: 16),
            ),
          ),
        ),
        if (onElegirFecha == null) ...[
          const SizedBox(height: 6),
          const Text(
            'Sólo el administrador registra con otra fecha.',
            style: TextStyle(fontSize: 12, color: Tokens.texto2),
          ),
        ],
      ],
    );

    final detalleWidget = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        const EtiquetaRegistro('Detalle (opcional)'),
        TextField(
          controller: concepto,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            // Las ventas van por «Atender»: Entró ya no las anota.
            hintText: opciones != null
                ? 'Ej. Pedido por WhatsApp'
                : tipo == Tipo.entro
                ? 'Ej. Pago del fiado de Rosa'
                : 'Ej. Pago de luz de octubre',
          ),
        ),
      ],
    );

    final contraparteWidget = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        EtiquetaRegistro(
          pideFactura
              ? 'Razón social del cliente (obligatorio)'
              : fiado
              ? 'A quién se le fía (obligatorio)'
              : exigeCliente
              ? 'Cliente (obligatorio desde S/ 700)'
              : entro
              ? 'Cliente (opcional)'
              : 'Proveedor (opcional)',
        ),
        TextField(
          controller: contraparte,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(
            hintText: fiado ? 'Nombre del cliente' : 'Nombre',
            errorText: errorNombre,
          ),
          onChanged: onContraparteChanged,
        ),
        if (fiado)
          SugerenciasFiado(
            texto: contraparte.text,
            cuentas: cuentasFiado,
            onElegir: (cuenta) {
              contraparte.text = cuenta.nombre;
              if (documento.text.trim().isEmpty && cuenta.documento != null) {
                documento.text = cuenta.documento!;
                onDocumentoChanged(documento.text);
              }
              onContraparteChanged(cuenta.nombre);
            },
          ),
      ],
    );

    // A la vista, sin plegar: el DNI o RUC va junto al nombre, que es donde
    // se busca. Por banco no aparece: va con el voucher, en el paso siguiente.
    final documentoWidget = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        EtiquetaRegistro(
          pideFactura
              ? 'RUC del cliente (obligatorio)'
              : exigeCliente
              ? 'DNI o RUC (obligatorio)'
              : 'DNI o RUC (opcional)',
        ),
        TextField(
          controller: documento,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[0-9]')),
            LengthLimitingTextInputFormatter(11),
          ],
          decoration: InputDecoration(
            // Sin venta no hay boleta: el documento va sólo en el recibo.
            hintText:
                hintDocumento ??
                (emiteBoleta
                    ? 'Va impreso en el recibo y la nota de venta'
                    : 'Va impreso en el recibo'),
            errorText: errorDocumento,
          ),
          onChanged: onDocumentoChanged,
        ),
      ],
    );

    // Por banco, quién pagó y su documento van con el voucher, en el paso
    // siguiente: allí está todo lo que pide el Formato 1.2.
    final enBanco = medio.cuenta == Cuenta.banco;
    final alVoucherWidget = Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: Tokens.fondo,
        borderRadius: BorderRadius.circular(Tokens.radio),
        border: Border.all(color: Tokens.borde),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.receipt_long_outlined,
            size: 18,
            color: Tokens.texto2,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              entro
                  ? 'Quién pagó, su DNI o RUC y el N° de operación van en el '
                        'paso siguiente, con el voucher.'
                  : 'A quién se le pagó, su DNI o RUC y el N° de operación '
                        'van en el paso siguiente, con el voucher.',
              style: const TextStyle(fontSize: 12.5, color: Tokens.texto2),
            ),
          ),
        ],
      ),
    );

    final comprobantesWidget = ComprobantesRegistro(
      tipo: tipo,
      conRecibo: conRecibo,
      onRecibo: onCambiarRecibo,
      enEfectivo: enEfectivo,
      // En «Cobrar» el comprobante se elige con las fichas: la nota de que
      // se asigna solo ya no aplica.
      emiteBoleta: emiteBoleta && opciones == null,
      exigeCliente: exigeCliente,
      titulo: opciones == null ? 'Comprobantes' : 'Uso interno',
    );

    final primero = encabezado ?? montoWidget;
    final segundo = debajoDeCategoria == null
        ? opciones ?? categoriasWidget
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              opciones ?? categoriasWidget,
              const SizedBox(height: 16),
              debajoDeCategoria!,
            ],
          );
    final cliente = <Widget>[
      if (enBanco)
        alVoucherWidget
      else if (mostrarCliente) ...[
        contraparteWidget,
        const SizedBox(height: 14),
        documentoWidget,
      ],
    ];

    List<Widget> columnaCompleta() => [
      primero,
      const SizedBox(height: 18),
      segundo,
      const SizedBox(height: 18),
      mediosWidget,
      const SizedBox(height: 18),
      cuandoWidget,
      const SizedBox(height: 18),
      detalleWidget,
      if (cliente.isNotEmpty) ...[const SizedBox(height: 14), ...cliente],
      if (mostrarComprobantes) ...[
        const SizedBox(height: 14),
        comprobantesWidget,
      ],
    ];

    if (!enDialogo) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: columnaCompleta(),
      );
    }

    return LayoutBuilder(
      builder: (context, medidas) {
        if (medidas.maxWidth < 664) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: columnaCompleta(),
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 11,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  primero,
                  const SizedBox(height: 22),
                  segundo,
                  const SizedBox(height: 22),
                  mediosWidget,
                ],
              ),
            ),
            Container(
              width: 1,
              margin: const EdgeInsets.symmetric(horizontal: 28),
              height: 360,
              color: Tokens.borde,
            ),
            Expanded(
              flex: 9,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  cuandoWidget,
                  const SizedBox(height: 18),
                  detalleWidget,
                  if (cliente.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    ...cliente,
                  ],
                  if (mostrarComprobantes) ...[
                    const SizedBox(height: 14),
                    comprobantesWidget,
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
