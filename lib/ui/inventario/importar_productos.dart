import 'dart:async';
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:xml/xml.dart';

import '../../core/formato.dart';
import '../../core/tema.dart';
import '../../datos/export/guardar_archivo.dart';
import '../../datos/repositorio/repositorio_movimientos.dart';
import '../../dominio/almacen.dart';
import '../../dominio/importe.dart';
import '../../dominio/mercaderia.dart';
import '../../dominio/reglas_mercaderia.dart';
import '../../dominio/tablas_sunat.dart';
import '../../estado/estado_caja.dart';

/// Una fila leída del Excel y revisada antes de tocar la base.
class FilaProductoImportada {
  FilaProductoImportada({
    required this.numeroFila,
    required this.codigo,
    required this.codigoAutomatico,
    required this.descripcion,
    required this.unidadCodigo,
    required this.cantidad,
    required this.costoUnitario,
    required this.costoTotal,
    required this.precioVenta,
    required this.errores,
  });

  final int numeroFila;

  /// El código escrito o, si vino vacío, el que se le pone (P012).
  final String codigo;
  final bool codigoAutomatico;
  final String descripcion;
  final String? unidadCodigo;

  /// En milésimas. En cero, el producto entra sin stock.
  final int? cantidad;

  /// En centavos, redondeado: sólo para mostrar. El que vale es el total.
  final int? costoUnitario;
  final int? costoTotal;
  final int? precioVenta;
  final List<String> errores;

  bool get valida => errores.isEmpty;
  bool get sinStock => cantidad == 0;

  ProductoPorImportar get porImportar => ProductoPorImportar(
    nombre: descripcion,
    codigo: codigo,
    unidad: unidadCodigo ?? TablasSunat.unidadesSueltas,
    precioVenta: precioVenta,
    cantidad: cantidad ?? 0,
    costoTotal: sinStock ? null : costoTotal,
  );
}

/// Lee la primera hoja de un Excel (.xlsx). Las columnas son fijas:
///
/// - A código (opcional: sin él, toma el siguiente libre, P001, P002…)
/// - B descripción
/// - C unidad de la Tabla 6 (opcional: sin ella, unidades)
/// - D cantidad (vacía o cero: el producto entra sin stock)
/// - E costo unitario sin IGV (obligatorio si hay cantidad)
/// - F precio de venta con IGV, el que paga el cliente (opcional)
class ImportadorProductosExcel {
  ImportadorProductosExcel._();

  static const titulos = [
    'Código (opcional)',
    'Descripción',
    'Unidad (opcional)',
    'Cantidad',
    'Costo unitario sin IGV',
    'Precio de venta con IGV (opcional)',
  ];

  /// Lo mismo que [leer], en otro hilo: con miles de filas, la pantalla no
  /// se congela mientras se lee.
  static Future<List<FilaProductoImportada>> leerAparte(
    Uint8List bytes,
    List<Mercaderia> existentes,
  ) => compute(_leerPedido, (
    bytes,
    {for (final m in existentes) Mercaderia.claveDe(m.nombre)},
    {for (final m in existentes) m.codigo},
  ));

  static List<FilaProductoImportada> _leerPedido(
    (Uint8List, Set<String>, Set<String>) pedido,
  ) => _leer(pedido.$1, nombres: pedido.$2, codigos: pedido.$3);

  static List<FilaProductoImportada> leer(
    Uint8List bytes,
    List<Mercaderia> existentes,
  ) => _leer(
    bytes,
    nombres: {for (final m in existentes) Mercaderia.claveDe(m.nombre)},
    codigos: {for (final m in existentes) m.codigo},
  );

