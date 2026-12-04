/// DDL de la base local.
///
/// Movimientos, negocio, categorías propias, jornadas, fondo, productos, el
/// kardex, las boletas del día y los usuarios. Las bases migradas también
/// conservan los arqueos históricos.
class Esquema {
  /// v1: el libro básico.
  /// v2: la contabilidad del Excel — correlativo, cuenta asociada, IGV,
  ///     documento de la contraparte, N° de transacción bancaria, recibo, y
  ///     la tabla del negocio con los saldos iniciales.
  /// v3: las categorías propias del usuario.
  /// v4: boleta de venta interna, recibo con su tesorero, detalle de
  ///     billetes y vuelto, responsable de caja del negocio, y arqueos.
  /// v5: la caja del día —se abre con un monto y se cierra contando—, que
  ///     reemplaza al arqueo suelto contra el libro.
  /// v6: el efectivo del negocio, contado billete por billete antes de la
  ///     primera caja.
  /// v7: tipos de mercadería y costo de venta; null conserva datos desconocidos.
  /// v8: los datos del voucher del Formato 1.2 —banco del otro, vínculo,
  ///     documento y situación—. `ruta_foto` ya existía y ahora guarda el
  ///     voucher adjunto.
  /// v9: el inventario. Los tipos de mercadería pasan a ser productos, con
  ///     código, unidad, unidad de compra y stock mínimo; la tabla `kardex`
  ///     guarda cada entrada y salida del almacén; el movimiento anota su
  ///     comprobante, si es una exportación, quién lo registró y si se
  ///     anuló; el negocio, su método de valuación; y la tabla `cierres`,
  ///     los meses cerrados.
  /// v10: lo que se especificó con «99 Otros» en el tipo de existencia y en
  ///      la unidad de medida.
  /// v11: el precio de venta pasa a ser el que paga el cliente, con IGV; el
  ///      negocio dice si vende al exterior y qué ganancia se le sugiere; y
  ///      una venta chica puede quedar sin comprobante.
  /// v12: la venta lleva sus servicios junto a los productos; el fiado anota
  ///      de quién es la cuenta; y la tabla `boletas_dia` guarda la boleta
  ///      que resume las ventas sin comprobante de cada día.
  /// v13: los usuarios, con su rol, su ventana de días y la huella de su
  ///      contraseña. Nace con la cuenta de fábrica («usuario»), la misma
  ///      con que se entraba antes, para que nadie se quede afuera.
  /// v14: el logo del negocio, y la contraseña de cada usuario cifrada con
  ///      la llave del administrador que la puso, para que él la vea.
  ///      Nadie cambia ya su propia contraseña: `cambiar_clave` queda sin
  ///      uso en las bases que la tenían.
  static const version = 14;

  static const tablaMovimientos = 'movimientos';
  static const tablaNegocio = 'negocio';
  static const tablaCategorias = 'categorias_propias';
  static const tablaArqueos = 'arqueos';
  static const tablaJornadas = 'jornadas';
  static const tablaFondo = 'fondo';
  static const tablaMercaderias = 'mercaderias';
  static const tablaKardex = 'kardex';
  static const tablaCierres = 'cierres';
  static const tablaBoletasDia = 'boletas_dia';
  static const tablaUsuarios = 'usuarios';

  /// Quienes entran a la app. `usuario` va en minúsculas y no se repite;
  /// `clave` es la huella de la contraseña, nunca la contraseña.
  /// `clave_guardada` es la contraseña cifrada con la llave del
  /// administrador `guardada_por`: sin su contraseña no se lee.
  static const crearUsuarios =
      '''
    CREATE TABLE IF NOT EXISTS $tablaUsuarios (
      id             TEXT    PRIMARY KEY,
      usuario        TEXT    NOT NULL UNIQUE,
      nombre         TEXT    NOT NULL,
      rol            TEXT    NOT NULL,
      clave          TEXT    NOT NULL,
      ventana        TEXT    NOT NULL DEFAULT 'hoy',
      activo         INTEGER NOT NULL DEFAULT 1,
      creado_en      INTEGER NOT NULL,
      creado_por     TEXT,
      clave_guardada TEXT,
      guardada_por   TEXT
    )
  ''';

