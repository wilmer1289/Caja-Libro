import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/formato.dart';
import '../../core/tema.dart';
import '../../dominio/usuario.dart';
import '../../estado/estado_caja.dart';
import 'clave_dialogo.dart';

/// Quiénes entran a la app y qué puede hacer cada uno. Sólo la abre el
/// administrador: crea usuarios, les cambia el rol, los desactiva, les pone
/// una contraseña nueva cuando la olvidan y ve las que les puso. Nadie
/// cambia la suya: la pone quien crea al usuario.
class UsuariosVentana extends StatefulWidget {
  const UsuariosVentana({super.key});

  static Future<void> abrir(BuildContext context) => showDialog<void>(
    context: context,
    barrierColor: Tokens.cromo.withValues(alpha: 0.40),
    builder: (_) => Dialog(
      insetPadding: const EdgeInsets.all(20),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600, maxHeight: 780),
        child: const UsuariosVentana(),
      ),
    ),
  );

  @override
  State<UsuariosVentana> createState() => _UsuariosVentanaState();
}

class _UsuariosVentanaState extends State<UsuariosVentana> {
  /// Lo que se está viendo: null, la lista; vacío, un usuario nuevo; si no,
  /// el id del usuario abierto.
  String? _abierto;

  /// Lo que se acaba de hacer, para decirlo arriba de la lista.
  String? _aviso;

  void _abrir(String? id) => setState(() {
    _abierto = id;
    _aviso = null;
  });

  @override
  Widget build(BuildContext context) {
    final estado = context.watch<EstadoCaja>();
    final usuarios = estado.usuarios;
    Usuario? abierto;
    for (final u in usuarios) {
      if (u.id == _abierto) abierto = u;
    }
    final enFormulario =
        _abierto != null && (_abierto!.isEmpty || abierto != null);

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 180),
      child: enFormulario
          ? _Formulario(
              key: ValueKey('formulario-$_abierto'),
              usuario: abierto,
              onVolver: () => _abrir(null),
              onListo: (aviso) => setState(() {
                _abierto = null;
                _aviso = aviso;
              }),
            )
          : _Lista(
              key: const ValueKey('lista'),
              usuarios: usuarios,
              sesion: estado.sesion,
              aviso: _aviso,
              onNuevo: () => _abrir(''),
              onAbrir: (u) => _abrir(u.id),
            ),
    );
  }
}

// ---------------------------------------------------------------------------
// Colores de cada rol: el naranja de la marca para quien manda, el verde de
// lo que entra para quien cobra, y la crema del inventario para el almacén.

Color _color(Rol rol) => switch (rol) {
  Rol.administrador => Tokens.marcaOscura,
  Rol.cajero => Tokens.entro,
  Rol.almacenero => Tokens.cromo,
};

Color _suave(Rol rol) => switch (rol) {
  Rol.administrador => Tokens.marcaSuave,
  Rol.cajero => Tokens.entroSuave,
  Rol.almacenero => Tokens.escenario,
};

IconData _icono(Rol rol) => switch (rol) {
  Rol.administrador => Icons.admin_panel_settings_outlined,
  Rol.cajero => Icons.point_of_sale_rounded,
  Rol.almacenero => Icons.inventory_2_outlined,
};

// ---------------------------------------------------------------------------

class _Cabeza extends StatelessWidget {
  const _Cabeza({required this.titulo, required this.detalle, this.onVolver});

  final String titulo;
  final String detalle;
  final VoidCallback? onVolver;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(onVolver == null ? 20 : 8, 16, 12, 14),
      color: Tokens.marcaSuave,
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
                color: Tokens.marca,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.group_outlined,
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
  const _Lista({
    super.key,
    required this.usuarios,
    required this.sesion,
    required this.aviso,
    required this.onNuevo,
    required this.onAbrir,
  });

  final List<Usuario> usuarios;
  final Usuario? sesion;
  final String? aviso;
  final VoidCallback onNuevo;
  final ValueChanged<Usuario> onAbrir;