  /// `nombres` y `codigos` son los del catálogo: no se pueden repetir.
  static List<FilaProductoImportada> _leer(
    Uint8List bytes, {
    required Set<String> nombres,
    required Set<String> codigos,
  }) {
    final archivo = ZipDecoder().decodeBytes(bytes);
    final hoja = _contenido(archivo, 'xl/worksheets/sheet1.xml');
    if (hoja == null) {
      throw const FormatException(
        'El Excel no contiene la primera hoja esperada (sheet1).',
      );
    }

    final compartidos = _leerCompartidos(archivo);
    final documento = XmlDocument.parse(utf8.decode(hoja));
    final filasXml = documento.findAllElements('row').toList();
    final codigosArchivo = <String>{};
    final nombresArchivo = <String>{};
    final leidas = <_Leida>[];

    for (var i = 0; i < filasXml.length; i++) {
      final filaXml = filasXml[i];
      final numero = int.tryParse(filaXml.getAttribute('r') ?? '') ?? i + 1;
      final celdas = <int, String>{};
      for (final celda in filaXml.findAllElements('c')) {
        final columna = _columna(celda.getAttribute('r') ?? '');
        if (columna < 1 || columna > titulos.length) continue;
        celdas[columna] = _valorCelda(celda, compartidos).trim();
      }

      if (celdas.values.every((v) => v.isEmpty)) continue;
      // Los títulos van antes de la primera fila con datos.
      if (leidas.isEmpty && _esEncabezado(celdas)) continue;

      final errores = <String>[];

      var codigo = celdas[1] ?? '';
      if (codigo.isNotEmpty) {
        try {
          codigo = ReglasMercaderia.validarCodigo(codigo);
          if (codigos.contains(codigo)) {
            errores.add('El código ya existe en el catálogo.');
          } else if (!codigosArchivo.add(codigo)) {
            errores.add('El código está repetido en el archivo.');
          }
        } on ArgumentError catch (e) {
          errores.add('${e.message}');
        }
      }

      var nombre = celdas[2] ?? '';
      try {
        nombre = ReglasMercaderia.validarNombre(nombre);
        final clave = Mercaderia.claveDe(nombre);
        if (nombres.contains(clave)) {
          errores.add('La descripción ya existe en el catálogo.');
        } else if (!nombresArchivo.add(clave)) {
          errores.add('La descripción está repetida en el archivo.');
        }
      } on ArgumentError catch (e) {
        errores.add('${e.message}');
      }

      final unidadEscrita = celdas[3] ?? '';
      final unidad = unidadEscrita.isEmpty
          ? TablasSunat.unidad(TablasSunat.unidadesSueltas)
          : _buscarUnidad(unidadEscrita);
      if (unidad == null) {
        errores.add(
          'La unidad debe ser un código o un nombre de unidad '
          '(07 und, 01 kg, 08 l…).',
        );
      } else if (unidad.codigo == TablasSunat.otraUnidad) {
        errores.add(
          'La unidad 99 (Otros) necesita que se diga cuál es: crea ese '
          'producto desde «Nuevo producto».',
        );
      }

      final cantidadEscrita = celdas[4] ?? '';
      final cantidad = cantidadEscrita.isEmpty
          ? 0
          : _numero(cantidadEscrita, 3);
      if (cantidad == null || cantidad > Cantidad.maxima) {
        errores.add('La cantidad debe ser un número de 0 en adelante.');
      } else if (unidad != null &&
          unidad.entera &&
          !Cantidad.esEntera(cantidad)) {
        errores.add('La unidad ${unidad.abreviatura} no admite decimales.');
      }

      // El costo se lee con seis decimales: una caja de 12 a S/ 25.00 da
      // S/ 2.083333 por unidad, y el total tiene que volver a dar 25.00.
      final costoEscrito = celdas[5] ?? '';
      final costo = costoEscrito.isEmpty ? null : _numero(costoEscrito, 6);
      int? costoTotal;
      if (costoEscrito.isNotEmpty && (costo == null || costo <= 0)) {
        errores.add('El costo unitario debe ser un número mayor que cero.');
      } else if (cantidad != null && cantidad > 0) {
        if (costo == null) {
          errores.add('Falta el costo unitario (columna E).');
        } else {
          final total =
              (BigInt.from(cantidad) * BigInt.from(costo) +
                  BigInt.from(5000000)) ~/
              BigInt.from(10000000);
          if (total <= BigInt.zero ||
              total > BigInt.from(Importe.maximoCentavos)) {
            errores.add(
              'El costo total de la fila supera el límite permitido.',
            );
          } else {
            costoTotal = total.toInt();
          }
        }
      }

      final precioEscrito = celdas[6] ?? '';
      final precio = precioEscrito.isEmpty ? null : _numero(precioEscrito, 2);
      if (precioEscrito.isNotEmpty &&
          (precio == null || precio <= 0 || precio > Importe.maximoCentavos)) {
        errores.add('El precio de venta debe ser un número mayor que cero.');
      }

      leidas.add(
        _Leida(
          numeroFila: numero,
          codigo: codigo,
          descripcion: nombre,
          unidadCodigo: unidad?.codigo,
          cantidad: cantidad,
          costoUnitario: costo == null ? null : (costo + 5000) ~/ 10000,
          costoTotal: costoTotal,
          precioVenta: precio,
          errores: errores,
        ),
      );
    }

    if (leidas.isEmpty) {
      throw const FormatException(
        'No se encontraron productos. Revisa las columnas del Excel.',
      );
    }

    // Los que vienen sin código siguen al mayor del catálogo (P001, P002…)
    // y saltan los que ya están escritos en el archivo.
    final usados = {...codigos, ...codigosArchivo};
    var siguiente = ReglasMercaderia.siguienteNumero(codigos);
    return [
      for (final l in leidas)
        l.terminar(() {
          while (true) {
            final codigo = ReglasMercaderia.codigoNumero(siguiente++);
            if (usados.add(codigo)) return codigo;
          }
        }),
    ];
  }