  /// Las columnas de la v14. Las contraseñas que ya estaban quedan sin
  /// copia: no se pueden ver hasta que el administrador ponga otra.
  static const columnasV14 = <(String, String, String)>[
    (tablaNegocio, 'logo', 'BLOB'),
    (tablaUsuarios, 'clave_guardada', 'TEXT'),
    (tablaUsuarios, 'guardada_por', 'TEXT'),
  ];

  /// Los productos. `codigo` es único por su índice; la columna admite null
  /// sólo porque en la migración se agrega vacía y se llena después.
  static const crearMercaderias =
      '''
    CREATE TABLE $tablaMercaderias (
      id              TEXT    PRIMARY KEY,
      nombre          TEXT    NOT NULL,
      nombre_clave    TEXT    NOT NULL UNIQUE,
      creado_en       INTEGER NOT NULL,
      codigo          TEXT,
      tipo_existencia TEXT    NOT NULL DEFAULT '01',
      unidad          TEXT    NOT NULL DEFAULT '07',
      stock_minimo    INTEGER NOT NULL DEFAULT 0 CHECK (stock_minimo >= 0),
      precio_sugerido INTEGER CHECK (precio_sugerido > 0),
      activo          INTEGER NOT NULL DEFAULT 1,
      unidad_compra   TEXT,
      factor_compra   INTEGER CHECK (factor_compra > 0),
      unidad_factura  TEXT    NOT NULL DEFAULT 'NIU',
      tipo_otro       TEXT    NOT NULL DEFAULT '',
      unidad_otra     TEXT    NOT NULL DEFAULT ''
    )
  ''';

  /// Los meses cerrados: uno por fila. Cerrar un mes deja cerrados también
  /// los anteriores (ver `CierreMes`).
  static const crearCierres =
      '''
    CREATE TABLE IF NOT EXISTS $tablaCierres (
      anio        INTEGER NOT NULL,
      mes         INTEGER NOT NULL CHECK (mes BETWEEN 1 AND 12),
      cerrado_en  INTEGER NOT NULL,
      cerrado_por TEXT    NOT NULL DEFAULT '',
      PRIMARY KEY (anio, mes)
    )
  ''';

  /// La tabla de mercaderías tal como era en la v7 y la v8, congelada: la
  /// migración a la v7 la crea así, y la v9 le agrega lo demás.
  static const crearMercaderiasV7 =
      '''
    CREATE TABLE $tablaMercaderias (
      id TEXT PRIMARY KEY,
      nombre TEXT NOT NULL,
      nombre_clave TEXT NOT NULL UNIQUE,
      creado_en INTEGER NOT NULL
    )
  ''';

  /// Cada entrada o salida del almacén. El costo de las salidas no se
  /// guarda: lo calcula el kardex. Las líneas de una compra o una venta
  /// apuntan a su movimiento y siguen su suerte: si el movimiento se borra o
  /// se anula, dejan de contar.
  static const crearKardex =
      '''
    CREATE TABLE IF NOT EXISTS $tablaKardex (
      id            TEXT    PRIMARY KEY,
      mercaderia_id TEXT    NOT NULL REFERENCES mercaderias(id),
      fecha         INTEGER NOT NULL,
      numero        INTEGER NOT NULL UNIQUE,
      operacion     TEXT    NOT NULL,
      entrada       INTEGER NOT NULL CHECK (entrada IN (0, 1)),
      cantidad      INTEGER NOT NULL CHECK (cantidad > 0),
      costo_total   INTEGER CHECK (costo_total >= 0),
      importe       INTEGER CHECK (importe >= 0),
      movimiento_id TEXT    REFERENCES movimientos(id),
      origen_id     TEXT    REFERENCES kardex(id),
      doc_tipo      TEXT,
      doc_serie     TEXT,
      doc_numero    TEXT,
      cuenta_costo  TEXT,
      glosa         TEXT    NOT NULL DEFAULT '',
      descuento     INTEGER NOT NULL DEFAULT 0 CHECK (descuento >= 0),
      registrado_por TEXT,
      creado_en     INTEGER NOT NULL
    )
  ''';

