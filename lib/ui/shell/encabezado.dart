import 'package:flutter/material.dart';

import '../../core/tema.dart';
import '../widgets/aparece.dart';

/// El encabezado de cada página: título grande, una bajada que dice qué hay
/// acá, y a la derecha las acciones y el usuario.
///
/// La bajada importa más de lo que parece. Sin ella, "Caja" es una palabra
/// suelta; con "El dinero físico que tienes en el negocio" ya se entiende sin
/// que nadie lo explique (§1).
class Encabezado extends StatelessWidget {
  const Encabezado({
    super.key,
    required this.titulo,
    required this.bajada,
    required this.usuario,
    required this.onSalir,
    this.rol,
    this.onPerfil,
    this.onUsuarios,
    this.onCambiarClave,
    this.onInventario,
    this.alertasInventario = 0,
    this.acciones = const [],
    this.alFinal,
    this.compacto = false,
    this.estrecho = false,
    this.elevado = false,
  });

  final String titulo;
  final String bajada;
  final String usuario;
  final VoidCallback onSalir;

  /// El rol de quien entró, para el menú. Null si no hay usuarios de la app.
  final String? rol;

  /// Abre los datos del negocio. Null para quien no los cambia.
  final VoidCallback? onPerfil;

  /// Abre los usuarios. Sólo para el administrador.
  final VoidCallback? onUsuarios;

  /// Cambia la propia contraseña. Null si no hay usuarios de la app.
  final VoidCallback? onCambiarClave;

  /// Abre la ventana del inventario; en escritorio aparece junto al menú del negocio.
  final VoidCallback? onInventario;

  /// Cantidad de productos por reponer (sin stock o al 20 % o menos).
  final int alertasInventario;

  /// Botones que van antes del usuario (registrar, sincronizar).
  final List<Widget> acciones;

  /// Lo que va después del usuario, pegado al borde: el botón del menú en
  /// el celular.
  final Widget? alFinal;

  /// En celular: letra más chica y el usuario sólo como inicial.
  final bool compacto;

  /// Escritorio, pero con poco lugar (una ventana chica, o la pantalla con
  /// el texto de Windows al 150%): el título se achica un poco y el usuario
  /// queda sólo con su inicial, para que el título no se corte.
  final bool estrecho;

  /// La página de abajo ya se desplazó: aparece una línea fina y una sombra
  /// apenas visible, para que el contenido no se corte a filo contra el
  /// encabezado. Arriba de todo no hace falta, y sin ella se ve más limpio.
  final bool elevado;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      // En escritorio el encabezado es parte de la página, sobre el mismo
      // blanco cálido: una franja blanca encima partía la pantalla en dos.
      decoration: BoxDecoration(
        color: compacto ? Tokens.superficie : Tokens.fondo,
        border: Border(
          bottom: BorderSide(
            color: elevado && !compacto ? Tokens.borde : Colors.transparent,
          ),
        ),
        boxShadow: elevado && !compacto
            ? const [
                BoxShadow(
                  color: Color(0x0F2A1A0C),
                  blurRadius: 14,
                  offset: Offset(0, 4),
                ),
              ]
            : const [],
      ),
      padding: EdgeInsets.fromLTRB(
        compacto ? 20 : 32,
        compacto ? 14 : 26,
        compacto ? 12 : 28,
        compacto ? 14 : 16,
      ),
      child: Row(
        children: [
          Expanded(
            // La clave hace que el título entre animado cada vez que cambia
            // de sección, en vez de sólo cambiar de texto.
            child: Aparece(
              key: ValueKey(titulo),
              desplazamiento: 6,
              duracion: const Duration(milliseconds: 280),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    titulo,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: compacto ? 20 : (estrecho ? 23 : 28),
                      fontWeight: FontWeight.w800,
                      letterSpacing: compacto ? -0.2 : -0.6,
                      color: Tokens.texto,
                    ),
                  ),
                  SizedBox(height: compacto ? 2 : 4),
                  Text(
                    bajada,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: compacto ? 12.5 : (estrecho ? 13.5 : 15),
                      color: Tokens.texto2,
                    ),
                  ),
                ],
              ),
            ),
          ),
          ...acciones,
          if (onInventario != null) ...[
            SizedBox(width: compacto ? 4 : 10),
            _BotonInventario(
              alertas: alertasInventario,
              onPressed: onInventario!,
              soloIcono: compacto,
              bajo: estrecho,
            ),
          ],
          SizedBox(width: compacto ? 4 : 12),
          MenuUsuario(
            nombre: usuario,
            rol: rol,
            onSalir: onSalir,
            onPerfil: onPerfil,
            onUsuarios: onUsuarios,
            onCambiarClave: onCambiarClave,
            compacto: compacto || estrecho,
          ),
          ?alFinal,
        ],
      ),
    );
  }
}

/// «Inventario» junto a Entró y Salió: ícono, nombre y, si hay productos
/// por reponer, cuántos. En el celular queda sólo el ícono con su número.
class _BotonInventario extends StatelessWidget {
  const _BotonInventario({
    required this.alertas,
    required this.onPressed,
    this.soloIcono = false,
    this.bajo = false,
  });

