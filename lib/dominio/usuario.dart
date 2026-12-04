import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'categoria.dart';
import 'enums.dart';
import 'movimiento.dart';

/// Lo que hace cada persona que entra a la app.
///
/// Decidido por Wilmer el 2026-12-03: el administrador crea los usuarios y
/// es el único que anula o corrige una venta; el cajero paga gastos chicos
/// en efectivo; el almacenero ve los costos del inventario pero no toca la
/// caja ni cambia precios. Nadie cambia su propia contraseña: la pone quien
/// crea al usuario, y el administrador puede ver las que puso.
enum Rol {
  administrador(
    'Administrador',
    'Ve y hace todo: crea usuarios, pone precios, anula ventas y mira los '
        'libros.',
  ),
  cajero(
    'Cajero',
    'Atiende y cobra, abre y cierra la caja y paga gastos chicos en '
        'efectivo. Ve sólo lo que registró, por los días que le des.',
  ),
  almacenero(
    'Almacenero',
    'Ve los productos con sus costos, hace el conteo y registra mermas y '
        'devoluciones. No toca la caja ni los precios.',
  );

  const Rol(this.etiqueta, this.descripcion);

  final String etiqueta;

  /// Qué puede hacer, en una frase, para elegirlo al crear el usuario.
  final String descripcion;

  /// Un texto que no se reconoce queda como cajero: es el rol que menos ve
  /// de la plata y nunca anula nada.
  static Rol desdeTexto(String? texto) {
    for (final r in values) {
      if (r.name == texto) return r;
    }
    return cajero;
  }
}

/// Hasta dónde mira atrás un cajero. Es relativa y no con fechas fijas:
/// «solo hoy» de hoy es otro día mañana. Lo más antiguo sólo lo ve el
/// administrador.
enum VentanaCajero {
  hoy('Solo hoy'),
  semana('Últimos 7 días'),
  mes('Mes actual');

  const VentanaCajero(this.etiqueta);

  final String etiqueta;

  /// El primer instante que se ve, contando desde `ahora`.
  DateTime desde(DateTime ahora) => switch (this) {
    hoy => DateTime(ahora.year, ahora.month, ahora.day),
    semana => DateTime(ahora.year, ahora.month, ahora.day - 6),
    mes => DateTime(ahora.year, ahora.month),
  };

  static VentanaCajero desdeTexto(String? texto) {
    for (final v in values) {
      if (v.name == texto) return v;
    }
    return hoy;
  }
}

/// Una persona que entra a la app.
class Usuario {
  const Usuario({
    required this.id,
    required this.usuario,
    required this.nombre,
    required this.rol,
    required this.clave,
    required this.creadoEn,
    this.ventana = VentanaCajero.hoy,
    this.activo = true,
    this.creadoPor,
    this.claveGuardada,
    this.guardadaPor,
  });

  /// La cuenta que trae la app, para entrar la primera vez: «usuario» con
  /// la contraseña «usuario123». Es la misma que se usaba antes de que
  /// hubiera usuarios, así que nadie se queda afuera al actualizar.
  factory Usuario.deFabrica(DateTime creadoEn) => Usuario(
    id: idDeFabrica,
    usuario: usuarioDeFabrica,
    nombre: 'Administrador',
    rol: Rol.administrador,
    clave: Clave.deFabrica,
    creadoEn: creadoEn,
  );

  static const idDeFabrica = 'administrador';
  static const usuarioDeFabrica = 'usuario';

  final String id;

  /// Con qué entra: en minúsculas y sin espacios. No cambia nunca, porque
  /// queda como «registrado por» en lo que anota.
  final String usuario;

  /// Cómo se le saluda y cómo firma.
  final String nombre;

  final Rol rol;

  /// La huella de la contraseña (ver [Clave]); nunca la contraseña.
  final String clave;

  /// Sólo cuenta para el cajero.
  final VentanaCajero ventana;

  /// Desactivado ya no entra, pero lo que registró sigue con su nombre.
  final bool activo;

  final DateTime creadoEn;
  final String? creadoPor;

  /// La contraseña cifrada con la llave del administrador que la puso
  /// (ver [Llavero]), para que él pueda verla. Null si se puso antes de
  /// que la app las guardara, o sin un administrador adentro.
  final String? claveGuardada;