  /// Los índices de la v9. Van aparte de [indices] porque tocan tablas que
  /// las bases viejas no tienen: una base nueva corre los dos.
  static const indicesV9 = <String>[
    'CREATE UNIQUE INDEX IF NOT EXISTS idx_mercaderia_codigo ON $tablaMercaderias (codigo)',
    'CREATE INDEX IF NOT EXISTS idx_kardex_producto ON $tablaKardex (mercaderia_id, fecha, numero)',
    'CREATE INDEX IF NOT EXISTS idx_kardex_movimiento ON $tablaKardex (movimiento_id)',
    'CREATE INDEX IF NOT EXISTS idx_kardex_origen ON $tablaKardex (origen_id)',
  ];

  /// Las columnas que agrega la v9, como (tabla, columna, definición). Se
  /// agregan sólo si faltan: algunas bases de prueba se arman con la tabla
  /// del negocio ya actual, y SQLite falla si la columna existe.
  static const columnasV9 = <(String, String, String)>[
    (tablaMercaderias, 'codigo', 'TEXT'),
    (tablaMercaderias, 'tipo_existencia', "TEXT NOT NULL DEFAULT '01'"),
    (tablaMercaderias, 'unidad', "TEXT NOT NULL DEFAULT '07'"),
    (
      tablaMercaderias,
      'stock_minimo',
      'INTEGER NOT NULL DEFAULT 0 CHECK (stock_minimo >= 0)',
    ),
    (
      tablaMercaderias,
      'precio_sugerido',
      'INTEGER CHECK (precio_sugerido > 0)',
    ),
    (tablaMercaderias, 'activo', 'INTEGER NOT NULL DEFAULT 1'),
    (tablaMercaderias, 'unidad_compra', 'TEXT'),
    (tablaMercaderias, 'factor_compra', 'INTEGER CHECK (factor_compra > 0)'),
    (tablaMercaderias, 'unidad_factura', "TEXT NOT NULL DEFAULT 'NIU'"),
    (tablaMovimientos, 'doc_tipo', 'TEXT'),
    (tablaMovimientos, 'doc_serie', 'TEXT'),
    (tablaMovimientos, 'doc_numero', 'TEXT'),
    (tablaMovimientos, 'exportacion', 'INTEGER NOT NULL DEFAULT 0'),
    (tablaMovimientos, 'registrado_por', 'TEXT'),
    (tablaMovimientos, 'anulado_en', 'INTEGER'),
    (tablaMovimientos, 'reemplazado_por', 'TEXT'),
    (tablaNegocio, 'metodo_valuacion', "TEXT NOT NULL DEFAULT 'promedio'"),
    (tablaNegocio, 'kardex_desde', 'INTEGER'),
  ];

  /// Las columnas de la v10. Lo ya guardado queda sin especificar: hasta
  /// ahora no se podía elegir el 99.
  static const columnasV10 = <(String, String, String)>[
    (tablaMercaderias, 'tipo_otro', "TEXT NOT NULL DEFAULT ''"),
    (tablaMercaderias, 'unidad_otra', "TEXT NOT NULL DEFAULT ''"),
  ];

  /// Las columnas de la v11. El precio de venta sigue en `precio_sugerido`,
  /// pero desde la v11 lleva el IGV: la migración se lo suma a lo guardado.
  static const columnasV11 = <(String, String, String)>[
    (tablaMovimientos, 'sin_comprobante', 'INTEGER NOT NULL DEFAULT 0'),
    (tablaNegocio, 'vende_exterior', 'INTEGER NOT NULL DEFAULT 0'),
    (tablaNegocio, 'margen_ganancia', 'INTEGER NOT NULL DEFAULT 20'),
  ];

  /// Las columnas de la v12. Lo ya registrado queda sin servicios y sin
  /// cuenta de fiado: hasta ahora no había fiado al cobrar.
  static const columnasV12 = <(String, String, String)>[
    (tablaMovimientos, 'servicios', 'TEXT'),
    (tablaMovimientos, 'cliente_fiado', 'TEXT'),
  ];