  final int alertas;
  final VoidCallback onPressed;
  final bool soloIcono;

  /// Del alto de los botones compactos de Entró y Salió.
  final bool bajo;

  String get _cuenta => alertas > 99 ? '99+' : '$alertas';

  @override
  Widget build(BuildContext context) {
    final aviso = alertas == 0
        ? 'Inventario'
        : 'Inventario · $alertas '
              '${alertas == 1 ? 'producto' : 'productos'} por reponer o '
              'sin precio';
    if (soloIcono) {
      return IconButton(
        tooltip: aviso,
        onPressed: onPressed,
        style: IconButton.styleFrom(
          foregroundColor: Tokens.texto,
          backgroundColor: Tokens.superficie,
          side: const BorderSide(color: Tokens.borde),
          fixedSize: const Size(42, 42),
        ),
        icon: Badge(
          isLabelVisible: alertas > 0,
          backgroundColor: Tokens.salio,
          label: Text(_cuenta),
          child: const Icon(Icons.inventory_2_outlined, size: 20),
        ),
      );
    }
    return Tooltip(
      message: aviso,
      child: OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          foregroundColor: Tokens.texto,
          backgroundColor: Tokens.superficie,
          side: const BorderSide(color: Tokens.bordeFuerte),
          minimumSize: Size(0, bajo ? 46 : 50),
          padding: EdgeInsets.fromLTRB(bajo ? 14 : 18, 0, bajo ? 14 : 18, 0),
          textStyle: const TextStyle(
            fontFamily: Tokens.tipografia,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.inventory_2_outlined,
              size: 19,
              color: Tokens.marcaOscura,
            ),
            const SizedBox(width: 8),
            const Text('Inventario'),
            if (alertas > 0) ...[
              const SizedBox(width: 8),
              Container(
                constraints: const BoxConstraints(minWidth: 22),
                height: 22,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: Tokens.salio,
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Text(
                  _cuenta,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// El usuario con su inicial. Al tocarlo se abre un menú con "Cerrar sesión":
/// sin esto, una vez adentro no había forma de salir. Arriba dice quién es y
/// con qué rol; las opciones dependen de lo que ese rol puede hacer.
class MenuUsuario extends StatelessWidget {
  const MenuUsuario({
    super.key,
    required this.nombre,
    required this.onSalir,
    this.rol,
    this.onPerfil,
    this.onUsuarios,
    this.onCambiarClave,
    this.compacto = false,
  });

  final String nombre;
  final String? rol;
  final VoidCallback onSalir;
  final VoidCallback? onPerfil;
  final VoidCallback? onUsuarios;
  final VoidCallback? onCambiarClave;
  final bool compacto;

  @override
  Widget build(BuildContext context) {
    final limpio = nombre.trim();
    final inicial = limpio.isEmpty ? '?' : limpio[0].toUpperCase();
    final rol = this.rol;

    return MenuAnchor(
      alignmentOffset: const Offset(0, 6),
      menuChildren: [
        if (rol != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 18, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  limpio,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: Tokens.texto,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  rol,
                  style: const TextStyle(fontSize: 12, color: Tokens.texto2),
                ),
              ],
            ),
          ),
        if (rol != null) const Divider(height: 8),
        if (onPerfil != null)
          MenuItemButton(
            leadingIcon: const Icon(Icons.storefront_outlined, size: 18),
            onPressed: onPerfil,
            child: const Text('Datos del negocio'),
          ),
        if (onUsuarios != null)
          MenuItemButton(
            leadingIcon: const Icon(Icons.group_outlined, size: 18),
            onPressed: onUsuarios,
            child: const Text('Usuarios'),
          ),
        if (onCambiarClave != null)
          MenuItemButton(
            leadingIcon: const Icon(Icons.key_outlined, size: 18),
            onPressed: onCambiarClave,
            child: const Text('Cambiar mi contraseña'),
          ),
        if (onPerfil != null || onUsuarios != null || onCambiarClave != null)
          const Divider(height: 8),
        MenuItemButton(
          leadingIcon: const Icon(Icons.logout_rounded, size: 18),
          onPressed: onSalir,
          child: const Text('Cerrar sesión'),
        ),
      ],
      builder: (context, menu, _) => InkWell(
        borderRadius: BorderRadius.circular(28),
        onTap: () => menu.isOpen ? menu.close() : menu.open(),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 8, 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: const Color(0xFFECE8E3),
                  shape: BoxShape.circle,
                  border: Border.all(color: Tokens.borde),
                ),
                child: Text(
                  inicial,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: Tokens.texto,
                  ),
                ),
              ),
              if (!compacto) ...[
                const SizedBox(width: 10),
                Text(
                  nombre,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: Tokens.texto,
                  ),
                ),
                const SizedBox(width: 4),
                const Icon(
                  Icons.expand_more_rounded,
                  size: 20,
                  color: Tokens.texto,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
