import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/formato.dart';
import '../core/saludo.dart';
import '../core/tema.dart';
import '../dominio/boleta.dart';
import '../dominio/enums.dart';
import '../dominio/negocio.dart';
import '../dominio/usuario.dart';
import '../estado/estado_caja.dart';
import 'arqueo/arqueo_pagina.dart';
import 'atender/atender_pagina.dart';
import 'dashboard/dashboard_pagina.dart';
import 'formatos/formatos_pagina.dart';
import 'historial/acciones_movimiento.dart';
import 'historial/historial_pagina.dart';
import 'libro_diario/libro_diario_pagina.dart';
import 'mayor/mayor_pagina.dart';
import 'registro/registro_hoja.dart';
import 'reportes/reportes_pagina.dart';
import 'shell/barra_lateral.dart';
import 'shell/encabezado.dart';
import 'negocio/negocio_pagina.dart';
import 'shell/secciones.dart';
import 'inventario/inventario_ventana.dart';
import 'usuarios/clave_dialogo.dart';
import 'usuarios/usuarios_ventana.dart';

/// Ancho a partir del cual se usa la disposición de escritorio.
const _anchoEscritorio = 900.0;

/// El armazón de la app: las secciones del §3 y los dos botones de registro.
///
/// En la computadora: barra lateral oscura y los botones "Entró" / "Salió" en
/// el encabezado. En el celular: el menú de secciones sale por la derecha
/// desde el botón del encabezado, y los botones flotan abajo. Las dos
/// cumplen lo mismo del §4.1 —dos botones directos, siempre a la vista—, cada
/// una donde queda natural en su plataforma.
///
/// Lo que se ofrece depende del rol: el administrador ve todo; el cajero, su
/// caja y lo que registró; el almacenero entra directo al inventario.
class Inicio extends StatefulWidget {
  const Inicio({
    super.key,
    this.usuario = '',
    this.sesion,
    required this.onSalir,
  });

  /// El nombre de quien entró, cuando no es un usuario de la app (las
  /// pruebas): entra como administrador.
  final String usuario;

  /// La cuenta de quien entró, con su rol.
  final Usuario? sesion;

  final VoidCallback onSalir;

  @override
  State<Inicio> createState() => _InicioState();
}

class _InicioState extends State<Inicio> {
  /// Empieza en la primera sección que ve quien entró.
  late int _seccion;

  /// Cómo se llama quien entró: para saludarlo.
  String get _nombre => widget.sesion?.nombre ?? widget.usuario;

  /// Con qué firma lo que registra: su usuario, que no cambia.
  String get _firma => widget.sesion?.usuario ?? widget.usuario;

  /// La barra lateral plegada a sólo íconos. Se recuerda mientras la app
  /// está abierta: quien la plegó para ganar espacio no quiere que vuelva a
  /// abrirse cada vez que cambia de sección.
  bool _barraPlegada = false;

  void _alternarBarra() => setState(() => _barraPlegada = !_barraPlegada);

  /// El armazón del celular, para abrir y cerrar el menú de la derecha.
  final _armazon = GlobalKey<ScaffoldState>();

  /// La página ya bajó un poco: el encabezado muestra su línea de abajo.
  bool _desplazado = false;

  void _irA(int seccion) => setState(() {
    _seccion = seccion;
    _desplazado = false;
  });

  void _abrirInventario() => InventarioVentana.abrir(context);

  /// El mostrador: se tocan los productos y se cobra. Si hay que abrir la
  /// caja para cobrar en efectivo, se cierra «Atender» y se va al arqueo.
  void _atender() =>
      AtenderPagina.abrir(context, onAbrirCaja: () => _irA(Seccion.iArqueo));