  /// La boleta que resume las ventas de hasta S/ 5 sin comprobante de un
  /// día. `movimientos` son los ids de esas ventas, separados por comas. El
  /// número es de la serie B001, la misma de las boletas de cada venta: la
  /// llave única impide que se repita.
  static const crearBoletasDia =
      '''
    CREATE TABLE IF NOT EXISTS $tablaBoletasDia (
      id           TEXT    PRIMARY KEY,
      fecha        INTEGER NOT NULL,
      serie        TEXT    NOT NULL,
      numero       INTEGER NOT NULL CHECK (numero > 0),
      centavos     INTEGER NOT NULL CHECK (centavos > 0),
      igv_centavos INTEGER NOT NULL DEFAULT 0,
      movimientos  TEXT    NOT NULL,
      emitida_en   INTEGER NOT NULL,
      emitida_por  TEXT,
      UNIQUE (serie, numero)
    )
  ''';

  /// Después de las columnas: los tipos de mercadería que ya existían
  /// reciben su código por orden de creación (P001, P002…), y se crean el
  /// kardex, sus índices y la tabla de meses cerrados. Lo registrado antes
  /// no entra al kardex: no tiene cantidades. Los tipos quedan en unidades
  /// (07), que en la factura es NIU.
  static const migracionV9 = <String>[
    '''
    UPDATE $tablaMercaderias SET codigo = printf('P%03d', (
      SELECT COUNT(*) FROM $tablaMercaderias AS previos
      WHERE previos.creado_en < $tablaMercaderias.creado_en
        OR (previos.creado_en = $tablaMercaderias.creado_en
            AND previos.id <= $tablaMercaderias.id)
    ))
    WHERE codigo IS NULL OR codigo = ''
    ''',
    crearKardex,
    crearCierres,
    ...indicesV9,
  ];

  static const migracionV7 = <String>[
    crearMercaderiasV7,
    'ALTER TABLE $tablaMovimientos ADD COLUMN mercaderia_id TEXT REFERENCES mercaderias(id)',
    'ALTER TABLE $tablaMovimientos ADD COLUMN mercaderia_nombre TEXT',
    'ALTER TABLE $tablaMovimientos ADD COLUMN costo_centavos INTEGER CHECK (costo_centavos >= 0)',
    'CREATE INDEX idx_mov_mercaderia ON $tablaMovimientos (mercaderia_id, fecha)',
  ];

  /// De la v7 a la v8: sólo agrega. Lo ya registrado queda como estaba: sin
  /// vínculo es un tercero, y sin documento es una factura en cartera.
  static const migracionV8 = <String>[
    'ALTER TABLE $tablaMovimientos ADD COLUMN banco_tercero TEXT',
    'ALTER TABLE $tablaMovimientos ADD COLUMN vinculo TEXT',
    'ALTER TABLE $tablaMovimientos ADD COLUMN documento_pago TEXT',
    'ALTER TABLE $tablaMovimientos ADD COLUMN situacion TEXT',
  ];

  static const crearMovimientos =
      '''
    CREATE TABLE $tablaMovimientos (
      id                    TEXT    PRIMARY KEY,
      numero                INTEGER NOT NULL DEFAULT 0,
      tipo                  TEXT    NOT NULL,
      centavos              INTEGER NOT NULL,
      categoria_id          TEXT    NOT NULL,
      concepto              TEXT    NOT NULL,
      medio                 TEXT    NOT NULL,
      cuenta                TEXT    NOT NULL,
      fecha                 INTEGER NOT NULL,
      creado_en             INTEGER NOT NULL,
      actualizado_en        INTEGER NOT NULL,
      cuenta_asociada       TEXT,
      igv_centavos          INTEGER NOT NULL DEFAULT 0,
      contraparte           TEXT,
      documento_contraparte TEXT,
      numero_transaccion    TEXT,
      banco_tercero         TEXT,
      vinculo               TEXT,
      documento_pago        TEXT,
      situacion             TEXT,
      numero_recibo         INTEGER,
      numero_boleta         INTEGER,
      tesorero              TEXT,
      detalle_efectivo      TEXT,
      mercaderia_id         TEXT REFERENCES mercaderias(id),
      mercaderia_nombre     TEXT,
      costo_centavos        INTEGER CHECK (costo_centavos >= 0),
      doc_tipo              TEXT,
      doc_serie             TEXT,
      doc_numero            TEXT,
      exportacion           INTEGER NOT NULL DEFAULT 0,
      sin_comprobante       INTEGER NOT NULL DEFAULT 0,
      servicios             TEXT,
      cliente_fiado         TEXT,
      registrado_por        TEXT,
      anulado_en            INTEGER,
      reemplazado_por       TEXT,
      ruta_foto             TEXT,
      eliminado_en          INTEGER,
      sync                  TEXT    NOT NULL
    )
  ''';

