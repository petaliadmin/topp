/// Famille d'identifiant demandée à l'utilisateur.
enum IdentifierKind { imei, serial, devEui, generated }

/// Protocoles pris en charge. Les ports sont ceux de Traccar par défaut.
enum LinkProtocol {
  phone(
    'Ce téléphone Android',
    'Aucun matériel à acheter',
    5055,
    IdentifierKind.generated,
  ),
  gt06(
    'Concox, Jimi et clones GT06',
    'Boîtier moto ou voiture',
    5023,
    IdentifierKind.imei,
  ),
  h02(
    'SinoTrack ST-901 (H02)',
    'Petit boîtier étanche pour moto',
    5013,
    IdentifierKind.serial,
  ),
  gps103(
    'Coban TK103, TK303',
    'Boîtier voiture classique',
    5001,
    IdentifierKind.imei,
  ),
  teltonika(
    'Teltonika FMB',
    'Boîtier professionnel pour flottes',
    5027,
    IdentifierKind.imei,
  ),
  jt808(
    'Boîtier JT/T 808',
    'Traceurs 4G et caméras',
    5015,
    IdentifierKind.serial,
  ),
  osmand(
    'Autre téléphone ou balise HTTP',
    'Traccar Client, OsmAnd, LoRa, satellite',
    5055,
    IdentifierKind.serial,
  );

  const LinkProtocol(this.label, this.hint, this.port, this.identifierKind);

  final String label;
  final String hint;
  final int port;
  final IdentifierKind identifierKind;

  /// SMS qui orientent le boîtier vers le serveur, avec les mots de passe
  /// d'usine. À vérifier avec la notice : ils varient selon le micrologiciel.
  List<String> setupSms({required String apn, required String host}) =>
      switch (this) {
        gt06 => ['APN,$apn#', 'SERVER,1,$host,$port,0#', 'TIMER,30,300#'],
        h02 => ['8030000 $apn', '8040000 $host $port', '8050000 30'],
        gps103 => [
          'begin123456',
          'apn123456 $apn',
          'adminip123456 $host $port',
          'fix030s***n123456',
        ],
        teltonika => [
          '  setparam 2001:$apn;2004:$host;2005:$port;2006:0',
        ],
        phone || jt808 || osmand => const [],
      };
}

/// Contrôle de Luhn : détecte la plupart des fautes de saisie d'un IMEI.
bool isValidImei(String value) {
  if (!RegExp(r'^\d{15}$').hasMatch(value)) return false;
  var sum = 0;
  for (var i = 0; i < 15; i++) {
    var digit = int.parse(value[i]);
    if (i.isOdd) {
      digit *= 2;
      if (digit > 9) digit -= 9;
    }
    sum += digit;
  }
  return sum % 10 == 0;
}

bool isValidIdentifier(IdentifierKind kind, String value) => switch (kind) {
  IdentifierKind.imei => isValidImei(value),
  IdentifierKind.serial => RegExp(r'^[A-Za-z0-9_-]{4,32}$').hasMatch(value),
  IdentifierKind.devEui => RegExp(r'^[0-9A-Fa-f]{16}$').hasMatch(value),
  IdentifierKind.generated => value.isNotEmpty,
};