  /// "S/ 1,250.50" → "1250.50"; "6,50" → "6.50"; "1,600" → "1600".
  static String _limpiarNumero(String texto) {
    var t = texto.replaceAll(RegExp(r'[^0-9,.\-eE+]'), '');
    final coma = t.lastIndexOf(',');
    final punto = t.lastIndexOf('.');
    if (coma >= 0 && punto >= 0) {
      // El último separador es el de los decimales; el otro, el de miles.
      t = coma > punto
          ? t.replaceAll('.', '').replaceAll(',', '.')
          : t.replaceAll(',', '');
    } else if (coma >= 0) {
      final partes = t.split(',');
      final miles = partes.length > 2 || partes.last.length == 3;
      t = miles ? t.replaceAll(',', '') : t.replaceAll(',', '.');
    }
    return t;
  }

  /// Un número de cero en adelante, en 10^-`decimales` y redondeado: "2.5"
  /// con 2 decimales es 250. Excel a veces guarda 3.3000000000000003 o
  /// 1E-3: también se leen.
  static int? _numero(String texto, int decimales) {
    final limpio = _limpiarNumero(texto);
    final partes = RegExp(r'^(\d+)(?:\.(\d*))?$').firstMatch(limpio);
    if (partes == null) {
      final doble = double.tryParse(limpio);
      if (doble == null || !doble.isFinite || doble < 0 || doble >= 1e12) {
        return null;
      }
      return _numero(doble.toStringAsFixed(decimales), decimales);
    }
    final enteros = partes.group(1)!;
    if (enteros.length > 12) return null;
    final fraccion = (partes.group(2) ?? '').padRight(decimales + 1, '0');
    var valor = int.parse(enteros);
    for (var i = 0; i < decimales; i++) {
      valor = valor * 10 + fraccion.codeUnitAt(i) - 48;
    }
    if (fraccion.codeUnitAt(decimales) - 48 >= 5) valor++;
    return valor;
  }

  static Uint8List? _contenido(Archive archivo, String nombre) {
    for (final archivoZip in archivo.files) {
      if (archivoZip.name == nombre) return archivoZip.content;
    }
    return null;
  }

  static List<String> _leerCompartidos(Archive archivo) {
    final bytes = _contenido(archivo, 'xl/sharedStrings.xml');
    if (bytes == null) return const [];
    final doc = XmlDocument.parse(utf8.decode(bytes));
    return [
      for (final item in doc.findAllElements('si'))
        item.findAllElements('t').map((t) => t.innerText).join(),
    ];
  }

  static String _valorCelda(XmlElement celda, List<String> compartidos) {
    final tipo = celda.getAttribute('t');
    if (tipo == 'inlineStr') {
      return celda.findAllElements('t').map((t) => t.innerText).join();
    }
    final valor = celda.getElement('v')?.innerText ?? '';
    if (tipo == 's') {
      final indice = int.tryParse(valor);
      if (indice == null || indice < 0 || indice >= compartidos.length) {
        return '';
      }
      return compartidos[indice];
    }
    return valor;
  }

  static int _columna(String referencia) {
    final letras = RegExp(
      r'^[A-Z]+',
      caseSensitive: false,
    ).firstMatch(referencia)?.group(0)?.toUpperCase();
    if (letras == null) return 0;
    var numero = 0;
    for (final letra in letras.codeUnits) {
      numero = numero * 26 + letra - 64;
    }
    return numero;
  }

  static const _palabrasTitulo = [
    'código',
    'codigo',
    'descrip',
    'nombre',
    'producto',
    'unidad',
    'cantidad',
    'stock',
    'costo',
    'precio',
  ];

  /// Una fila de títulos: sin números en cantidad, costo ni precio, y con
  /// al menos dos palabras de título (Código, Descripción, Cantidad…).
  static bool _esEncabezado(Map<int, String> celdas) {
    for (final columna in const [4, 5, 6]) {
      final valor = celdas[columna] ?? '';
      if (valor.isNotEmpty && _numero(valor, 3) != null) return false;
    }
    final texto = celdas.values.join(' ').toLowerCase();
    return _palabrasTitulo.where(texto.contains).length >= 2;
  }