  /// La tabla tal como era en la v8, congelada para probar la migración.
  static const crearMovimientosV8 =
      '''
    CREATE TABLE $tablaMovimientos (
      id                    TEXT    PRIMARY KEY,
      numero                INTEGER NOT NULL DEFAULT 0,
      tipo                  TEXT    NOT NULL,
      centavos              INTEGER NOT NULL,
      categoria_id          TEXT    NOT NULL,
      concepto              TEXT    NOT NULL,
      medio                 TEXT    NOT NULL,
      cuenta                TEXT    NOT NULL,
      fecha                 INTEGER NOT NULL,
      creado_en             INTEGER NOT NULL,
      actualizado_en        INTEGER NOT NULL,
      cuenta_asociada       TEXT,
      igv_centavos          INTEGER NOT NULL DEFAULT 0,
      contraparte           TEXT,
      documento_contraparte TEXT,
      numero_transaccion    TEXT,
      banco_tercero         TEXT,
      vinculo               TEXT,
      documento_pago        TEXT,
      situacion             TEXT,
      numero_recibo         INTEGER,
      numero_boleta         INTEGER,
      tesorero              TEXT,
      detalle_efectivo      TEXT,
      mercaderia_id         TEXT REFERENCES mercaderias(id),
      mercaderia_nombre     TEXT,
      costo_centavos        INTEGER CHECK (costo_centavos >= 0),
      ruta_foto             TEXT,
      eliminado_en          INTEGER,
      sync                  TEXT    NOT NULL
    )
  ''';

  /// La tabla tal como era en la v7, congelada para probar la migración.
  static const crearMovimientosV7 =
      '''
    CREATE TABLE $tablaMovimientos (
      id                    TEXT    PRIMARY KEY,
      numero                INTEGER NOT NULL DEFAULT 0,
      tipo                  TEXT    NOT NULL,
      centavos              INTEGER NOT NULL,
      categoria_id          TEXT    NOT NULL,
      concepto              TEXT    NOT NULL,
      medio                 TEXT    NOT NULL,
      cuenta                TEXT    NOT NULL,
      fecha                 INTEGER NOT NULL,
      creado_en             INTEGER NOT NULL,
      actualizado_en        INTEGER NOT NULL,
      cuenta_asociada       TEXT,
      igv_centavos          INTEGER NOT NULL DEFAULT 0,
      contraparte           TEXT,
      documento_contraparte TEXT,
      numero_transaccion    TEXT,
      numero_recibo         INTEGER,
      numero_boleta         INTEGER,
      tesorero              TEXT,
      detalle_efectivo      TEXT,
      mercaderia_id         TEXT REFERENCES mercaderias(id),
      mercaderia_nombre     TEXT,
      costo_centavos        INTEGER CHECK (costo_centavos >= 0),
      ruta_foto             TEXT,
      eliminado_en          INTEGER,
      sync                  TEXT    NOT NULL
    )
  ''';

  /// Esquema anterior congelado para migraciones y sus pruebas.
  static const crearMovimientosV6 =
      '''
    CREATE TABLE $tablaMovimientos (
      id                    TEXT    PRIMARY KEY,
      numero                INTEGER NOT NULL DEFAULT 0,
      tipo                  TEXT    NOT NULL,
      centavos              INTEGER NOT NULL,
      categoria_id          TEXT    NOT NULL,
      concepto              TEXT    NOT NULL,
      medio                 TEXT    NOT NULL,
      cuenta                TEXT    NOT NULL,
      fecha                 INTEGER NOT NULL,
      creado_en             INTEGER NOT NULL,
      actualizado_en        INTEGER NOT NULL,
      cuenta_asociada       TEXT,
      igv_centavos          INTEGER NOT NULL DEFAULT 0,
      contraparte           TEXT,
      documento_contraparte TEXT,
      numero_transaccion    TEXT,
      numero_recibo         INTEGER,
      numero_boleta         INTEGER,
      tesorero              TEXT,
      detalle_efectivo      TEXT,
      ruta_foto             TEXT,
      eliminado_en          INTEGER,
      sync                  TEXT    NOT NULL
    )
  ''';

