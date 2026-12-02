/// El texto con el que se busca: en minúsculas, sin tildes y con un solo
/// espacio entre palabras. Así «Azúcar  RUBIA» se encuentra escribiendo
/// «azucar rubia», y «Piña» escribiendo «pina».
String paraBuscar(String texto) {
  final salida = StringBuffer();
  var espacio = false;
  for (final letra in texto.toLowerCase().runes) {
    if (letra == 0x20 || letra == 0x09 || letra == 0x0A || letra == 0xA0) {
      espacio = salida.isNotEmpty;
      continue;
    }
    if (espacio) {
      salida.write(' ');
      espacio = false;
    }
    salida.writeCharCode(_sinTilde[letra] ?? letra);
  }
  return salida.toString();
}

/// Las palabras de lo que se escribió en el buscador, ya preparadas.
List<String> palabrasDe(String consulta) => [
  for (final p in paraBuscar(consulta).split(' '))
    if (p.isNotEmpty) p,
];

/// Si `clave` (de [paraBuscar]) tiene todas las palabras, en cualquier
/// orden: «arroz 5» encuentra «Arroz Costeño 5 kg».
bool coincide(String clave, List<String> palabras) {
  for (final p in palabras) {
    if (!clave.contains(p)) return false;
  }
  return true;
}

const _sinTilde = {
  0xE1: 0x61, // á
  0xE0: 0x61, // à
  0xE4: 0x61, // ä
  0xE2: 0x61, // â
  0xE9: 0x65, // é
  0xE8: 0x65, // è
  0xEB: 0x65, // ë
  0xEA: 0x65, // ê
  0xED: 0x69, // í
  0xEC: 0x69, // ì
  0xEF: 0x69, // ï
  0xEE: 0x69, // î
  0xF3: 0x6F, // ó
  0xF2: 0x6F, // ò
  0xF6: 0x6F, // ö
  0xF4: 0x6F, // ô
  0xFA: 0x75, // ú
  0xF9: 0x75, // ù
  0xFC: 0x75, // ü
  0xFB: 0x75, // û
  0xF1: 0x6E, // ñ
};