  static UnidadMedida? _buscarUnidad(String escrita) {
    final texto = escrita.trim().toLowerCase();
    if (texto.isEmpty) return null;
    final soloNumero = RegExp(r'^\d{1,2}$').hasMatch(texto);
    final codigo = soloNumero
        ? texto.padLeft(2, '0')
        : RegExp(r'^(\d{2})').firstMatch(texto)?.group(1);
    for (final unidad in TablasSunat.unidades) {
      if (unidad.codigo == texto ||
          unidad.codigo == codigo ||
          unidad.abreviatura.toLowerCase() == texto ||
          unidad.descripcion.toLowerCase() == texto) {
        return unidad;
      }
    }
    return null;
  }

  // --- La plantilla ---

  /// Un Excel listo para llenar: la hoja «Productos» con los títulos de las
  /// seis columnas, y la hoja «Cómo llenarlo» con las reglas y un ejemplo.
  static Uint8List plantilla() {
    String celda(String ref, String texto, {int? estilo}) =>
        '<c r="$ref" t="inlineStr"${estilo == null ? '' : ' s="$estilo"'}>'
        '<is><t xml:space="preserve">${_xml(texto)}</t></is></c>';
    String fila(int r, List<String> textos, {int? estilo}) {
      final celdas = StringBuffer();
      for (var i = 0; i < textos.length; i++) {
        if (textos[i].isEmpty) continue;
        final ref = '${String.fromCharCode(65 + i)}$r';
        celdas.write(celda(ref, textos[i], estilo: estilo));
      }
      return '<row r="$r">$celdas</row>';
    }

    const anchos = [18, 40, 18, 12, 22, 26];
    final columnas = [
      for (var i = 0; i < anchos.length; i++)
        '<col min="${i + 1}" max="${i + 1}" width="${anchos[i]}" '
            'customWidth="1"${i == 0 ? ' style="3"' : ''}/>',
    ].join();
    final productos =
        '$_cabeceraXml<worksheet xmlns="$_ns">'
        '<sheetViews><sheetView workbookViewId="0" tabSelected="1">'
        '<pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" '
        'state="frozen"/></sheetView></sheetViews>'
        '<cols>$columnas</cols>'
        '<sheetData>${fila(1, titulos, estilo: 1)}</sheetData></worksheet>';

    final reglas = [
      'Una fila por producto, desde la fila 2 de la hoja «Productos». '
          'Mi Caja solo lee esa hoja.',
      'A · Código: opcional. Si lo dejas vacío, Mi Caja pone el siguiente '
          'libre: P001, P002…',
      'B · Descripción: obligatoria, hasta ${ReglasMercaderia.largoMaximo} '
          'letras y sin repetirse.',
      'C · Unidad: opcional. Código o nombre de la unidad: 07 und, '
          '01 kg, 08 l, 12 caja… Vacía = unidades (07).',
      'D · Cantidad: las unidades que tienes hoy. Vacía o 0 = el producto '
          'entra sin stock.',
      'E · Costo unitario sin IGV: cuánto te costó cada unidad. Obligatorio '
          'si hay cantidad.',
      'F · Precio de venta con IGV: opcional. Lo que paga el cliente por '
          'cada unidad. Sin precio, el producto no se puede vender.',
    ];
    final ejemplo = [
      ['P001', 'Arroz Costeño 5 kg', '07', '24', '18.50', '26.20'],
      ['', 'Gaseosa 500 ml', 'und', '48', '1.80', '2.50'],
      ['', 'Azúcar rubia', 'kg', '50', '3.20', ''],
      ['', 'Detergente 1 kg', '', '0', '', '9.90'],
    ];
    var r = 1;
    final filasAyuda = StringBuffer(
      fila(r++, ['Cómo llenar la plantilla de productos'], estilo: 2),
    );
    r++;
    for (final regla in reglas) {
      filasAyuda.write(fila(r++, [regla]));
    }
    r++;
    filasAyuda.write(fila(r++, ['Ejemplo'], estilo: 2));
    filasAyuda.write(fila(r++, titulos, estilo: 1));
    for (final e in ejemplo) {
      filasAyuda.write(fila(r++, e));
    }
    final ayuda =
        '$_cabeceraXml<worksheet xmlns="$_ns">'
        '<cols>$columnas</cols>'
        '<sheetData>$filasAyuda</sheetData></worksheet>';

    const tipos =
        '$_cabeceraXml<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
        '<Override PartName="/xl/worksheets/sheet2.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
        '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
        '</Types>';
    const raiz =
        '$_cabeceraXml<Relationships xmlns="$_nsRel">'
        '<Relationship Id="rId1" Type="$_nsDoc/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>';
    const libro =
        '$_cabeceraXml<workbook xmlns="$_ns" xmlns:r="$_nsDoc">'
        '<sheets><sheet name="Productos" sheetId="1" r:id="rId1"/>'
        '<sheet name="Cómo llenarlo" sheetId="2" r:id="rId2"/></sheets>'
        '</workbook>';
    const enlaces =
        '$_cabeceraXml<Relationships xmlns="$_nsRel">'
        '<Relationship Id="rId1" Type="$_nsDoc/worksheet" Target="worksheets/sheet1.xml"/>'
        '<Relationship Id="rId2" Type="$_nsDoc/worksheet" Target="worksheets/sheet2.xml"/>'
        '<Relationship Id="rId3" Type="$_nsDoc/styles" Target="styles.xml"/>'
        '</Relationships>';
    // 0 normal · 1 título de columna (grafito, letra blanca) · 2 título
    // grande · 3 texto, para que un código como 001 no se vuelva 1.
    const estilos =
        '$_cabeceraXml<styleSheet xmlns="$_ns">'
        '<fonts count="3">'
        '<font><sz val="11"/><name val="Calibri"/></font>'
        '<font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>'
        '<font><b/><sz val="13"/><name val="Calibri"/></font>'
        '</fonts>'
        '<fills count="3"><fill><patternFill patternType="none"/></fill>'
        '<fill><patternFill patternType="gray125"/></fill>'
        '<fill><patternFill patternType="solid"><fgColor rgb="FF292724"/>'
        '<bgColor indexed="64"/></patternFill></fill></fills>'
        '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/>'
        '</border></borders>'
        '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
        '<cellXfs count="4">'
        '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
        '<xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/>'
        '<xf numFmtId="0" fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
        '<xf numFmtId="49" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
        '</cellXfs>'
        '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
        '</styleSheet>';

    final archivo = Archive();
    for (final (nombre, contenido) in [
      ('[Content_Types].xml', tipos),
      ('_rels/.rels', raiz),
      ('xl/workbook.xml', libro),
      ('xl/_rels/workbook.xml.rels', enlaces),
      ('xl/styles.xml', estilos),
      ('xl/worksheets/sheet1.xml', productos),
      ('xl/worksheets/sheet2.xml', ayuda),
    ]) {
      archivo.addFile(ArchiveFile.bytes(nombre, utf8.encode(contenido)));
    }
    return ZipEncoder().encodeBytes(archivo);
  }