  /// Una sola fila, con id fijo 1: el negocio es uno.
  static const crearNegocio =
      '''
    CREATE TABLE $tablaNegocio (
      id                  INTEGER PRIMARY KEY,
      razon_social        TEXT    NOT NULL DEFAULT '',
      documento           TEXT    NOT NULL DEFAULT '',
      direccion           TEXT    NOT NULL DEFAULT '',
      entidad_financiera  TEXT    NOT NULL DEFAULT '',
      cuenta_corriente    TEXT    NOT NULL DEFAULT '',
      saldo_inicial_caja  INTEGER NOT NULL DEFAULT 0,
      saldo_inicial_banco INTEGER NOT NULL DEFAULT 0,
      inicio_periodo      INTEGER,
      tesorero            TEXT    NOT NULL DEFAULT '',
      metodo_valuacion    TEXT    NOT NULL DEFAULT 'promedio',
      kardex_desde        INTEGER,
      vende_exterior      INTEGER NOT NULL DEFAULT 0,
      margen_ganancia     INTEGER NOT NULL DEFAULT 20,
      logo                BLOB
    )
  ''';

  /// La tabla del negocio tal como era de la v4 a la v8.
  static const crearNegocioV8 =
      '''
    CREATE TABLE $tablaNegocio (
      id                  INTEGER PRIMARY KEY,
      razon_social        TEXT    NOT NULL DEFAULT '',
      documento           TEXT    NOT NULL DEFAULT '',
      direccion           TEXT    NOT NULL DEFAULT '',
      entidad_financiera  TEXT    NOT NULL DEFAULT '',
      cuenta_corriente    TEXT    NOT NULL DEFAULT '',
      saldo_inicial_caja  INTEGER NOT NULL DEFAULT 0,
      saldo_inicial_banco INTEGER NOT NULL DEFAULT 0,
      inicio_periodo      INTEGER,
      tesorero            TEXT    NOT NULL DEFAULT ''
    )
  ''';

  /// La tabla del negocio tal como era en la v2. La migración desde la v1 la
  /// crea así, congelada: si usara la de arriba, que ya trae el tesorero, el
  /// paso a la v4 intentaría agregar una columna que ya existe.
  static const crearNegocioV2 =
      '''
    CREATE TABLE $tablaNegocio (
      id                  INTEGER PRIMARY KEY,
      razon_social        TEXT    NOT NULL DEFAULT '',
      documento           TEXT    NOT NULL DEFAULT '',
      direccion           TEXT    NOT NULL DEFAULT '',
      entidad_financiera  TEXT    NOT NULL DEFAULT '',
      cuenta_corriente    TEXT    NOT NULL DEFAULT '',
      saldo_inicial_caja  INTEGER NOT NULL DEFAULT 0,
      saldo_inicial_banco INTEGER NOT NULL DEFAULT 0,
      inicio_periodo      INTEGER
    )
  ''';

  /// Los movimientos tal como eran en la v2 y la v3, para las pruebas de
  /// migración.
  static const crearMovimientosV2 =
      '''
    CREATE TABLE $tablaMovimientos (
      id                    TEXT    PRIMARY KEY,
      numero                INTEGER NOT NULL DEFAULT 0,
      tipo                  TEXT    NOT NULL,
      centavos              INTEGER NOT NULL,
      categoria_id          TEXT    NOT NULL,
      concepto              TEXT    NOT NULL,
      medio                 TEXT    NOT NULL,
      cuenta                TEXT    NOT NULL,
      fecha                 INTEGER NOT NULL,
      creado_en             INTEGER NOT NULL,
      actualizado_en        INTEGER NOT NULL,
      cuenta_asociada       TEXT,
      igv_centavos          INTEGER NOT NULL DEFAULT 0,
      contraparte           TEXT,
      documento_contraparte TEXT,
      numero_transaccion    TEXT,
      numero_recibo         INTEGER,
      ruta_foto             TEXT,
      eliminado_en          INTEGER,
      sync                  TEXT    NOT NULL
    )
  ''';