  /// El id del administrador que la puso: sólo él la puede leer.
  final String? guardadaPor;

  Permisos get permisos => Permisos(rol, ventana: ventana, usuario: usuario);

  /// La primera letra del nombre, para su círculo.
  String get inicial {
    final limpio = nombre.trim();
    return limpio.isEmpty ? '?' : limpio[0].toUpperCase();
  }

  Usuario copiarCon({
    String? nombre,
    Rol? rol,
    VentanaCajero? ventana,
    bool? activo,
  }) => Usuario(
    id: id,
    usuario: usuario,
    nombre: nombre ?? this.nombre,
    rol: rol ?? this.rol,
    clave: clave,
    creadoEn: creadoEn,
    ventana: ventana ?? this.ventana,
    activo: activo ?? this.activo,
    creadoPor: creadoPor,
    claveGuardada: claveGuardada,
    guardadaPor: guardadaPor,
  );

  /// La misma persona con otra contraseña: la huella nueva y, si quien la
  /// puso tiene llave, su copia cifrada. Sin copia, la anterior se borra:
  /// era de la contraseña vieja.
  Usuario conClave(String huella, {String? guardada, String? por}) => Usuario(
    id: id,
    usuario: usuario,
    nombre: nombre,
    rol: rol,
    clave: huella,
    creadoEn: creadoEn,
    ventana: ventana,
    activo: activo,
    creadoPor: creadoPor,
    claveGuardada: guardada,
    guardadaPor: guardada == null ? null : por,
  );

  Map<String, Object?> aMapa() => {
    'id': id,
    'usuario': usuario,
    'nombre': nombre,
    'rol': rol.name,
    'clave': clave,
    'ventana': ventana.name,
    'activo': activo ? 1 : 0,
    'creado_en': creadoEn.millisecondsSinceEpoch,
    'creado_por': creadoPor,
    'clave_guardada': claveGuardada,
    'guardada_por': guardadaPor,
  };

  factory Usuario.desdeMapa(Map<String, Object?> m) => Usuario(
    id: m['id']! as String,
    usuario: m['usuario']! as String,
    nombre: m['nombre']! as String,
    rol: Rol.desdeTexto(m['rol'] as String?),
    clave: m['clave']! as String,
    creadoEn: DateTime.fromMillisecondsSinceEpoch(m['creado_en']! as int),
    ventana: VentanaCajero.desdeTexto(m['ventana'] as String?),
    activo: (m['activo'] as int? ?? 1) == 1,
    creadoPor: m['creado_por'] as String?,
    claveGuardada: m['clave_guardada'] as String?,
    guardadaPor: m['guardada_por'] as String?,
  );
}

/// Las reglas para crear y cambiar usuarios. Viven aquí una sola vez para
/// que la app y la demo web digan lo mismo.
class ReglasUsuario {
  ReglasUsuario._();

  static const largoNombre = 40;
  static const largoUsuarioMinimo = 3;
  static const largoUsuarioMaximo = 20;

  static final _formaUsuario = RegExp(r'^[a-z0-9._-]+$');

  /// El usuario como se guarda: sin espacios a los costados y en minúsculas.
  /// El teclado del celular pone mayúscula inicial solo, y eso no debería
  /// dejar a nadie afuera.
  static String normalizar(String usuario) => usuario.trim().toLowerCase();

  static String? problemaNombre(String nombre) {
    final limpio = nombre.trim();
    if (limpio.isEmpty) return 'Escribe el nombre de la persona.';
    if (limpio.length > largoNombre) {
      return 'El nombre puede tener hasta $largoNombre letras.';
    }
    return null;
  }

  static String? problemaUsuario(String usuario, Iterable<Usuario> otros) {
    final limpio = normalizar(usuario);
    if (limpio.length < largoUsuarioMinimo) {
      return 'El usuario necesita al menos $largoUsuarioMinimo letras.';
    }
    if (limpio.length > largoUsuarioMaximo) {
      return 'El usuario puede tener hasta $largoUsuarioMaximo letras.';
    }
    if (!_formaUsuario.hasMatch(limpio)) {
      return 'Usa sólo letras sin tilde, números, punto, guion o guion bajo; '
          'sin espacios.';
    }
    if (otros.any((u) => u.usuario == limpio)) {
      return 'Ya hay alguien con el usuario «$limpio».';
    }
    return null;
  }

