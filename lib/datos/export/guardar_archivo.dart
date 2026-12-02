import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'abrir_archivo.dart';

/// Guarda un archivo en Documentos\Mi Caja y, en el escritorio, lo abre con
/// su programa (Excel, para un .xlsx).
///
/// Nunca pisa otro con el mismo nombre: si ya hay una «Plantilla de
/// productos.xlsx» que alguien llenó, la nueva sale como «Plantilla de
/// productos (2).xlsx».
Future<({String ruta, bool abierto})> guardarYAbrir(
  Uint8List bytes,
  String nombre,
) async {
  final documentos = await getApplicationDocumentsDirectory();
  final carpeta = Directory(p.join(documentos.path, 'Mi Caja'));
  if (!await carpeta.exists()) await carpeta.create(recursive: true);
  final base = p.basenameWithoutExtension(nombre);
  final extension = p.extension(nombre);
  var archivo = File(p.join(carpeta.path, nombre));
  for (var n = 2; await archivo.exists(); n++) {
    archivo = File(p.join(carpeta.path, '$base ($n)$extension'));
  }
  await archivo.writeAsBytes(bytes);
  final escritorio = Platform.isWindows || Platform.isMacOS || Platform.isLinux;
  final abierto = escritorio && await abrirArchivo(archivo.path);
  return (ruta: archivo.path, abierto: abierto);
}