  /// Los arqueos de caja: lo que se contó, lo que decía el libro y la
  /// diferencia. La restricción de la diferencia está en la tabla misma: un
  /// arqueo guardado nunca puede tener una resta mal hecha.
  ///
  /// `IF NOT EXISTS` porque una versión anterior de la app ya creaba esta
  /// misma tabla, con estas mismas columnas, en algunas bases.
  static const crearArqueos =
      '''
    CREATE TABLE IF NOT EXISTS $tablaArqueos (
      id TEXT PRIMARY KEY,
      fecha_corte INTEGER NOT NULL,
      confirmado_en INTEGER NOT NULL,
      esperado INTEGER NOT NULL,
      contado INTEGER NOT NULL CHECK (contado >= 0),
      diferencia INTEGER NOT NULL CHECK (diferencia = contado - esperado),
      conteo_json TEXT NOT NULL,
      responsable TEXT NOT NULL,
      usuario TEXT NOT NULL,
      supervisor TEXT NOT NULL,
      observacion TEXT NOT NULL,
      negocio TEXT NOT NULL,
      documento TEXT NOT NULL
    )
  ''';

  /// Las cajas: con cuánto se abrió, qué entró y salió en efectivo mientras
  /// estuvo abierta, y lo que se contó al cerrarla.
  ///
  /// Que haya una sola abierta a la vez lo cuida quien la abre, dentro de una
  /// transacción: el índice que lo aseguraría en la tabla necesita un SQLite
  /// más nuevo que el de los Android viejos.
  static const crearJornadas =
      '''
    CREATE TABLE $tablaJornadas (
      id              TEXT    PRIMARY KEY,
      numero          INTEGER NOT NULL,
      abierta_en      INTEGER NOT NULL,
      apertura        INTEGER NOT NULL,
      conteo_apertura TEXT,
      inicio          TEXT    NOT NULL,
      anterior        INTEGER NOT NULL DEFAULT 0,
      responsable     TEXT    NOT NULL,
      usuario         TEXT    NOT NULL,
      negocio         TEXT    NOT NULL DEFAULT '',
      documento       TEXT    NOT NULL DEFAULT '',
      cerrada_en      INTEGER,
      entradas        INTEGER NOT NULL DEFAULT 0,
      salidas         INTEGER NOT NULL DEFAULT 0,
      operaciones     INTEGER NOT NULL DEFAULT 0,
      conteo_cierre   TEXT,
      supervisor      TEXT    NOT NULL DEFAULT '',
      observacion     TEXT    NOT NULL DEFAULT '',
      ajuste_id       TEXT
    )
  ''';

  /// El efectivo del negocio: una sola fila, con id fijo 1, igual que el
  /// negocio. Se corrige encima; el momento en que se contó no cambia.
  static const crearFondo =
      '''
    CREATE TABLE $tablaFondo (
      id            INTEGER PRIMARY KEY,
      conteo        TEXT    NOT NULL,
      contado_en    INTEGER NOT NULL,
      usuario       TEXT    NOT NULL DEFAULT '',
      corregido_en  INTEGER,
      corregido_por TEXT    NOT NULL DEFAULT ''
    )
  ''';

  /// Las categorías que agrega el usuario ("Movilidad", "Publicidad"…). Se
  /// guarda la cuenta del plan contable porque es la que sale en el formato:
  /// una categoría sin cuenta no se podría imprimir.
  static const crearCategorias =
      '''
    CREATE TABLE $tablaCategorias (
      id                TEXT    PRIMARY KEY,
      etiqueta          TEXT    NOT NULL,
      tipo              TEXT    NOT NULL,
      cuenta_asociada   TEXT    NOT NULL,
      cuenta_resultado  TEXT,
      afecto_igv        INTEGER NOT NULL DEFAULT 0,
      creado_en         INTEGER NOT NULL
    )
  ''';

