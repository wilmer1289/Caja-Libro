import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/tema.dart';
import '../../dominio/usuario.dart';
import '../../estado/estado_caja.dart';

/// Elegir o cambiar la propia contraseña.
///
/// Obligatoria: la puso el administrador al crear el usuario (o al
/// restablecerla), y al entrar la persona elige la suya. No pide la actual
/// porque la acaba de escribir para entrar, y «Salir» vuelve al login.
class ClaveDialogo extends StatefulWidget {
  const ClaveDialogo({super.key, this.obligatoria = false});

  final bool obligatoria;

  /// Devuelve la cuenta con su contraseña nueva, o null si se canceló.
  static Future<Usuario?> abrir(
    BuildContext context, {
    bool obligatoria = false,
  }) => showDialog<Usuario>(
    context: context,
    barrierDismissible: !obligatoria,
    barrierColor: Tokens.cromo.withValues(alpha: 0.40),
    builder: (_) => ClaveDialogo(obligatoria: obligatoria),
  );

  @override
  State<ClaveDialogo> createState() => _ClaveDialogoState();
}

class _ClaveDialogoState extends State<ClaveDialogo> {
  final _actual = TextEditingController();
  final _nueva = TextEditingController();
  final _repetida = TextEditingController();
  bool _intento = false;
  bool _guardando = false;
  String? _error;

  @override
  void dispose() {
    _actual.dispose();
    _nueva.dispose();
    _repetida.dispose();
    super.dispose();
  }

  String? get _errorNueva => _intento ? Clave.problema(_nueva.text) : null;

  String? get _errorRepetida => _intento && _repetida.text != _nueva.text
      ? 'No es igual a la de arriba.'
      : null;

  String? get _errorActual =>
      _intento && !widget.obligatoria && _actual.text.isEmpty
      ? 'Escribe la que usas ahora.'
      : null;

  Future<void> _guardar() async {
    setState(() {
      _intento = true;
      _error = null;
    });
    if (_errorNueva != null || _errorRepetida != null || _errorActual != null) {
      return;
    }
    setState(() => _guardando = true);
    try {
      final cuenta = await context.read<EstadoCaja>().cambiarMiClave(
        actual: widget.obligatoria ? null : _actual.text,
        nueva: _nueva.text,
      );
      if (mounted) Navigator.of(context).pop(cuenta);
    } on ArgumentError catch (e) {
      if (mounted) {
        setState(() {
          _guardando = false;
          _error = '${e.message}';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cuenta = context.read<EstadoCaja>().sesion;
    final obligatoria = widget.obligatoria;
    final nombre = cuenta?.nombre ?? '';

    return Dialog(
      insetPadding: const EdgeInsets.all(20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 20, 22, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: Tokens.marca,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.key_outlined,
                      color: Colors.white,
                      size: 21,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          obligatoria
                              ? 'Elige tu contraseña'
                              : 'Cambiar mi contraseña',
                          style: const TextStyle(
                            fontSize: 17.5,
                            fontWeight: FontWeight.w800,
                            color: Tokens.texto,
                          ),
                        ),
                        Text(
                          cuenta == null ? '' : '$nombre · ${cuenta.usuario}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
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
              const SizedBox(height: 16),
              if (obligatoria) ...[
                Text(
                  'Hola${nombre.isEmpty ? '' : ', $nombre'}. La contraseña '
                  'que te dio el administrador es para la primera vez: '
                  'elige una tuya, que sólo sepas tú.',
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.4,
                    color: Tokens.texto2,
                  ),
                ),
                const SizedBox(height: 14),
              ] else ...[
                CampoClave(
                  controller: _actual,
                  etiqueta: 'Contraseña actual',
                  error: _errorActual,
                  autofocus: true,
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 12),
              ],
              CampoClave(
                controller: _nueva,
                etiqueta: 'Contraseña nueva',
                ayuda: 'Al menos ${Clave.largoMinimo} caracteres.',
                error: _errorNueva,
                autofocus: obligatoria,
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              CampoClave(
                controller: _repetida,
                etiqueta: 'Repítela',
                error: _errorRepetida,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _guardar(),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Tokens.salio,
                  ),
                ),
              ],
              const SizedBox(height: 18),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  TextButton(
                    onPressed: _guardando
                        ? null
                        : () => Navigator.of(context).pop(),
                    child: Text(obligatoria ? 'Salir' : 'Cancelar'),
                  ),
                  FilledButton(
                    onPressed: _guardando ? null : _guardar,
                    child: Text(obligatoria ? 'Guardar y entrar' : 'Guardar'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Un campo de contraseña con el ojo para verla mientras se escribe: en el
/// celular es fácil equivocarse una letra sin darse cuenta.
class CampoClave extends StatefulWidget {
  const CampoClave({
    super.key,
    required this.controller,
    required this.etiqueta,
    this.ayuda,
    this.error,
    this.autofocus = false,
    this.onChanged,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String etiqueta;
  final String? ayuda;
  final String? error;
  final bool autofocus;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  State<CampoClave> createState() => _CampoClaveState();
}

class _CampoClaveState extends State<CampoClave> {
  bool _visible = false;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: widget.controller,
      autofocus: widget.autofocus,
      obscureText: !_visible,
      autocorrect: false,
      enableSuggestions: false,
      decoration: InputDecoration(
        labelText: widget.etiqueta,
        helperText: widget.ayuda,
        errorText: widget.error,
        suffixIcon: IconButton(
          tooltip: _visible ? 'Ocultar' : 'Ver',
          onPressed: () => setState(() => _visible = !_visible),
          icon: Icon(
            _visible
                ? Icons.visibility_off_outlined
                : Icons.visibility_outlined,
            size: 20,
          ),
        ),
      ),
      onChanged: widget.onChanged,
      onSubmitted: widget.onSubmitted,
    );
  }
}