  static const nombrePlantilla = 'Plantilla de productos.xlsx';
  static const _cabeceraXml =
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n';
  static const _ns =
      'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
  static const _nsRel =
      'http://schemas.openxmlformats.org/package/2006/relationships';
  static const _nsDoc =
      'http://schemas.openxmlformats.org/officeDocument/2006/relationships';

  static String _xml(String texto) => texto
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');
}

/// Lo leído de una fila, antes de saber qué código le toca si vino vacío.
class _Leida {
  _Leida({
    required this.numeroFila,
    required this.codigo,
    required this.descripcion,
    required this.unidadCodigo,
    required this.cantidad,
    required this.costoUnitario,
    required this.costoTotal,
    required this.precioVenta,
    required this.errores,
  });

  final int numeroFila;
  final String codigo;
  final String descripcion;
  final String? unidadCodigo;
  final int? cantidad;
  final int? costoUnitario;
  final int? costoTotal;
  final int? precioVenta;
  final List<String> errores;

  /// Sólo las filas buenas reciben un código automático: así no quedan
  /// huecos en P001, P002… por las filas que no se importan.
  FilaProductoImportada terminar(String Function() siguienteCodigo) {
    final automatico = codigo.isEmpty && errores.isEmpty;
    return FilaProductoImportada(
      numeroFila: numeroFila,
      codigo: automatico ? siguienteCodigo() : codigo,
      codigoAutomatico: automatico,
      descripcion: descripcion,
      unidadCodigo: unidadCodigo,
      cantidad: cantidad,
      costoUnitario: costoUnitario,
      costoTotal: costoTotal,
      precioVenta: precioVenta,
      errores: errores,
    );
  }
}

