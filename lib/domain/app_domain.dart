import 'tracker.dart';

/// Domaine d'utilisation, choisi à l'entrée de l'application.
///
/// Il adapte le vocabulaire, les types proposés et l'accueil ; le moteur de
/// suivi (positions, zones, alertes, partage) reste le même pour tous.
enum AppDomain {
  elevage(
    label: 'Élevage',
    wolof: 'Sàmm',
    tagline: 'Troupeaux, animaux, bergers : vol, divagation, animal perdu.',
    types: [
      TrackerType.cattle,
      TrackerType.animal,
      TrackerType.person,
      TrackerType.moto,
    ],
    listTitle: 'Mes troupeaux',
    addLabel: 'Ajouter un troupeau',
    emptyText:
        'Aucun troupeau suivi pour l’instant. Le téléphone du berger suffit '
        'pour commencer ; un collier GPS viendra ensuite.',
    nameHint: 'Troupeau de Modou',
    allowedZone: 'Pâturage',
    forbiddenZone: 'Champ interdit',
  ),
  peche(
    label: 'Pêche',
    wolof: 'Napp',
    tagline: 'Pirogues et pêcheurs : retour au quai, SOS en mer.',
    types: [TrackerType.boat, TrackerType.person],
    listTitle: 'Mes pirogues',
    addLabel: 'Ajouter une pirogue',
    emptyText:
        'Aucune pirogue suivie. Le téléphone d’un pêcheur à bord suffit '
        'pour commencer.',
    nameHint: 'Pirogue Yaay Fatou',
    allowedZone: 'Quai',
    forbiddenZone: 'Zone interdite',
  ),
  famille(
    label: 'Famille',
    wolof: 'Njaboot',
    tagline: 'Enfants, parents âgés : arrivé, parti, SOS. Avec leur accord.',
    types: [TrackerType.person, TrackerType.car, TrackerType.moto],
    listTitle: 'Ma famille',
    addLabel: 'Ajouter un proche',
    emptyText:
        'Personne n’est suivi pour l’instant. Chaque proche doit être '
        'informé et d’accord.',
    nameHint: 'Awa',
    allowedZone: 'Lieu sûr',
    forbiddenZone: 'Lieu à éviter',
  ),
  transport(
    label: 'Transport et flotte',
    wolof: 'Yóbbu',
    tagline: 'Motos Jakarta, taxis, camions, livreurs, colis.',
    types: [
      TrackerType.moto,
      TrackerType.car,
      TrackerType.truck,
      TrackerType.parcel,
      TrackerType.person,
    ],
    listTitle: 'Mes véhicules',
    addLabel: 'Ajouter un véhicule',
    emptyText:
        'Aucun véhicule suivi. Commencez par suivre ce téléphone : c’est '
        'gratuit et sans matériel.',
    nameHint: 'Jakarta de Modou',
    allowedZone: 'Zone de travail',
    forbiddenZone: 'Zone interdite',
  ),
  agriculture(
    label: 'Agriculture',
    wolof: 'Mbay',
    tagline: 'Engins, ouvriers et parcelles de l’exploitation.',
    types: [
      TrackerType.tractor,
      TrackerType.truck,
      TrackerType.person,
      TrackerType.cattle,
    ],
    listTitle: 'Mon exploitation',
    addLabel: 'Ajouter un engin',
    emptyText:
        'Rien n’est suivi pour l’instant. Commencez par un tracteur ou le '
        'téléphone d’un chef d’équipe.',
    nameHint: 'Tracteur du champ nord',
    allowedZone: 'Parcelle',
    forbiddenZone: 'Zone interdite',
  );

  const AppDomain({
    required this.label,
    required this.wolof,
    required this.tagline,
    required this.types,
    required this.listTitle,
    required this.addLabel,
    required this.emptyText,
    required this.nameHint,
    required this.allowedZone,
    required this.forbiddenZone,
  });

  final String label;

  /// Nom en wolof, affiché sous le nom français sur l'écran de choix.
  final String wolof;
  final String tagline;

  /// Types proposés en premier à l'ajout ; les autres restent accessibles.
  final List<TrackerType> types;
  final String listTitle;
  final String addLabel;
  final String emptyText;
  final String nameHint;

  /// Nom d'une zone autorisée (alerte à la sortie) dans ce domaine.
  final String allowedZone;

  /// Nom d'une zone interdite (alerte à l'entrée) dans ce domaine.
  final String forbiddenZone;

  /// Prévenir aussi à l'arrivée, par défaut : retour au quai, arrivée à
  /// l'école.
  bool get notifiesArrival =>
      this == AppDomain.famille || this == AppDomain.peche;

  TrackerType get defaultType => types.first;

  static AppDomain? tryParse(String? value) {
    for (final domain in values) {
      if (domain.name == value) return domain;
    }
    return null;
  }
}
