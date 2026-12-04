import '../../dominio/usuario.dart';
import 'autenticador.dart';

/// Entra con los usuarios que crea el administrador, guardados en la base
/// del equipo con la huella de su contraseña.
///
/// La primera vez está la cuenta de fábrica, «usuario» con «usuario123»: la
/// misma con que se entraba antes, que pasa a ser el administrador.
class AutenticadorUsuarios implements Autenticador {
  const AutenticadorUsuarios(this._verificar);

  /// Devuelve la cuenta si el usuario existe y la contraseña coincide.
  final Future<Usuario?> Function(String usuario, String clave) _verificar;

  @override
  Future<ResultadoEntrada> entrar({
    required String usuario,
    required String clave,
  }) async {
    final Usuario? cuenta;
    try {
      cuenta = await _verificar(usuario, clave);
    } catch (e) {
      return EntradaFallida('No pudimos revisar tu usuario. $e');
    }
    // Un solo mensaje para el usuario que no existe y la clave mala, a
    // propósito: decir "ese usuario no existe" le confirmaría a cualquiera
    // qué cuentas hay.
    if (cuenta == null) {
      return const EntradaFallida('Usuario o contraseña incorrectos');
    }
    // Quien llega acá ya escribió la contraseña correcta: a él sí se le
    // puede decir por qué no entra.
    if (!cuenta.activo) {
      return const EntradaFallida(
        'Tu usuario está desactivado. Habla con el administrador.',
      );
    }
    return EntradaOk(cuenta.nombre, cuenta: cuenta);
  }
}