  /// Que siempre quede alguien que pueda crear usuarios: si no, nadie
  /// podría volver a entrar como administrador.
  static String? problemaAdministradores(
    Iterable<Usuario> todos,
    Usuario cambiado,
  ) {
    final quedan = todos.any(
      (u) =>
          (u.id == cambiado.id ? cambiado : u).rol == Rol.administrador &&
          (u.id == cambiado.id ? cambiado : u).activo,
    );
    return quedan
        ? null
        : 'Tiene que quedar al menos un administrador que pueda entrar.';
  }
}

/// Para entrar no se guarda la contraseña: se guarda una huella de la que no
/// se puede volver a la contraseña (PBKDF2 con SHA-256 y una sal propia por
/// usuario). Para revisarla se calcula su huella con la misma sal y se
/// compara. La copia que el administrador puede ver va aparte, cifrada con
/// su llave (ver [Llavero]).
class Clave {
  Clave._();

  static const largoMinimo = 6;

  /// Vueltas del cálculo: hacen que probar contraseñas a ciegas sea lento,
  /// sin que entrar tarde más que un instante. Va guardada en cada huella,
  /// así se puede subir después sin dejar afuera a nadie.
  static const iteraciones = 20000;

  /// La huella de «usuario123», la contraseña de la cuenta que trae la app.
  /// Es pública (es la de la demo), así que su sal también puede serlo; al
  /// cambiarla, la nueva lleva una sal al azar.
  static const deFabrica =
      r'pbkdf2-sha256$20000$TWkgQ2FqYSBkZSBmYWJyaWNh$'
      r'hMbyZJWd7Qrm3uYLN7ItABI366Qz9ctGAotsysxOpGs=';

  static String? problema(String clave) {
    if (clave.length < largoMinimo) {
      return 'La contraseña necesita al menos $largoMinimo caracteres.';
    }
    if (clave.trim().isEmpty) {
      return 'La contraseña no puede ser sólo espacios.';
    }
    return null;
  }

  static String huella(String clave, {List<int>? sal, int? vueltas}) {
    final s = sal ?? _azar(16);
    final n = vueltas ?? iteraciones;
    final derivada = pbkdf2(utf8.encode(clave), s, n, 32);
    return 'pbkdf2-sha256\$$n\$${base64.encode(s)}\$${base64.encode(derivada)}';
  }

  /// Las vueltas, la sal y lo calculado de una huella. Null si no se
  /// entiende.
  static ({int vueltas, List<int> sal, List<int> derivada})? partes(
    String huella,
  ) {
    final partes = huella.split(r'$');
    if (partes.length != 4 || partes[0] != 'pbkdf2-sha256') return null;
    final n = int.tryParse(partes[1]);
    if (n == null || n < 1) return null;
    try {
      return (
        vueltas: n,
        sal: base64.decode(partes[2]),
        derivada: base64.decode(partes[3]),
      );
    } on FormatException {
      return null;
    }
  }

  static bool coincide(String clave, String huellaGuardada) {
    final p = partes(huellaGuardada);
    if (p == null) return false;
    final calculada = pbkdf2(
      utf8.encode(clave),
      p.sal,
      p.vueltas,
      p.derivada.length,
    );
    return _mismosBytes(calculada, p.derivada);
  }

  /// PBKDF2 con HMAC-SHA256 (RFC 8018), `largo` bytes.
  static Uint8List pbkdf2(
    List<int> clave,
    List<int> sal,
    int vueltas,
    int largo,
  ) {
    final hmac = Hmac(sha256, clave);
    final salida = BytesBuilder(copy: false);
    for (var bloque = 1; salida.length < largo; bloque++) {
      var u = hmac.convert([
        ...sal,
        (bloque >> 24) & 0xff,
        (bloque >> 16) & 0xff,
        (bloque >> 8) & 0xff,
        bloque & 0xff,
      ]).bytes;
      final t = Uint8List.fromList(u);
      for (var i = 1; i < vueltas; i++) {
        u = hmac.convert(u).bytes;
        for (var k = 0; k < t.length; k++) {
          t[k] ^= u[k];
        }
      }
      salida.add(t);
    }
    return Uint8List.sublistView(salida.takeBytes(), 0, largo);
  }
}