  @override
  Widget build(BuildContext context) {
    final activos = usuarios.where((u) => u.activo).length;
    // La contraseña de fábrica es pública: está en la demo. Mientras alguien
    // la siga usando, se avisa arriba de todo.
    final deFabrica = [
      for (final u in usuarios)
        if (u.activo && u.clave == Clave.deFabrica) u,
    ];

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Cabeza(
          titulo: 'Usuarios',
          detalle:
              'Quién entra a la app y qué puede hacer · $activos '
              '${activos == 1 ? 'activo' : 'activos'}',
        ),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            children: [
              if (aviso != null)
                _Nota(
                  texto: aviso!,
                  icono: Icons.check_circle_outline_rounded,
                  color: Tokens.entro,
                  fondo: Tokens.entroSuave,
                ),
              // Nadie cambia la suya: la cuenta de fábrica se deja atrás
              // creando al administrador del negocio, que la desactiva.
              for (final u in deFabrica)
                _Nota(
                  texto: u.id == sesion?.id
                      ? 'Entras con la cuenta de fábrica: su contraseña '
                            '(usuario123) la conoce cualquiera que vio la '
                            'demo. Antes de usar la app en un negocio, crea '
                            'al administrador con su propia contraseña; '
                            'después entra con él y desactiva esta cuenta.'
                      : '«${u.usuario}» es la cuenta de fábrica: su '
                            'contraseña (usuario123) la conoce cualquiera que '
                            'vio la demo. Desactívala o ponle otra.',
                  icono: Icons.warning_amber_rounded,
                  color: Tokens.marcaOscura,
                  fondo: Tokens.marcaSuave,
                  accion: u.id == sesion?.id ? null : 'Abrir la cuenta',
                  onAccion: u.id == sesion?.id ? null : () => onAbrir(u),
                ),
              for (final u in usuarios)
                _FilaUsuario(
                  usuario: u,
                  esSesion: u.id == sesion?.id,
                  onTap: () => onAbrir(u),
                ),
            ],
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 16, 14),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Cada uno entra con su usuario, y lo que registra queda a '
                  'su nombre.',
                  style: TextStyle(fontSize: 12.5, color: Tokens.texto2),
                ),
              ),
              const SizedBox(width: 12),
              FilledButton.icon(
                onPressed: onNuevo,
                icon: const Icon(Icons.person_add_alt_1_rounded, size: 19),
                label: const Text('Nuevo usuario'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _FilaUsuario extends StatelessWidget {
  const _FilaUsuario({
    required this.usuario,
    required this.esSesion,
    required this.onTap,
  });

  final Usuario usuario;
  final bool esSesion;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final u = usuario;
    final detalle = [
      u.usuario,
      u.rol.etiqueta,
      if (u.rol == Rol.cajero) u.ventana.etiqueta.toLowerCase(),
    ].join(' · ');

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(Tokens.radio),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: Row(
          children: [
            CircleAvatar(
              radius: 19,
              backgroundColor: u.activo ? _suave(u.rol) : Tokens.fondo,
              child: Text(
                u.inicial,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: u.activo ? _color(u.rol) : Tokens.texto2,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          u.nombre,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: u.activo ? Tokens.texto : Tokens.texto2,
                          ),
                        ),
                      ),
                      if (esSesion) ...[
                        const SizedBox(width: 8),
                        const _Pastilla(
                          texto: 'Tú',
                          color: Tokens.texto2,
                          fondo: Tokens.fondo,
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    detalle,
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
            const SizedBox(width: 8),
            if (!u.activo)
              const _Pastilla(
                texto: 'Desactivado',
                color: Tokens.salio,
                fondo: Tokens.salioSuave,
              ),
            const SizedBox(width: 4),
            const Icon(Icons.chevron_right_rounded, color: Tokens.texto2),
          ],
        ),
      ),
    );
  }
}

class _Pastilla extends StatelessWidget {
  const _Pastilla({
    required this.texto,
    required this.color,
    required this.fondo,
  });

  final String texto;
  final Color color;
  final Color fondo;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: fondo,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        texto,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

class _Nota extends StatelessWidget {
  const _Nota({
    required this.texto,
    required this.icono,
    required this.color,
    required this.fondo,
    this.accion,
    this.onAccion,
  });