  void _abrirInventarioDesdeMenu() {
    _armazon.currentState?.closeEndDrawer();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _abrirInventario();
    });
  }

  /// Escucha sólo el desplazamiento vertical de la página misma (profundidad
  /// cero): las tablas que se deslizan de costado no cuentan.
  bool _alDesplazar(ScrollNotification aviso) {
    if (aviso.depth != 0 || aviso.metrics.axis != Axis.vertical) return false;
    final bajo = aviso.metrics.pixels > 4;
    if (bajo != _desplazado) setState(() => _desplazado = bajo);
    return false;
  }

  @override
  void initState() {
    super.initState();
    final estado = context.read<EstadoCaja>();
    final sesion = widget.sesion;
    if (sesion != null) {
      estado.iniciarSesion(sesion);
    } else {
      estado.usuario = widget.usuario;
    }
    final visibles = Seccion.visiblesPara(estado.permisos);
    _seccion = visibles.isEmpty ? Seccion.iResumen : visibles.first;
    // La primera carga se dispara después del primer frame para que la
    // pantalla aparezca con su esqueleto en vez de quedarse en blanco.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<EstadoCaja>().cargar();
    });
  }

  Widget get _pagina => switch (_seccion) {
    Seccion.iResumen => DashboardPagina(
      onIrA: (i) => setState(() => _seccion = i),
    ),
    Seccion.iArqueo => ArqueoPagina(usuario: _firma),
    Seccion.iCajaYBancos => const MayorPagina(),
    Seccion.iHistorial => const HistorialPagina(),
    Seccion.iReportes => const ReportesPagina(),
    Seccion.iLibroDiario => const LibroDiarioPagina(),
    _ => const FormatosPagina(),
  };

  /// El Resumen no se titula "Resumen": saluda. Es lo primero que se ve al
  /// entrar y es donde más se nota que la app habla con alguien. El cajero
  /// entra al arqueo, y es ahí donde se le saluda.
  (String, String) get _textosEncabezado {
    final seccion = Seccion.todas[_seccion];
    final permisos = context.read<EstadoCaja>().permisos;
    if (_seccion == Seccion.iArqueo && !permisos.veLibros) {
      return (
        '${Saludo.porHora()}, $_nombre',
        'Abre tu caja, atiende y ciérrala contando',
      );
    }
    if (_seccion != Seccion.iResumen) return (seccion.etiqueta, seccion.bajada);

    final mes = Formato.mes(DateTime.now());
    return ('${Saludo.porHora()}, $_nombre', 'Así va tu caja en $mes');
  }

  /// Lo que va en el menú del usuario, según lo que puede hacer.
  VoidCallback? _datosDelNegocio(Permisos p) =>
      p.editaNegocio ? () => NegocioPagina.abrir(context) : null;

  VoidCallback? _usuarios(Permisos p) =>
      p.administraUsuarios ? () => UsuariosVentana.abrir(context) : null;

  VoidCallback? get _cambiarClave =>
      widget.sesion == null ? null : () => ClaveDialogo.abrir(context);

  Future<void> _registrar(Tipo tipo) async {
    final mensajero = ScaffoldMessenger.of(context);
    final guardado = await RegistroHoja.abrir(
      context,
      tipo,
      onAbrirCaja: () => _irA(Seccion.iArqueo),
    );
    if (guardado == null) return;

    // En el celular, un golpecito: confirma que se guardó sin tener que mirar.
    HapticFeedback.mediumImpact();

    // Feedback visible en cada acción (§5): se confirma y se ofrece ir a verlo.
    mensajero
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(
                Icons.check_circle_rounded,
                color: tipo == Tipo.entro ? Tokens.entroVivo : Tokens.salioVivo,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  [
                    tipo == Tipo.entro
                        ? 'Listo, la entrada quedó anotada'
                        : 'Listo, la salida quedó anotada',
                    if (guardado.numeroBoleta != null)
                      () {
                        final b = Boleta(
                          negocio: Negocio.vacio,
                          movimiento: guardado,
                        );
                        return '${b.nombre} ${b.numero}';
                      }(),
                    if (guardado.numeroRecibo != null)
                      'Recibo N° ${guardado.numeroRecibo.toString().padLeft(6, '0')}',
                  ].join('  ·  '),
                ),
              ),
            ],
          ),
          // "Ver" abre sus papeles si tiene alguno; si no, el historial.
          action: SnackBarAction(
            label: 'Ver',
            onPressed: () =>
                guardado.numeroBoleta != null || guardado.numeroRecibo != null
                ? AccionesMovimiento.abrir(context, guardado)
                : _irA(Seccion.iHistorial),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final estado = context.watch<EstadoCaja>();
    if (estado.error != null && !estado.cargando) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline, size: 40),
                const SizedBox(height: 16),
                Text(estado.error!, textAlign: TextAlign.center),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: estado.cargar,
                  child: const Text('Reintentar'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final permisos = estado.permisos;

    // El almacenero no toca la caja: su pantalla es el inventario, con su
    // menú de usuario en lugar del botón para volver a Mi Caja.
    if (!permisos.usaCaja) {
      return Scaffold(
        backgroundColor: Tokens.superficie,
        body: SafeArea(
          bottom: false,
          child: InventarioVentana(
            alFinal: MenuUsuario(
              nombre: _nombre,
              rol: widget.sesion?.rol.etiqueta,
              onSalir: widget.onSalir,
              onCambiarClave: _cambiarClave,
              compacto: MediaQuery.sizeOf(context).width < 720,
            ),
          ),
        ),
      );
    }

    final secciones = Seccion.visiblesPara(permisos);
    final esEscritorio = MediaQuery.sizeOf(context).width >= _anchoEscritorio;
    final (titulo, bajada) = _textosEncabezado;
    final onInventario = permisos.veInventario ? _abrirInventario : null;

    // Al cambiar de sección la página entra con un fundido corto. Sin esto el
    // cambio es un salto seco, y es de las cosas que hacen sentir fría a una
    // interfaz aunque nadie sepa decir por qué.
    final pagina = AnimatedSwitcher(
      duration: const Duration(milliseconds: 240),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (hijo, animacion) => FadeTransition(
        opacity: animacion,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, 0.012),
            end: Offset.zero,
          ).animate(animacion),
          child: hijo,
        ),
      ),
      child: KeyedSubtree(
        key: ValueKey(_seccion),
        child: NotificationListener<ScrollNotification>(
          onNotification: _alDesplazar,
          child: _pagina,
        ),
      ),
    );

    if (esEscritorio) {
      final anchoBarra = _barraPlegada
          ? BarraLateral.anchoPlegada
          : BarraLateral.ancho;
      // Poco lugar para el encabezado: ventana chica o texto de Windows
      // agrandado. Con Atender, Entró, Salió e Inventario el saludo necesita
      // unos 1100 px para no cortarse; con menos, los botones y el usuario
      // se compactan (una pantalla de 1280 con la barra abierta, por ej.).
      final estrecho = MediaQuery.sizeOf(context).width - anchoBarra < 1100;

      // Ctrl+B pliega y despliega la barra, como en los editores: quien la
      // usa seguido no tiene que ir a buscar el botón con el mouse.
      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyB, control: true):
              _alternarBarra,
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(
            body: Stack(
              children: [
                Row(
                  children: [
                    BarraLateral(
                      seleccionada: _seccion,
                      onSeleccionar: _irA,
                      resumen: estado.resumen,
                      plegada: _barraPlegada,
                      secciones: secciones,
                      conEstadoDelMes: permisos.veLibros,
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          Encabezado(
                            titulo: titulo,
                            bajada: bajada,
                            usuario: _nombre,
                            rol: widget.sesion?.rol.etiqueta,
                            onSalir: widget.onSalir,
                            onPerfil: _datosDelNegocio(permisos),
                            onUsuarios: _usuarios(permisos),
                            onCambiarClave: _cambiarClave,
                            onInventario: onInventario,
                            alertasInventario: estado.avisosInventario,
                            estrecho: estrecho,
                            elevado: _desplazado,
                            acciones: [
                              _BotonRegistro.atender(
                                compacto: estrecho,
                                onPressed: _atender,
                              ),
                              const SizedBox(width: 10),
                              _BotonRegistro(
                                tipo: Tipo.entro,
                                compacto: estrecho,
                                onPressed: () => _registrar(Tipo.entro),
                              ),
                              const SizedBox(width: 10),
                              _BotonRegistro(
                                tipo: Tipo.salio,
                                compacto: estrecho,
                                onPressed: () => _registrar(Tipo.salio),
                              ),
                            ],
                          ),
                          Expanded(child: pagina),
                        ],
                      ),
                    ),
                  ],
                ),
                // El botón va montado sobre el borde de la barra y se mueve
                // con ella: siempre queda en el mismo lugar respecto del menú.
                AnimatedPositioned(
                  duration: BarraLateral.duracion,
                  curve: BarraLateral.curva,
                  left: anchoBarra - BotonPlegar.tamano / 2,
                  top: 40,
                  child: BotonPlegar(
                    plegada: _barraPlegada,
                    onTap: _alternarBarra,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      key: _armazon,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Encabezado(
              titulo: titulo,
              bajada: bajada,
              usuario: _nombre,
              rol: widget.sesion?.rol.etiqueta,
              onSalir: widget.onSalir,
              onPerfil: _datosDelNegocio(permisos),
              onUsuarios: _usuarios(permisos),
              onCambiarClave: _cambiarClave,
              compacto: true,
              onInventario: onInventario,
              alertasInventario: estado.avisosInventario,
              alFinal: _BotonMenu(
                onTap: () => _armazon.currentState?.openEndDrawer(),
              ),
            ),
            const Divider(height: 1),
            Expanded(child: pagina),
          ],
        ),
      ),
      // Las secciones salen por la derecha, del lado del pulgar. Con siete
      // secciones, una barra abajo quedaría apretada y con nombres cortados.
      endDrawer: Drawer(
        width: BarraLateral.anchoMenu,
        clipBehavior: Clip.antiAlias,
        backgroundColor: Tokens.cromo,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.horizontal(left: Radius.circular(24)),
        ),
        child: BarraLateral(
          seleccionada: _seccion,
          resumen: estado.resumen,
          enMenu: true,
          secciones: secciones,
          conEstadoDelMes: permisos.veLibros,
          onInventario: permisos.veInventario
              ? _abrirInventarioDesdeMenu
              : null,
          alertasInventario: estado.avisosInventario,
          onSeleccionar: (i) {
            _armazon.currentState?.closeEndDrawer();
            _irA(i);
          },
        ),
      ),
      floatingActionButton: _BotonesFlotantes(
        onRegistrar: _registrar,
        onAtender: _atender,
      ),
    );
  }
}

