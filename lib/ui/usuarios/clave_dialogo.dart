import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/tema.dart';
import '../../estado/estado_caja.dart';

/// Antes de mostrar una contraseña, el administrador escribe la suya. Así,
/// si dejó la app abierta y se alejó, nadie más ve las de su gente.
///
/// Nadie cambia su propia contraseña (Wilmer, 2026-12-03): por eso aquí no
/// hay «cambiar mi contraseña», sólo confirmar que es él.
class ConfirmarIdentidad extends StatefulWidget {
  const ConfirmarIdentidad({super.key});

  /// True si escribió bien su contraseña.
  static Future<bool> abrir(BuildContext context) async =>
      await showDialog<bool>(
        context: context,
        barrierColor: Tokens.cromo.withValues(alpha: 0.40),
        builder: (_) => const ConfirmarIdentidad(),
      ) ??
      false;

  @override
  State<ConfirmarIdentidad> createState() => _ConfirmarIdentidadState();
}

class _ConfirmarIdentidadState extends State<ConfirmarIdentidad> {
  final _clave = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _clave.dispose();
    super.dispose();
  }

  void _confirmar() {
    if (_clave.text.isEmpty) {
      setState(() => _error = 'Escribe tu contraseña.');
      return;
    }
    if (context.read<EstadoCaja>().confirmarIdentidad(_clave.text)) {
      Navigator.of(context).pop(true);
    } else {
      setState(() => _error = 'Esa no es tu contraseña.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final minutos = EstadoCaja.vigenciaConfirmacion.inMinutes;
    return AlertDialog(
      icon: const Icon(Icons.lock_outline_rounded, color: Tokens.marcaOscura),
      title: const Text('Confirma que eres tú'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Para ver las contraseñas que pusiste, escribe la tuya. Vale '
              'por $minutos minutos.',
              style: const TextStyle(
                fontSize: 13,
                height: 1.4,
                color: Tokens.texto2,
              ),
            ),
            const SizedBox(height: 14),
            CampoClave(
              controller: _clave,
              etiqueta: 'Tu contraseña',
              autofocus: true,
              error: _error,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              onSubmitted: (_) => _confirmar(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(onPressed: _confirmar, child: const Text('Confirmar')),
      ],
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
        helperMaxLines: 2,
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
