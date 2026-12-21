import 'place.dart';
import 'theft.dart';
import 'tracker.dart';

enum VoiceLanguage { wolof, french }

/// Phrase dite à voix haute, dans les deux langues.
class Phrase {
  const Phrase({required this.wolof, required this.french});

  final String wolof;
  final String french;

  String inLanguage(VoiceLanguage language) =>
      language == VoiceLanguage.wolof ? wolof : french;
}

/// Textes wolof provisoires : à faire relire et enregistrer par un locuteur
/// natif avant toute mise en service.
Phrase alertPhrase(Tracker tracker, AlertKind kind, {String? zone}) =>
    switch (kind) {
  AlertKind.leftZone => Phrase(
    wolof:
        '${tracker.type.wolof} génn ${tracker.type.plural ? 'nañu' : 'na'} ci zone bi.',
    french: zone == null
        ? '${tracker.name} est sorti de la zone.'
        : '${tracker.name} est sorti de « $zone ».',
  ),
  AlertKind.enteredZone => Phrase(
    wolof:
        '${tracker.type.wolof} dugg ${tracker.type.plural ? 'nañu' : 'na'} '
        'ci bërëb bu ñu tere.',
    french: zone == null
        ? '${tracker.name} est entré dans une zone interdite.'
        : '${tracker.name} est entré dans « $zone ».',
  ),
  AlertKind.sos => Phrase(
    wolof: 'Dimbali ma! ${tracker.type.wolof}.',
    french: 'Appel au secours : ${tracker.name}.',
  ),
  AlertKind.nightMovement => Phrase(
    wolof:
        '${tracker.type.wolof} dafa${tracker.type.plural ? ' ñu' : ''} '
        'yëngu ci guddi gi.',
    french: '${tracker.name} se déplace pendant la nuit.',
  ),
  AlertKind.speeding => Phrase(
    wolof:
        '${tracker.type.wolof} dafa${tracker.type.plural ? ' ñu' : ''} '
        'dem gaaw lool : xool bu baax.',
    french: '${tracker.name} va trop vite : il est peut-être dans un véhicule.',
  ),
  AlertKind.arrived => Phrase(
    wolof: '${tracker.type.wolof} àgg ${tracker.type.plural ? 'nañu' : 'na'}.',
    french: zone == null
        ? '${tracker.name} est arrivé.'
        : '${tracker.name} est arrivé à « $zone ».',
  ),
  AlertKind.immobile => Phrase(
    wolof: '${tracker.type.wolof} yëngoowul lu yàgg : xool ko.',
    french: '${tracker.name} ne bouge plus depuis longtemps : allez voir.',
  ),
  AlertKind.isolated => Phrase(
    wolof: '${tracker.type.wolof} dafa sore ak ñeneen ñi.',
    french: '${tracker.name} s’est écarté du troupeau.',
  ),
  AlertKind.silent => Phrase(
    wolof: '${tracker.type.wolof} : dara dikkul ci jamono ji.',
    french: '${tracker.name} ne donne plus de nouvelles.',
  ),
  AlertKind.lowBattery => Phrase(
    wolof: 'Batri bu ${tracker.type.wolof} dafa bëgg a jeex.',
    french: 'La batterie de ${tracker.name} est presque vide.',
  ),
  AlertKind.notReturned => Phrase(
    wolof:
        '${tracker.type.wolof} dellusiwul${tracker.type.plural ? ' ñu' : ''} '
        'ba léegi.',
    french: '${tracker.name} n’est pas rentré à l’heure prévue.',
  ),
};

/// Vol signalé par un éleveur voisin. Wolof à faire relire.
Phrase communityPhrase(CommunityAlert alert) {
  final km = alert.distanceKm.round();
  return Phrase(
    wolof:
        'Ñu sàcc ${alert.label} fu sore $km kilomeetar'
        '${alert.heading == null ? '' : ', ñu jëm ${alert.heading}'}.',
    french: alert.french,
  );
}

Phrase positionPhrase(Tracker tracker, NearbyPlace near) {
  final verb = tracker.type.plural ? 'ñu ngi' : 'mu ngi';
  final where = near.distanceKm < 5
      ? 'ci wetu ${near.place.shortName}'
      : 'ci diggante ${near.distanceKm.round()} km ak ${near.place.shortName}';
  return Phrase(
    wolof: '${tracker.type.wolof} $verb $where.',
    french: '${tracker.name} est ${near.description}.',
  );
}