/// Bytes al azar, de los que sirven para sal y para cifrar.
List<int> _azar(int cuantos) {
  final azar = Random.secure();
  return List<int>.generate(cuantos, (_) => azar.nextInt(256));
}

/// Compara todo, aunque la primera diferencia ya diga que no: así no se
/// puede adivinar cuánto acertó alguien por lo que tarda la respuesta.
bool _mismosBytes(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var distintos = 0;
  for (var i = 0; i < a.length; i++) {
    distintos |= a[i] ^ b[i];
  }
  return distintos == 0;
}

/// La llave de un administrador que entró: con ella se guardan las
/// contraseñas que pone.
typedef LlaveAdministrador = ({String id, Uint8List llave});

/// Guarda las contraseñas que pone un administrador de modo que sólo él
/// pueda volver a leerlas (Wilmer, 2026-12-03: el administrador ve las
/// contraseñas que puso, confirmando antes la suya).
///
/// La llave sale de la contraseña del administrador y no se guarda en
/// ninguna parte: quien tenga la base pero no esa contraseña ve sólo letras
/// revueltas. La app la arma al entrar y la olvida al salir. Si a ese
/// administrador le ponen otra contraseña, su llave cambia y lo que guardó
/// con la anterior ya no se lee: a esas personas se les pone una nueva.
///
/// Cifra con HMAC-SHA256 en modo contador y después firma lo cifrado con
/// HMAC-SHA256, cada uno con su propia llave: si alguien cambia un solo
/// byte, no se descifra.
class Llavero {
  Llavero._();

  static const _version = 'v1';
  static const _largoAzar = 16;
  static const _largoFirma = 32;

  /// La llave de un administrador: su contraseña pasada por PBKDF2 con la
  /// sal de su huella y una etiqueta propia. Con la sal sola daría la
  /// huella misma, que está guardada: por eso la etiqueta. Null si la
  /// huella no se entiende.
  static Uint8List? llaveDe(String clave, String huella) {
    final p = Clave.partes(huella);
    if (p == null) return null;
    return Clave.pbkdf2(
      utf8.encode(clave),
      [...utf8.encode('llave:'), ...p.sal],
      p.vueltas,
      32,
    );
  }

  /// "v1$" y, en base64, el azar, lo cifrado y la firma.
  static String cifrar(List<int> llave, String texto) {
    final azar = _azar(_largoAzar);
    final cifrado = _mezclar(llave, azar, utf8.encode(texto));
    final firma = _firma(llave, azar, cifrado);
    return '$_version\$${base64.encode([...azar, ...cifrado, ...firma])}';
  }

  /// Null si no es de esta llave o si alguien lo tocó.
  static String? descifrar(List<int> llave, String guardado) {
    final partes = guardado.split(r'$');
    if (partes.length != 2 || partes[0] != _version) return null;
    final List<int> todo;
    try {
      todo = base64.decode(partes[1]);
    } on FormatException {
      return null;
    }
    if (todo.length < _largoAzar + _largoFirma) return null;
    final azar = todo.sublist(0, _largoAzar);
    final cifrado = todo.sublist(_largoAzar, todo.length - _largoFirma);
    final firma = todo.sublist(todo.length - _largoFirma);
    if (!_mismosBytes(_firma(llave, azar, cifrado), firma)) return null;
    try {
      return utf8.decode(_mezclar(llave, azar, cifrado));
    } on FormatException {
      return null;
    }
  }

  /// Una llave para cada uso, sacada de la del administrador.
  static List<int> _para(List<int> llave, String uso) =>
      Hmac(sha256, llave).convert(utf8.encode(uso)).bytes;

  /// XOR con la secuencia HMAC(llave de cifrar, azar ‖ contador). Cifrar
  /// y descifrar son la misma cuenta.
  static Uint8List _mezclar(List<int> llave, List<int> azar, List<int> datos) {
    final hmac = Hmac(sha256, _para(llave, 'cifrar'));
    final salida = Uint8List.fromList(datos);
    for (var bloque = 0; bloque * 32 < salida.length; bloque++) {
      final flujo = hmac.convert([
        ...azar,
        (bloque >> 24) & 0xff,
        (bloque >> 16) & 0xff,
        (bloque >> 8) & 0xff,
        bloque & 0xff,
      ]).bytes;
      for (var i = 0; i < 32 && bloque * 32 + i < salida.length; i++) {
        salida[bloque * 32 + i] ^= flujo[i];
      }
    }
    return salida;
  }