  /// El historial casi siempre se lee por fecha descendente y filtrando lo
  /// borrado; estos índices son los que hacen que esa consulta no recorra todo.
  static const indices = <String>[
    'CREATE INDEX idx_mov_mercaderia ON $tablaMovimientos (mercaderia_id, fecha)',
    'CREATE INDEX idx_mov_fecha ON $tablaMovimientos (fecha DESC)',
    'CREATE INDEX idx_mov_cuenta ON $tablaMovimientos (cuenta, fecha DESC)',
    'CREATE INDEX idx_mov_sync ON $tablaMovimientos (sync)',
    'CREATE INDEX idx_mov_numero ON $tablaMovimientos (numero)',
    'CREATE INDEX idx_jornada_abierta ON $tablaJornadas (abierta_en DESC)',
  ];

  /// De la v1 a la v2, sin perder lo que ya había registrado.
  ///
  /// SQLite sólo deja agregar una columna por sentencia, así que van de a una.
  /// El correlativo se rellena por orden de creación: los movimientos viejos
  /// no tenían número y el formato lo necesita.
  static const migracionV2 = <String>[
    'ALTER TABLE $tablaMovimientos ADD COLUMN numero INTEGER NOT NULL DEFAULT 0',
    'ALTER TABLE $tablaMovimientos ADD COLUMN cuenta_asociada TEXT',
    'ALTER TABLE $tablaMovimientos ADD COLUMN igv_centavos INTEGER NOT NULL DEFAULT 0',
    'ALTER TABLE $tablaMovimientos ADD COLUMN documento_contraparte TEXT',
    'ALTER TABLE $tablaMovimientos ADD COLUMN numero_transaccion TEXT',
    'ALTER TABLE $tablaMovimientos ADD COLUMN numero_recibo INTEGER',
    '''
    UPDATE $tablaMovimientos SET numero = (
      SELECT COUNT(*) FROM $tablaMovimientos AS previos
      WHERE previos.creado_en < $tablaMovimientos.creado_en
        OR (previos.creado_en = $tablaMovimientos.creado_en
            AND previos.id <= $tablaMovimientos.id)
    )
    ''',
    'CREATE INDEX idx_mov_numero ON $tablaMovimientos (numero)',
    crearNegocioV2,
  ];

  /// De la v3 a la v4: sólo agrega. Lo ya registrado queda igual; los
  /// movimientos viejos no tienen boleta ni detalle de billetes, y está bien.
  static const migracionV4 = <String>[
    'ALTER TABLE $tablaMovimientos ADD COLUMN numero_boleta INTEGER',
    'ALTER TABLE $tablaMovimientos ADD COLUMN tesorero TEXT',
    'ALTER TABLE $tablaMovimientos ADD COLUMN detalle_efectivo TEXT',
    "ALTER TABLE $tablaNegocio ADD COLUMN tesorero TEXT NOT NULL DEFAULT ''",
    crearArqueos,
  ];

  /// De la v4 a la v5: la tabla de las cajas. Los arqueos que ya se habían
  /// hecho pasan a ser cajas cerradas —empezaron con lo que decía el libro y
  /// terminaron con lo contado—, para que no desaparezcan del historial. La
  /// tabla vieja queda como estaba.
  static const migracionV5 = <String>[
    crearJornadas,
    'CREATE INDEX idx_jornada_abierta ON $tablaJornadas (abierta_en DESC)',
    '''
    INSERT INTO $tablaJornadas (
      id, numero, abierta_en, apertura, conteo_apertura, inicio, anterior,
      responsable, usuario, negocio, documento, cerrada_en, entradas,
      salidas, operaciones, conteo_cierre, supervisor, observacion
    )
    SELECT
      id,
      (SELECT COUNT(*) FROM $tablaArqueos AS previos
        WHERE previos.confirmado_en <= $tablaArqueos.confirmado_en),
      fecha_corte, esperado, NULL, 'libro', 0,
      responsable, usuario, negocio, documento, confirmado_en, 0,
      0, 0, conteo_json, supervisor, observacion
    FROM $tablaArqueos
    ''',
  ];
}
