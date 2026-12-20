/// Numéro de mobile sénégalais au format international : `+2217XXXXXXXX`.
///
/// Accepte les écritures courantes : « 77 123 45 67 », « 771234567 »,
/// « +221 77 123 45 67 » ou « 00221771234567 ». Renvoie `null` sinon.
String? normalizeSenegalMobile(String input) {
  var digits = input.replaceAll(RegExp(r'[\s.\-()]'), '');
  if (digits.startsWith('+')) {
    digits = digits.substring(1);
  } else if (digits.startsWith('00')) {
    digits = digits.substring(2);
  }
  if (digits.length == 12 && digits.startsWith('221')) {
    digits = digits.substring(3);
  }
  // Les mobiles commencent par 7 et comptent 9 chiffres.
  return RegExp(r'^7\d{8}$').hasMatch(digits) ? '+221$digits' : null;
}

/// « +221 77 123 45 67 », pour l'affichage.
String formatSenegalMobile(String international) {
  final d = international.replaceFirst('+221', '');
  if (d.length != 9) return international;
  return '+221 ${d.substring(0, 2)} ${d.substring(2, 5)} '
      '${d.substring(5, 7)} ${d.substring(7)}';
}