/// El botón del menú en el celular: abre las secciones por la derecha.
class _BotonMenu extends StatelessWidget {
  const _BotonMenu({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: IconButton(
        tooltip: 'Secciones',
        onPressed: onTap,
        style: IconButton.styleFrom(
          backgroundColor: Tokens.cromo,
          foregroundColor: Colors.white,
          fixedSize: const Size(42, 42),
        ),
        icon: const Icon(Icons.menu_rounded, size: 22),
      ),
    );
  }
}

/// Botón de registro para el encabezado de escritorio: Entró, Salió y,
/// antes que ellos, «Atender», que es lo que más se usa en una tienda.
class _BotonRegistro extends StatelessWidget {
  const _BotonRegistro({
    required Tipo this.tipo,
    required this.onPressed,
    this.compacto = false,
  });

  const _BotonRegistro.atender({required this.onPressed, this.compacto = false})
    : tipo = null;

  /// Null en «Atender».
  final Tipo? tipo;
  final VoidCallback onPressed;
  final bool compacto;

  @override
  Widget build(BuildContext context) {
    final tipo = this.tipo;
    final color = switch (tipo) {
      null => Tokens.marca,
      Tipo.entro => Tokens.entro,
      Tipo.salio => Tokens.salio,
    };

    return FilledButton.icon(
      onPressed: onPressed,
      style:
          FilledButton.styleFrom(
            backgroundColor: color,
            foregroundColor: Colors.white,
            minimumSize: compacto ? const Size(96, 46) : const Size(116, 50),
            padding: EdgeInsets.symmetric(horizontal: compacto ? 16 : 24),
            elevation: 0,
            textStyle: const TextStyle(
              fontFamily: Tokens.tipografia,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ).copyWith(
            // Un brillo del mismo color al pasar el mouse: el botón se enciende
            // en vez de sólo oscurecerse.
            elevation: WidgetStateProperty.resolveWith(
              (e) => e.contains(WidgetState.hovered) ? 6 : 0,
            ),
            shadowColor: WidgetStatePropertyAll(color.withValues(alpha: 0.45)),
          ),
      icon: Icon(switch (tipo) {
        null => Icons.point_of_sale_rounded,
        Tipo.entro => Icons.arrow_upward_rounded,
        Tipo.salio => Icons.arrow_downward_rounded,
      }, size: 19),
      label: Text(tipo?.etiqueta ?? 'Atender'),
    );
  }
}

/// Los botones flotantes del celular.
///
/// Entró y Salió van juntos: el usuario dice de entrada si entró o salió
/// plata (§4.1). Debajo, a mano del pulgar y del ancho de los dos, «Atender»,
/// que es lo que más se usa en el mostrador.
class _BotonesFlotantes extends StatelessWidget {
  const _BotonesFlotantes({required this.onRegistrar, required this.onAtender});

  final Future<void> Function(Tipo) onRegistrar;
  final VoidCallback onAtender;

  @override
  Widget build(BuildContext context) {
    return IntrinsicWidth(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: FloatingActionButton.extended(
                  heroTag: 'salio',
                  onPressed: () => onRegistrar(Tipo.salio),
                  backgroundColor: Tokens.salio,
                  foregroundColor: Colors.white,
                  icon: const Icon(Icons.arrow_downward_rounded),
                  label: const Text('Salió'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FloatingActionButton.extended(
                  heroTag: 'entro',
                  onPressed: () => onRegistrar(Tipo.entro),
                  backgroundColor: Tokens.entro,
                  foregroundColor: Colors.white,
                  icon: const Icon(Icons.arrow_upward_rounded),
                  label: const Text('Entró'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          FloatingActionButton.extended(
            heroTag: 'atender',
            onPressed: onAtender,
            backgroundColor: Tokens.marca,
            foregroundColor: Colors.white,
            icon: const Icon(Icons.point_of_sale_rounded),
            label: const Text('Atender'),
          ),
        ],
      ),
    );
  }
}