/// Ventana para elegir el Excel, revisar sus filas y guardarlas. No se
/// guarda nada antes de que el usuario vea la vista previa.
class ImportarProductosDialogo extends StatefulWidget {
  const ImportarProductosDialogo({super.key});

  static Future<void> abrir(BuildContext context) => showDialog<void>(
    context: context,
    barrierColor: Tokens.cromo.withValues(alpha: .38),
    builder: (_) => Dialog(
      insetPadding: const EdgeInsets.all(10),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760, maxHeight: 760),
        child: const ImportarProductosDialogo(),
      ),
    ),
  );

  @override
  State<ImportarProductosDialogo> createState() =>
      _ImportarProductosDialogoState();
}

class _ImportarProductosDialogoState extends State<ImportarProductosDialogo> {
  List<FilaProductoImportada> _filas = const [];
  List<FilaProductoImportada> _validas = const [];
  String? _nombreArchivo;
  String? _error;
  String? _resultado;
  bool _leyendo = false;
  bool _guardando = false;

  int get _conErrores => _filas.length - _validas.length;

  Future<void> _elegirArchivo() async {
    final productosExistentes = context.read<EstadoCaja>().productos;
    setState(() {
      _error = null;
      _resultado = null;
    });
    try {
      final archivo = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'Libro de Excel',
            extensions: ['xlsx'],
            mimeTypes: [_mimeXlsx],
            webWildCards: ['.xlsx'],
          ),
        ],
        confirmButtonText: 'Abrir Excel',
      );
      if (archivo == null || !mounted) return;
      setState(() {
        _leyendo = true;
        _filas = const [];
        _validas = const [];
        _nombreArchivo = archivo.name;
      });
      final bytes = await archivo.readAsBytes();
      final filas = await ImportadorProductosExcel.leerAparte(
        bytes,
        productosExistentes,
      );
      if (mounted) {
        setState(() {
          _filas = filas;
          _validas = [
            for (final f in filas)
              if (f.valida) f,
          ];
        });
      }
    } on FormatException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'No se pudo leer el Excel. $e');
    } finally {
      if (mounted) setState(() => _leyendo = false);
    }
  }

  Future<void> _descargarPlantilla() async {
    setState(() {
      _error = null;
      _resultado = null;
    });
    try {
      final bytes = ImportadorProductosExcel.plantilla();
      const nombre = ImportadorProductosExcel.nombrePlantilla;
      if (kIsWeb) {
        await XFile.fromData(
          bytes,
          name: nombre,
          mimeType: _mimeXlsx,
        ).saveTo(nombre);
        if (mounted) {
          setState(
            () => _resultado =
                'La plantilla se descargó en tu carpeta de descargas.',
          );
        }
        return;
      }
      final guardado = await guardarYAbrir(bytes, nombre);
      if (!mounted) return;
      setState(
        () => _resultado = guardado.abierto
            ? 'La plantilla se abrió en Excel. Quedó en ${guardado.ruta}'
            : 'La plantilla quedó en ${guardado.ruta}',
      );
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'No se pudo guardar la plantilla. $e');
      }
    }
  }

  Future<void> _importarValidas() async {
    if (_guardando || _validas.isEmpty) return;
    final estado = context.read<EstadoCaja>();
    final navegador = Navigator.of(context);
    final conStock = _validas.any((f) => !f.sinStock);
    if (conStock && estado.mesCerrado(DateTime.now())) {
      setState(() {
        _error =
            'El mes actual está cerrado. No se puede registrar el inventario '
            'inicial.';
      });
      return;
    }
    setState(() {
      _guardando = true;
      _error = null;
      _resultado = null;
    });

    final filas = [for (final f in _validas) f.porImportar];
    final avance = ValueNotifier(_Avance(0, filas.length));
    final reloj = Stopwatch()..start();
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        barrierColor: Tokens.cromo.withValues(alpha: .25),
        builder: (_) => _VentanaProgreso(avance: avance, reloj: reloj),
      ),
    );

    String? error;
    try {
      await estado.importarProductos(
        filas,
        alAvanzar: (hechos, total) => avance.value = _Avance(hechos, total),
      );
      avance.value = _Avance(filas.length, filas.length, listo: true);
      // Un momento para que se lea «listo» antes de cerrar.
      await Future<void>.delayed(const Duration(milliseconds: 700));
    } on ArgumentError catch (e) {
      error = '${e.message}';
    } catch (e) {
      error = 'No se pudo importar. $e';
    }
    navegador.pop();
    avance.dispose();
    if (error == null) {
      navegador.pop();
      return;
    }
    if (!mounted) return;
    setState(() {
      _guardando = false;
      _error = 'No se guardó ningún producto. $error';
    });
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Tokens.superficie,
      borderRadius: BorderRadius.circular(20),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 14),
            child: Row(
              children: [
                const Icon(
                  Icons.upload_file_outlined,
                  color: Tokens.marcaOscura,
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Importar productos desde Excel',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: Tokens.texto,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Cerrar',
                  onPressed: _guardando
                      ? null
                      : () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: Tokens.borde),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _Columnas(),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _leyendo || _guardando ? null : _elegirArchivo,
                      icon: _leyendo
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.folder_open_outlined, size: 18),
                      label: Text(_nombreArchivo ?? 'Elegir archivo .xlsx'),
                    ),
                    TextButton.icon(
                      onPressed: _guardando ? null : _descargarPlantilla,
                      icon: const Icon(Icons.download_rounded, size: 18),
                      label: const Text('Descargar plantilla'),
                    ),
                  ],
                ),
                if (_filas.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      _ContadorPreview(
                        texto: '${Formato.entero(_filas.length)} filas',
                        color: Tokens.texto2,
                      ),
                      _ContadorPreview(
                        texto: '${Formato.entero(_validas.length)} válidas',
                        color: Tokens.entro,
                      ),
                      _ContadorPreview(
                        texto:
                            '${Formato.entero(_conErrores)} con errores'
                            '${_conErrores == 0 ? '' : ' (no se importan)'}',
                        color: _conErrores == 0 ? Tokens.texto2 : Tokens.salio,
                      ),
                    ],
                  ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    _error!,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Tokens.salio,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                if (_resultado != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _resultado!,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Tokens.texto2,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const Divider(height: 1, color: Tokens.borde),
          Expanded(child: _vistaPrevia()),
          const Divider(height: 1, color: Tokens.borde),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 11, 18, 14),
            child: Row(
              children: [
                const Spacer(),
                OutlinedButton(
                  onPressed: _guardando
                      ? null
                      : () => Navigator.of(context).pop(),
                  child: const Text('Cancelar'),
                ),
                const SizedBox(width: 10),
                FilledButton.icon(
                  onPressed: _guardando || _leyendo || _validas.isEmpty
                      ? null
                      : _importarValidas,
                  icon: const Icon(Icons.save_alt_rounded, size: 18),
                  label: Text(
                    _validas.isEmpty
                        ? 'Importar'
                        : 'Importar ${Formato.entero(_validas.length)}',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _vistaPrevia() {
    if (_leyendo) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(
                strokeWidth: 2.5,
                color: Tokens.marca,
              ),
            ),
            SizedBox(height: 14),
            Text(
              'Leyendo el Excel…',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Tokens.texto2,
              ),
            ),
          ],
        ),
      );
    }
    if (_filas.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Elige un Excel para revisar sus productos antes de guardarlos.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: Tokens.texto2),
          ),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(14),
      itemCount: _filas.length,
      separatorBuilder: (_, _) => const SizedBox(height: 7),
      itemBuilder: (context, i) => _FilaPrevia(fila: _filas[i]),
    );
  }
}

