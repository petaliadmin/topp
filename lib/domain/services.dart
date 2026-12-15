import 'tracker.dart';

/// Numéro WhatsApp du service client, donné à la compilation :
/// `flutter build apk --dart-define=TOPP_SERVICE_PHONE=+221…`.
/// Vide : la personne choisit elle-même à qui envoyer la demande.
const servicePhone = String.fromEnvironment('TOPP_SERVICE_PHONE');

/// Dépannage sur la route. Les textes wolof seront ajoutés au lot 5,
/// après relecture par un locuteur natif.
enum Assistance {
  tow('Remorquage', 'Le véhicule ne roule plus, il faut le remorquer.'),
  fuel('Carburant', 'Panne sèche : il faut apporter du carburant.'),
  puncture('Crevaison', 'Pneu crevé : il faut réparer ou changer la roue.'),
  battery('Batterie', 'Batterie à plat : il faut démarrer ou la changer.'),
  mechanic('Mécanicien', 'Panne moteur ou autre : il faut un mécanicien.'),
  other('Autre', 'Autre problème sur la route.');

  const Assistance(this.label, this.need);

  final String label;

  /// Phrase courte qui dit au dépanneur ce qu'il faut apporter.
  final String need;

  /// Ce qu'on demande en plus, pour que le dépanneur vienne équipé.
  String get detailHint => switch (this) {
    Assistance.fuel => 'Essence ou gasoil ? Combien de litres ?',
    Assistance.puncture => 'Avez-vous une roue de secours ?',
    Assistance.tow => 'Jusqu’où faut-il remorquer ?',
    _ => 'Ce qui s’est passé, en quelques mots',
  };
}

/// Ce qui peut être dépanné : pas une personne, un troupeau ni un colis.
bool canBeTowed(TrackerType type) => switch (type) {
  TrackerType.moto ||
  TrackerType.car ||
  TrackerType.truck ||
  TrackerType.tractor => true,
  _ => false,
};

/// Lieu où envoyer l'aide : repère lisible et lien de carte.
class HelpPlace {
  const HelpPlace({required this.description, required this.fix});

  final String description;
  final Fix fix;

  String get mapUrl {
    final lat = fix.lat.toStringAsFixed(5), lng = fix.lng.toStringAsFixed(5);
    return 'https://maps.google.com/?q=$lat,$lng';
  }
}

String assistanceMessage({
  required Assistance kind,
  required String vehicle,
  HelpPlace? place,
  String details = '',
}) => [
  'Topp – demande de dépannage : ${kind.label}',
  kind.need,
  'Véhicule : $vehicle',
  if (place != null) ...[
    'Lieu : ${place.description}',
    'Carte : ${place.mapUrl}',
  ] else
    'Lieu : position inconnue, je vous l’explique par téléphone.',
  if (details.trim().isNotEmpty) 'Précisions : ${details.trim()}',
].join('\n');

/// Boîtiers proposés à la vente. Les prix dépendent du fournisseur :
/// on demande un devis, Topp n'affiche aucun prix inventé.
enum GpsOffer {
  moto(
    'Traceur moto',
    'Petit boîtier étanche, caché sous la selle.',
    TrackerType.moto,
  ),
  car(
    'Traceur voiture',
    'Branché sur la batterie, invisible de l’extérieur.',
    TrackerType.car,
  ),
  truck(
    'Traceur camion et flotte',
    'Boîtier professionnel, suivi de plusieurs véhicules.',
    TrackerType.truck,
  ),
  personal(
    'Traceur de poche',
    'Pour un colis, un sac ou une pirogue. Sur batterie.',
    TrackerType.parcel,
  );

  const GpsOffer(this.label, this.pitch, this.type);

  final String label;
  final String pitch;
  final TrackerType type;
}

String quoteMessage(GpsOffer offer, {int quantity = 1, String city = ''}) => [
  'Topp – demande de devis : ${offer.label}',
  'Quantité : $quantity',
  if (city.trim().isNotEmpty) 'Ville : ${city.trim()}',
  'Pouvez-vous me donner le prix, avec et sans pose ?',
].join('\n');

/// Pose d'un boîtier par un technicien.
String installationMessage({
  required TrackerType vehicle,
  required String city,
  String when = '',
  bool hasDevice = false,
}) => [
  'Topp – demande d’installation',
  'Véhicule : ${vehicle.label}',
  'Ville ou quartier : ${city.trim()}',
  if (hasDevice) 'J’ai déjà le boîtier.' else 'Il me faut aussi le boîtier.',
  if (when.trim().isNotEmpty) 'Quand : ${when.trim()}',
].join('\n');

/// Entretien et démarches, sur rendez-vous. Aucun prix affiché :
/// le prestataire répond à la demande.
enum CarService {
  maintenance(
    'Vidange et entretien',
    'Vidange, filtres, freins, révision.',
    'Kilométrage, ce qu’il faut faire',
  ),
  wash(
    'Lavage',
    'Lavage intérieur et extérieur, à domicile ou en station.',
    'À domicile ? Quel jour ?',
  ),
  insurance(
    'Assurance',
    'Devis d’assurance ou renouvellement.',
    'Date de fin de l’assurance actuelle',
  ),
  inspection(
    'Visite technique',
    'Préparer le véhicule et prendre rendez-vous.',
    'Date limite de la visite',
  ),
  tires(
    'Pneus neufs',
    'Achat et montage de pneus.',
    'Taille du pneu, inscrite sur le flanc',
  ),
  parts(
    'Pièces détachées',
    'Trouver une pièce pour votre véhicule.',
    'Pièce, marque et modèle du véhicule',
  );

  const CarService(this.label, this.pitch, this.detailHint);

  final String label;
  final String pitch;
  final String detailHint;
}

String carServiceMessage({
  required CarService service,
  required String vehicle,
  required String city,
  String details = '',
}) => [
  'Topp – demande : ${service.label}',
  'Véhicule : $vehicle',
  'Ville ou quartier : ${city.trim()}',
  if (details.trim().isNotEmpty) 'Précisions : ${details.trim()}',
].join('\n');
