import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../datos/auth/autenticador.dart';
import '../datos/auth/autenticador_usuarios.dart';
import '../estado/estado_caja.dart';
import 'inicio.dart';
import 'login/login_escritorio.dart';
import 'login/login_pagina.dart';
import 'login/panel_personajes.dart';
import 'widgets/fondo_cromo.dart';
import 'login/personajes.dart';
import 'shell/barra_lateral.dart';
import 'usuarios/clave_dialogo.dart';

/// Decide qué se ve al abrir la app: el login o el libro de caja.
///
/// La sesión vive sólo en memoria mientras la app está abierta. Cuando se
/// conecte Firebase Auth, acá se preguntará si ya hay sesión guardada y se
/// cambiará el autenticador; lo de abajo no cambia.
class Puerta extends StatefulWidget {
  const Puerta({super.key, this.autenticador});

  /// Sin uno, se entra con los usuarios que crea el administrador.
  final Autenticador? autenticador;

  @override
  State<Puerta> createState() => _PuertaState();
}

class _PuertaState extends State<Puerta> with SingleTickerProviderStateMixin {
  /// Quién está adentro. Null mientras nadie entró.
  EntradaOk? _entrada;

  /// Cambia cada vez que se vuelve al login, para que arranque limpio.
  int _vuelta = 0;

  late final Autenticador _autenticador =
      widget.autenticador ??
      AutenticadorUsuarios(context.read<EstadoCaja>().verificarUsuario);

  /// El paso del login a la app. En escritorio, el panel verde se angosta
  /// hasta quedar del ancho de la barra lateral: es el mismo verde, así que
  /// parece que se transformó y no que una pantalla reemplazó a la otra.
  late final AnimationController _paso = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 620),
  );

  bool _conTransicion = false;

  @override
  void dispose() {
    _paso.dispose();
    super.dispose();
  }

  Future<void> _entrar(EntradaOk entrada) async {
    var cuenta = entrada.cuenta;
    if (cuenta != null) {
      context.read<EstadoCaja>().iniciarSesion(cuenta);
      // La contraseña la puso el administrador: antes de pasar, la persona
      // elige la suya. Si no quiere, vuelve al login.
      if (cuenta.cambiarClave) {
        final elegida = await ClaveDialogo.abrir(context, obligatoria: true);
        if (!mounted) return;
        if (elegida == null) return _salir();
        cuenta = elegida;
      }
    }
    if (!mounted) return;
    final esEscritorio =
        MediaQuery.sizeOf(context).width >= anchoEscritorioLogin;

    setState(() {
      _entrada = EntradaOk(entrada.nombre, cuenta: cuenta);
      _conTransicion = esEscritorio;
    });

    if (esEscritorio) {
      _paso.forward(from: 0).whenComplete(() {
        if (mounted) setState(() => _conTransicion = false);
      });
    }
  }

  void _salir() {
    context.read<EstadoCaja>().cerrarSesion();
    setState(() {
      _entrada = null;
      _vuelta++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final entrada = _entrada;

    if (entrada == null) {
      return LoginPagina(
        key: ValueKey(_vuelta),
        autenticador: _autenticador,
        onEntrar: _entrar,
      );
    }

    final app = Inicio(
      usuario: entrada.nombre,
      sesion: entrada.cuenta,
      onSalir: _salir,
    );

    if (!_conTransicion) return app;

    return Stack(
      children: [
        // La app ya se está armando debajo: cuando el panel termina de
        // encogerse, sus animaciones de entrada ya corrieron.
        app,
        AnimatedBuilder(
          animation: _paso,
          builder: (context, _) => _PanelQueSeEncoge(avance: _paso.value),
        ),
      ],
    );
  }
}

/// El panel del login mientras se convierte en la barra lateral.
class _PanelQueSeEncoge extends StatelessWidget {
  const _PanelQueSeEncoge({required this.avance});

  final double avance;

  @override
  Widget build(BuildContext context) {
    final t = Curves.easeInOutCubic.transform(avance);
    final ancho = MediaQuery.sizeOf(context).width;

    // Los personajes y la marca se van antes que el panel: primero se vacía,
    // después se encoge del todo.
    final opacidadContenido = (1 - avance * 2.2).clamp(0.0, 1.0);

    // Y al final el panel entero se desvanece sobre la barra lateral, que ya
    // está debajo con el mismo fondo: lo único que aparece son sus opciones.
    final opacidadPanel = avance < 0.82
        ? 1.0
        : (1 - (avance - 0.82) / 0.18).clamp(0.0, 1.0);

    return Positioned(
      left: 0,
      top: 0,
      bottom: 0,
      width: _interpolar(anchoPanelLogin(ancho), BarraLateral.ancho, t),
      child: IgnorePointer(
        child: Opacity(
          opacity: opacidadPanel,
          child: ClipRect(
            // El fondo va aparte y siempre opaco: si se desvaneciera junto
            // con el contenido, se vería la app a través del verde.
            child: FondoCromo(
              child: Opacity(
                opacity: opacidadContenido,
                child: const PanelPersonajes(
                  mirada: Offset.zero,
                  ojosCerrados: false,
                  animo: Animo.feliz,
                  frase: '¡Vamos!',
                  conFondo: false,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

double _interpolar(double a, double b, double t) => a + (b - a) * t;