const _mimeXlsx =
    'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

/// Qué va en cada columna, en una línea que se lee de un vistazo.
class _Columnas extends StatelessWidget {
  const _Columnas();

  @override
  Widget build(BuildContext context) {
    const estilo = TextStyle(fontSize: 12, height: 1.45, color: Tokens.texto2);
    const fuerte = TextStyle(fontWeight: FontWeight.w700, color: Tokens.texto);
    return const Text.rich(
      TextSpan(
        style: estilo,
        children: [
          TextSpan(text: 'A ', style: fuerte),
          TextSpan(text: 'código (opcional) · '),
          TextSpan(text: 'B ', style: fuerte),
          TextSpan(text: 'descripción · '),
          TextSpan(text: 'C ', style: fuerte),
          TextSpan(text: 'unidad (opcional, und) · '),
          TextSpan(text: 'D ', style: fuerte),
          TextSpan(text: 'cantidad · '),
          TextSpan(text: 'E ', style: fuerte),
          TextSpan(text: 'costo unitario sin IGV · '),
          TextSpan(text: 'F ', style: fuerte),
          TextSpan(text: 'precio de venta con IGV (opcional). '),
          TextSpan(
            text:
                'La primera fila puede tener los títulos. Sin código, Mi Caja '
                'pone P001, P002…',
          ),
        ],
      ),
    );
  }
}

class _FilaPrevia extends StatelessWidget {
  const _FilaPrevia({required this.fila});