  final String texto;
  final IconData icono;
  final Color color;
  final Color fondo;
  final String? accion;
  final VoidCallback? onAccion;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(4, 0, 4, 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: BoxDecoration(
        color: fondo,
        borderRadius: BorderRadius.circular(Tokens.radio),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icono, size: 20, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  texto,
                  style: TextStyle(fontSize: 12.5, height: 1.4, color: color),
                ),
                if (accion != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: TextButton(
                      onPressed: onAccion,
                      style: TextButton.styleFrom(
                        foregroundColor: color,
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(0, 32),
                        textStyle: const TextStyle(
                          fontFamily: Tokens.tipografia,
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                      child: Text(accion!),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Crear o cambiar un usuario

class _Formulario extends StatefulWidget {
  const _Formulario({
    super.key,
    required this.usuario,
    required this.onVolver,
    required this.onListo,
  });

  /// Null: uno nuevo.
  final Usuario? usuario;
  final VoidCallback onVolver;

  /// Recibe lo que se le dice al volver a la lista.
  final ValueChanged<String> onListo;

  @override
  State<_Formulario> createState() => _FormularioState();
}

class _FormularioState extends State<_Formulario> {
  late final _nombre = TextEditingController(
    text: widget.usuario?.nombre ?? '',
  );
  final _usuario = TextEditingController();
  final _clave = TextEditingController();
  late Rol _rol = widget.usuario?.rol ?? Rol.cajero;
  late VentanaCajero _ventana = widget.usuario?.ventana ?? VentanaCajero.hoy;
  late bool _activo = widget.usuario?.activo ?? true;
  bool _intento = false;
  bool _guardando = false;
  String? _error;
  String? _nota;

  /// La contraseña a la vista, después de confirmar la propia.
  String? _claveVista;

  /// Por qué no se puede ver la contraseña.
  String? _avisoClave;

  bool get _nuevo => widget.usuario == null;

  @override
  void dispose() {
    _nombre.dispose();
    _usuario.dispose();
    _clave.dispose();
    super.dispose();
  }

  String? get _errorNombre =>
      _intento ? ReglasUsuario.problemaNombre(_nombre.text) : null;

  String? _errorUsuario(List<Usuario> otros) => _nuevo && _intento
      ? ReglasUsuario.problemaUsuario(_usuario.text, otros)
      : null;

  String? get _errorClave =>
      _nuevo && _intento ? Clave.problema(_clave.text) : null;

  Future<void> _guardar() async {
    final estado = context.read<EstadoCaja>();
    setState(() {
      _intento = true;
      _error = null;
    });
    if (_errorNombre != null ||
        _errorUsuario(estado.usuarios) != null ||
        _errorClave != null) {
      return;
    }
    setState(() => _guardando = true);
    try {
      final anterior = widget.usuario;
      if (anterior == null) {
        final u = await estado.crearUsuario(
          nombre: _nombre.text,
          usuario: _usuario.text,
          clave: _clave.text,
          rol: _rol,
          ventana: _ventana,
        );
        widget.onListo(
          'Listo: ${u.nombre} entra con «${u.usuario}» y la contraseña que '
          'le pusiste.',
        );
      } else {
        final u = await estado.cambiarUsuario(
          anterior.id,
          nombre: _nombre.text,
          rol: _rol,
          ventana: _ventana,
          activo: _activo,
        );
        widget.onListo('Listo: se guardaron los cambios de ${u.nombre}.');
      }
    } on ArgumentError catch (e) {
      if (mounted) {
        setState(() {
          _guardando = false;
          _error = '${e.message}';
        });
      }
    }
  }

  Future<void> _ponerClaveNueva(Usuario u) async {
    final clave = await _NuevaClaveDialogo.abrir(context, nombre: u.nombre);
    if (clave == null || !mounted) return;
    try {
      await context.read<EstadoCaja>().restablecerClave(u.id, clave);
      if (mounted) {
        setState(() {
          _error = null;
          _claveVista = null;
          _avisoClave = null;
          _nota =
              'Listo: ${u.nombre} entra desde ahora con la contraseña '
              'nueva.';
        });
      }
    } on ArgumentError catch (e) {
      if (mounted) setState(() => _error = '${e.message}');
    }
  }

  /// La contraseña que le puso quien entró, después de confirmar la suya.
  /// Leerla busca al usuario de nuevo: si le pusieron otra mientras tanto,
  /// sale la nueva.
  Future<void> _verClave(Usuario u) async {
    final estado = context.read<EstadoCaja>();
    final actual = estado.usuarios.firstWhere(
      (x) => x.id == u.id,
      orElse: () => u,
    );
    final motivo = estado.porQueNoSeVe(actual);
    if (motivo != null) {
      setState(() {
        _nota = null;
        _avisoClave = motivo;
      });
      return;
    }
    if (!estado.identidadConfirmada &&
        !await ConfirmarIdentidad.abrir(context)) {
      return;
    }
    if (!mounted) return;
    final clave = estado.claveDe(actual);
    setState(() {
      _nota = null;
      _claveVista = clave;
      // Sólo llega acá quien la puso (lo filtra porQueNoSeVe): si no se
      // lee, es que a él le pusieron otra contraseña después.
      _avisoClave = clave == null
          ? 'No se pudo leer: tu contraseña cambió después de que la '
                'pusiste. Si hace falta, ponle una nueva.'
          : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final estado = context.watch<EstadoCaja>();
    final u = widget.usuario;
    final esSesion = u != null && u.id == estado.sesion?.id;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Cabeza(
          titulo: u == null ? 'Nuevo usuario' : u.nombre,
          detalle: u == null
              ? 'Le das un usuario y una contraseña para entrar'
              : '${u.usuario} · desde el ${Formato.fechaCorta(u.creadoEn)}',
          onVolver: widget.onVolver,
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _nombre,
                  autofocus: u == null,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    labelText: 'Nombre',
                    helperText: 'Así se le saluda y así firma las actas',
                    errorText: _errorNombre,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 14),
                if (u == null) ...[
                  TextField(
                    controller: _usuario,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      labelText: 'Usuario para entrar',
                      helperText: 'Sin espacios ni tildes: rosa, rosa.q, caja2',
                      errorText: _errorUsuario(estado.usuarios),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 14),
                  CampoClave(
                    controller: _clave,
                    etiqueta: 'Contraseña',
                    ayuda:
                        'La pones tú y se la das. Nadie cambia la suya: si '
                        'la olvida, le pones otra.',
                    error: _errorClave,
                    onChanged: (_) => setState(() {}),
                  ),
                ] else
                  _Dato(
                    etiqueta: 'Usuario para entrar',
                    valor: u.usuario,
                    nota: 'No cambia: lo que registra queda a su nombre.',
                  ),
                const SizedBox(height: 20),
                const _Etiqueta('¿Qué hace?'),
                for (final r in Rol.values)
                  _OpcionRol(
                    rol: r,
                    elegido: _rol == r,
                    // Uno mismo no se baja de administrador.
                    onTap: esSesion && r != Rol.administrador
                        ? null
                        : () => setState(() => _rol = r),
                  ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: _rol != Rol.cajero
                      ? const SizedBox(width: double.infinity)
                      : Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const _Etiqueta('¿Hasta dónde ve atrás?'),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  for (final v in VentanaCajero.values)
                                    ChoiceChip(
                                      label: Text(v.etiqueta),
                                      selected: _ventana == v,
                                      onSelected: (_) =>
                                          setState(() => _ventana = v),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'Ve sólo lo que registró y no ve los '
                                'bancos. Lo más antiguo sólo lo ve el '
                                'administrador.',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  height: 1.4,
                                  color: Tokens.texto2,
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
                if (u != null) ...[
                  const SizedBox(height: 14),
                  const Divider(height: 1),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Puede entrar'),
                    subtitle: Text(
                      esSesion
                          ? 'Eres tú: no puedes desactivarte.'
                          : 'Si lo apagas ya no entra, pero lo que registró '
                                'sigue a su nombre.',
                      style: const TextStyle(fontSize: 12.5),
                    ),
                    value: _activo,
                    onChanged: esSesion
                        ? null
                        : (v) => setState(() => _activo = v),
                  ),
                  const SizedBox(height: 4),
                  if (esSesion)
                    const Text(
                      'Tu contraseña no la cambias tú. Si la olvidas, pídele '
                      'a quien te la dio que te ponga una nueva.',
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.4,
                        color: Tokens.texto2,
                      ),
                    )
                  else ...[
                    if (_claveVista != null) ...[
                      _Dato(
                        etiqueta: 'Contraseña',
                        valor: _claveVista!,
                        nota: 'Sólo tú la ves; se oculta al cerrar.',
                        seleccionable: true,
                      ),
                      const SizedBox(height: 10),
                    ],
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (estado.sesion != null)
                          OutlinedButton.icon(
                            onPressed: _claveVista != null
                                ? () => setState(() => _claveVista = null)
                                : () => _verClave(u),
                            icon: Icon(
                              _claveVista != null
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined,
                              size: 18,
                            ),
                            label: Text(
                              _claveVista != null
                                  ? 'Ocultar contraseña'
                                  : 'Ver contraseña',
                            ),
                          ),
                        OutlinedButton.icon(
                          onPressed: () => _ponerClaveNueva(u),
                          icon: const Icon(Icons.key_outlined, size: 18),
                          label: const Text('Ponerle una contraseña nueva'),
                        ),
                      ],
                    ),
                    if (_avisoClave != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        _avisoClave!,
                        style: const TextStyle(
                          fontSize: 12.5,
                          height: 1.4,
                          color: Tokens.marcaOscura,
                        ),
                      ),
                    ],
                  ],
                  if (_nota != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _nota!,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: Tokens.entro,
                      ),
                    ),
                  ],
                ],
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
              ],
            ),
          ),
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: _guardando ? null : widget.onVolver,
                child: const Text('Cancelar'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _guardando ? null : _guardar,
                child: Text(u == null ? 'Crear usuario' : 'Guardar cambios'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Etiqueta extends StatelessWidget {
  const _Etiqueta(this.texto);

  final String texto;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        texto,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: Tokens.texto,
        ),
      ),
    );
  }
}

class _Dato extends StatelessWidget {
  const _Dato({
    required this.etiqueta,
    required this.valor,
    this.nota,
    this.seleccionable = false,
  });

