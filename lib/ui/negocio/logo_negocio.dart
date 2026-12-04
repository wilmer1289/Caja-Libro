import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

/// El logo como se guarda: en PNG y de hasta [ladoMaximo] píxeles por lado.
///
/// En el papel ocupa 60 puntos, unos 2 cm: con 360 píxeles sale nítido al
/// imprimir y en la base pesa poco, aunque se haya elegido una foto grande.
class LogoNegocio {
  LogoNegocio._();

  static const ladoMaximo = 360;

  static Future<Uint8List> preparar(Uint8List original) async {
    final ui.Codec codec;
    try {
      codec = await ui.instantiateImageCodec(original);
    } catch (_) {
      throw const FormatException(
        'Ese archivo no es una imagen que se pueda leer. Usa el logo en PNG '
        'o JPG.',
      );
    }
    final primero = await codec.getNextFrame();
    final ancho = primero.image.width;
    final alto = primero.image.height;
    primero.image.dispose();
    codec.dispose();

    // Sólo se achica: una imagen chica se deja como está.
    final escala = math.min(1.0, ladoMaximo / math.max(ancho, alto));
    final chico = await ui.instantiateImageCodec(
      original,
      targetWidth: math.max(1, (ancho * escala).round()),
      targetHeight: math.max(1, (alto * escala).round()),
    );
    final cuadro = await chico.getNextFrame();
    final datos = await cuadro.image.toByteData(format: ui.ImageByteFormat.png);
    cuadro.image.dispose();
    chico.dispose();
    if (datos == null) {
      throw const FormatException(
        'No se pudo preparar la imagen. Prueba con otra.',
      );
    }
    return datos.buffer.asUint8List(datos.offsetInBytes, datos.lengthInBytes);
  }
}