  final FilaProductoImportada fila;

  @override
  Widget build(BuildContext context) {
    final valida = fila.valida;
    final unidad = fila.unidadCodigo == null
        ? null
        : TablasSunat.unidad(fila.unidadCodigo!);
    final partes = [
      unidad?.abreviatura ?? 'unidad inválida',
      if (fila.cantidad == null)
        'cantidad inválida'
      else if (fila.sinStock)
        'sin stock'
      else
        Cantidad.texto(fila.cantidad!),
      if (!fila.sinStock && fila.costoUnitario != null)
        '${Formato.soles(fila.costoUnitario! / 100)} c/u',
      if (fila.precioVenta != null)
        'venta ${Formato.soles(fila.precioVenta! / 100)}',
    ];
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: valida ? Tokens.fondo : Tokens.salioSuave,
        borderRadius: BorderRadius.circular(Tokens.radio),
        border: Border.all(
          color: valida ? Tokens.borde : Tokens.salio.withValues(alpha: .25),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                valida ? Icons.check_circle_outline : Icons.error_outline,
                size: 17,
                color: valida ? Tokens.entro : Tokens.salio,
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: 'Fila ${fila.numeroFila} · '),
                      if (fila.codigo.isNotEmpty)
                        TextSpan(text: '${fila.codigo} · '),
                      TextSpan(
                        text: fila.descripcion.isEmpty
                            ? 'Sin descripción'
                            : fila.descripcion,
                      ),
                      if (fila.codigoAutomatico)
                        const TextSpan(
                          text: '  código automático',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Tokens.texto2,
                          ),
                        ),
                    ],
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: Tokens.texto,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.only(left: 24),
            child: Text(
              partes.join(' · '),
              style: const TextStyle(fontSize: 11.5, color: Tokens.texto2),
            ),
          ),
          if (fila.errores.isNotEmpty) ...[
            const SizedBox(height: 5),
            for (final error in fila.errores)
              Padding(
                padding: const EdgeInsets.only(left: 24),
                child: Text(
                  '• $error',
                  style: const TextStyle(fontSize: 11, color: Tokens.salio),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _ContadorPreview extends StatelessWidget {
  const _ContadorPreview({required this.texto, required this.color});

  final String texto;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Text(
        texto,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

/// Cuántos productos van guardados.
class _Avance {
  const _Avance(this.hechos, this.total, {this.listo = false});

  final int hechos;
  final int total;
  final bool listo;
}

/// La ventanita que se ve mientras se guardan los productos: cuántos van y
/// cuánto falta, más o menos, según lo que demoraron los primeros.
class _VentanaProgreso extends StatelessWidget {
  const _VentanaProgreso({required this.avance, required this.reloj});

  final ValueListenable<_Avance> avance;
  final Stopwatch reloj;

  static String _falta(_Avance a, Duration pasado) {
    if (a.hechos <= 0) return 'Revisando los datos…';
    if (a.hechos >= a.total) return 'Terminando…';
    final segundos =
        (pasado.inMilliseconds * (a.total - a.hechos) / a.hechos / 1000).ceil();
    if (segundos <= 1) return 'Falta un segundo';
    if (segundos < 60) return 'Falta aprox. $segundos s';
    return 'Falta aprox. ${(segundos / 60).ceil()} min';
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Dialog(
        insetPadding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 380),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
            child: ValueListenableBuilder<_Avance>(
              valueListenable: avance,
              builder: (context, a, _) {
                final fraccion = a.listo
                    ? 1.0
                    : a.total == 0 || a.hechos == 0
                    ? null
                    : a.hechos / a.total;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        SizedBox(
                          width: 22,
                          height: 22,
                          child: a.listo
                              ? const Icon(
                                  Icons.check_circle_rounded,
                                  color: Tokens.entro,
                                  size: 22,
                                )
                              : const CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                  color: Tokens.marca,
                                ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            a.listo
                                ? 'Productos importados'
                                : 'Importando productos',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                              color: Tokens.texto,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(99),
                      child: LinearProgressIndicator(
                        value: fraccion,
                        minHeight: 6,
                        backgroundColor: Tokens.marcaSuave,
                        color: a.listo ? Tokens.entro : Tokens.marca,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${Formato.entero(a.hechos)} de '
                            '${Formato.entero(a.total)}',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: Tokens.texto,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                        Text(
                          a.listo ? 'Listo' : _falta(a, reloj.elapsed),
                          style: const TextStyle(
                            fontSize: 12,
                            color: Tokens.texto2,
                          ),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
