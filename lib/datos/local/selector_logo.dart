import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';

/// De dónde sale el logo del negocio: la galería del celular o un archivo
/// de la computadora.
///
/// Se puede reemplazar en las pruebas, donde no hay galería ni diálogo de
/// archivos.
abstract class SelectorLogo {
  static SelectorLogo instancia = SelectorLogoDelSistema();

  /// Los bytes de la imagen elegida, o null si no se eligió nada.
  Future<Uint8List?> elegir();

  /// Más pesada que esto no es un logo: es una foto sin achicar.
  static const maximoBytes = 10 * 1024 * 1024;
}

class SelectorLogoDelSistema implements SelectorLogo {
  @override
  Future<Uint8List?> elegir() async {
    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      final foto = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1200,
        maxHeight: 1200,
      );
      return foto == null ? null : _leer(foto);
    }
    final archivo = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(
          label: 'Logo (imagen)',
          extensions: ['png', 'jpg', 'jpeg', 'webp'],
          mimeTypes: ['image/png', 'image/jpeg', 'image/webp'],
          uniformTypeIdentifiers: ['public.image'],
          webWildCards: ['image/*'],
        ),
      ],
      confirmButtonText: 'Elegir',
    );
    return archivo == null ? null : _leer(archivo);
  }

  static Future<Uint8List> _leer(XFile archivo) async {
    final bytes = await archivo.readAsBytes();
    if (bytes.length > SelectorLogo.maximoBytes) {
      throw const FormatException(
        'La imagen pesa más de 10 MB. Elige una más liviana, como el logo en '
        'PNG o JPG.',
      );
    }
    return bytes;
  }
}