  final String etiqueta;
  final String valor;
  final String? nota;

  /// Que se pueda copiar, para mandarlo por mensaje.
  final bool seleccionable;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: Tokens.fondo,
        borderRadius: BorderRadius.circular(Tokens.radio),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            etiqueta,
            style: const TextStyle(fontSize: 12, color: Tokens.texto2),
          ),
          const SizedBox(height: 2),
          if (seleccionable)
            SelectableText(valor, style: _estiloValor)
          else
            Text(valor, style: _estiloValor),
          if (nota != null) ...[
            const SizedBox(height: 2),
            Text(
              nota!,
              style: const TextStyle(fontSize: 12, color: Tokens.texto2),
            ),
          ],
        ],
      ),
    );
  }
}

const _estiloValor = TextStyle(
  fontSize: 15,
  fontWeight: FontWeight.w700,
  color: Tokens.texto,
);

/// Un rol para elegir: su ícono, su nombre y qué puede hacer.
class _OpcionRol extends StatelessWidget {
  const _OpcionRol({
    required this.rol,
    required this.elegido,
    required this.onTap,
  });

  final Rol rol;
  final bool elegido;

  /// Null: no se puede elegir.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = _color(rol);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: elegido ? _suave(rol) : Tokens.superficie,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Tokens.radio),
          side: BorderSide(
            color: elegido ? color : Tokens.borde,
            width: elegido ? 1.6 : 1,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(Tokens.radio),
          child: Opacity(
            opacity: onTap == null && !elegido ? 0.5 : 1,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: elegido ? color : Tokens.fondo,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      _icono(rol),
                      size: 19,
                      color: elegido ? Colors.white : Tokens.texto2,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          rol.etiqueta,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            color: Tokens.texto,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          rol.descripcion,
                          style: const TextStyle(
                            fontSize: 12.5,
                            height: 1.35,
                            color: Tokens.texto2,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    elegido
                        ? Icons.radio_button_checked_rounded
                        : Icons.radio_button_off_rounded,
                    color: elegido ? color : Tokens.bordeFuerte,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// La contraseña nueva que el administrador le pone a quien olvidó la suya.
/// Desde ya es la suya: nadie la cambia al entrar.
class _NuevaClaveDialogo extends StatefulWidget {
  const _NuevaClaveDialogo({required this.nombre});

  final String nombre;

  static Future<String?> abrir(
    BuildContext context, {
    required String nombre,
  }) => showDialog<String>(
    context: context,
    barrierColor: Tokens.cromo.withValues(alpha: 0.40),
    builder: (_) => _NuevaClaveDialogo(nombre: nombre),
  );

  @override
  State<_NuevaClaveDialogo> createState() => _NuevaClaveDialogoState();
}

class _NuevaClaveDialogoState extends State<_NuevaClaveDialogo> {
  final _clave = TextEditingController();
  bool _intento = false;

  @override
  void dispose() {
    _clave.dispose();
    super.dispose();
  }

  void _guardar() {
    setState(() => _intento = true);
    if (Clave.problema(_clave.text) == null) {
      Navigator.of(context).pop(_clave.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Contraseña nueva'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Para ${widget.nombre}. Se la das tú: desde ahora entra con '
              'esta.',
              style: const TextStyle(
                fontSize: 13,
                height: 1.4,
                color: Tokens.texto2,
              ),
            ),
            const SizedBox(height: 14),
            CampoClave(
              controller: _clave,
              etiqueta: 'Contraseña nueva',
              autofocus: true,
              error: _intento ? Clave.problema(_clave.text) : null,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _guardar(),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(onPressed: _guardar, child: const Text('Guardar')),
      ],
    );
  }
}