  static List<int> _firma(List<int> llave, List<int> azar, List<int> cifrado) =>
      Hmac(
        sha256,
        _para(llave, 'firmar'),
      ).convert([...utf8.encode(_version), ...azar, ...cifrado]).bytes;
}

/// Qué puede ver y hacer quien entró. Sin sesión (antes de entrar, o en las
/// pruebas que no la piden) se porta como el administrador.
class Permisos {
  const Permisos(this.rol, {this.ventana = VentanaCajero.hoy, this.usuario});

  static const administrador = Permisos(Rol.administrador);

  final Rol rol;
  final VentanaCajero ventana;

  /// Con qué usuario entró, para saber qué es «lo suyo».
  final String? usuario;

  bool get esAdministrador => rol == Rol.administrador;
  bool get esCajero => rol == Rol.cajero;
  bool get esAlmacenero => rol == Rol.almacenero;

  // --- Mi Caja ---

  /// Atender, Entró, Salió, el arqueo y su historial. El almacenero no
  /// toca la caja: entra directo al inventario.
  bool get usaCaja => !esAlmacenero;

  /// El resumen del mes, Caja y bancos, Reportes, Libro diario y Formatos.
  bool get veLibros => esAdministrador;

  /// Anular, corregir o volver a registrar lo que ya se anotó.
  bool get anula => esAdministrador;
  bool get cambiaFecha => esAdministrador;
  bool get ponePrecio => esAdministrador;
  bool get editaNegocio => esAdministrador;
  bool get administraUsuarios => esAdministrador;
  bool get creaCategorias => esAdministrador;

  /// Contar o corregir el efectivo del negocio, antes de la primera caja.
  bool get cuentaFondo => esAdministrador;

  // --- Inventario ---

  bool get veInventario => !esCajero;

  /// Mermas, devoluciones y conteo.
  bool get ajustaInventario => !esCajero;
  bool get cierraMes => esAdministrador;
  bool get importaProductos => esAdministrador;
  bool get cargaInventarioInicial => esAdministrador;

  /// Las compras de mercadería pagan plata: las registra el administrador.
  bool get registraCompras => esAdministrador;

  /// Las entradas del cajero: sus ventas (por «Atender», no aparecen en
  /// Entró), los cobros de fiado y los adelantos. Lo demás (préstamos,
  /// activos, «Otros» con su cuenta contable) es del administrador.
  static const _entradasDelCajero = {'ventas', 'cobros_fiado', 'anticipos'};

  /// Los gastos chicos del día a día que el cajero paga con la caja: un
  /// flete, el pan, una bolsa de hielo, un recibo de luz. Las compras de
  /// mercadería, los sueldos y lo financiero los registra el administrador.
  static const _salidasDelCajero = {
    'suministros',
    'servicios',
    'luz',
    'agua',
    'internet',
    'telefono',
  };

  /// Si puede registrar con esa categoría.
  bool usaCategoria(Categoria c) {
    if (esAdministrador) return true;
    if (!esCajero) return false;
    return c.tipo == Tipo.entro
        ? _entradasDelCajero.contains(c.id)
        : _salidasDelCajero.contains(c.id);
  }

  /// El cajero cobra como pague el cliente, pero los gastos los paga sólo
  /// en efectivo, con la plata de su caja.
  bool usaMedio(Tipo tipo, MedioPago medio) =>
      esAdministrador || tipo == Tipo.entro || medio == MedioPago.efectivo;

  /// Desde cuándo ve. Null: todo.
  DateTime? desde(DateTime ahora) => esCajero ? ventana.desde(ahora) : null;

  /// Si un movimiento está a su alcance: el administrador ve todo; el
  /// cajero, sólo lo que registró él, dentro de su ventana.
  bool alcanza(Movimiento m, DateTime ahora) {
    if (esAdministrador) return true;
    if (!esCajero) return false;
    return m.registradoPor == usuario &&
        !m.fecha.isBefore(ventana.desde(ahora));
  }

  /// Si una fecha está dentro de lo que ve.
  bool veFecha(DateTime fecha, DateTime ahora) {
    final inicio = desde(ahora);
    return inicio == null || !fecha.isBefore(inicio);
  }
}
