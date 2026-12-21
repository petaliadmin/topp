import 'dart:convert';

import 'protocol.dart';
import 'tracker.dart';

/// Opérateurs mobiles au Sénégal. Seul l'APN d'Orange est confirmé par une
/// source publique ; pour les autres, l'utilisateur le demande à l'opérateur
/// plutôt que de se fier à une valeur devinée.
enum MobileOperator {
  orange('Orange', 'internet'),
  yas('Yas (ex-Free)', null),
  expresso('Expresso', null),
  other('Autre', null);

  const MobileOperator(this.label, this.apn);

  final String label;

  /// Point d'accès internet connu, ou null s'il faut le demander.
  final String? apn;
}

/// Fréquence d'envoi des positions : compromis entre précision et batterie.
enum ReportRate {
  eco(300, 'Économie', 'Toutes les 5 minutes : la batterie tient des semaines'),
  normal(60, 'Normal', 'Chaque minute'),
  tight(20, 'Serré', 'Toutes les 20 secondes : pour un véhicule, batterie '
      'du véhicule conseillée');

  const ReportRate(this.seconds, this.label, this.detail);

  final int seconds;
  final String label;
  final String detail;

  /// Les colliers et colis vivent sur batterie (souvent solaire) : économie.
  static ReportRate suggestedFor(TrackerType type) => switch (type) {
    TrackerType.cattle ||
    TrackerType.animal ||
    TrackerType.parcel => ReportRate.eco,
    _ => ReportRate.normal,
  };
}

/// Un SMS à envoyer au boîtier, avec ce qu'il fait et la réponse attendue.
class SetupCommand {
  const SetupCommand(this.text, this.purpose, {this.reply});

  final String text;
  final String purpose;

  /// Réponse du boîtier quand tout va bien (null : variable selon modèle).
  final String? reply;
}

/// Réglages saisis par l'utilisateur, d'où sont tirés les SMS.
class DeviceSetup {
  const DeviceSetup({
    required this.protocol,
    required this.host,
    required this.apn,
    required this.rate,
    String? password,
    this.newPassword,
  }) : _password = password;

  final LinkProtocol protocol;
  final String host;
  final String apn;
  final ReportRate rate;
  final String? _password;

  /// Nouveau mot de passe : sans lui, quiconque connaît le numéro de la puce
  /// peut détourner le boîtier vers un autre serveur par simple SMS.
  final String? newPassword;

  /// Mot de passe d'usine des boîtiers qui en ont un.
  static String? factoryPassword(LinkProtocol protocol) => switch (protocol) {
    LinkProtocol.h02 => '0000',
    LinkProtocol.gps103 => '123456',
    _ => null,
  };

  /// Longueur imposée par le boîtier (null : pas de mot de passe géré ici).
  static int? passwordLength(LinkProtocol protocol) =>
      factoryPassword(protocol)?.length;

  String get password => _password ?? factoryPassword(protocol) ?? '';

  bool get usesSms => commands.isNotEmpty;

  /// Message d'erreur à montrer, ou null si les SMS peuvent partir.
  String? get problem {
    if (!usesSms) return null;
    if (!RegExp(r'^[A-Za-z0-9._-]{1,63}$').hasMatch(apn)) {
      return apn.isEmpty
          ? 'Indiquez le point d’accès internet (APN) de la puce.'
          : 'APN invalide : lettres, chiffres, point ou tiret seulement.';
    }
    final length = passwordLength(protocol);
    if (length != null) {
      final digits = RegExp('^\\d{$length}\$');
      if (!digits.hasMatch(password)) {
        return 'Le mot de passe du boîtier fait $length chiffres.';
      }
      final next = newPassword;
      if (next != null) {
        if (!digits.hasMatch(next)) {
          return 'Le nouveau mot de passe doit faire $length chiffres.';
        }
        if (next == factoryPassword(protocol) || next == password) {
          return 'Choisissez un mot de passe différent de l’actuel.';
        }
      }
    }
    return null;
  }

  static bool _isIp(String host) =>
      RegExp(r'^\d{1,3}(\.\d{1,3}){3}$').hasMatch(host);

  static int _clamp(int value, int min, int max) =>
      value < min ? min : (value > max ? max : value);

  /// SMS dans l'ordre d'envoi. Le changement de mot de passe vient en
  /// dernier : les commandes précédentes utilisent l'ancien.
  List<SetupCommand> get commands {
    final port = protocol.port;
    final seconds = rate.seconds;
    final pwd = password;
    final next = newPassword;
    return switch (protocol) {
      LinkProtocol.gt06 => [
        SetupCommand('APN,$apn#', 'Internet de la puce', reply: 'OK'),
        SetupCommand(
          'SERVER,${_isIp(host) ? 0 : 1},$host,$port,0#',
          'Adresse du serveur Topp',
          reply: 'OK',
        ),
        const SetupCommand('GMT,E,0,0#', 'Heure universelle', reply: 'OK'),
        SetupCommand(
          // T1 en marche, T2 à l'arrêt (cas des colliers, sans contact).
          'TIMER,${_clamp(seconds, 10, 60)},${_clamp(seconds, 10, 1800)}#',
          'Fréquence d’envoi',
          reply: 'OK',
        ),
        const SetupCommand('RESET#', 'Redémarrage pour tout appliquer'),
      ],
      LinkProtocol.h02 => [
        SetupCommand('710$pwd', 'Mode internet (GPRS)', reply: 'SET OK'),
        SetupCommand('803$pwd $apn', 'Internet de la puce', reply: 'SET OK'),
        SetupCommand(
          '804$pwd $host $port',
          'Adresse du serveur Topp',
          reply: 'SET OK',
        ),
        SetupCommand(
          '805$pwd ${_clamp(seconds, 10, 18000)}',
          'Fréquence d’envoi',
          reply: 'SET OK',
        ),
        SetupCommand('896${pwd}E00', 'Heure universelle', reply: 'SET OK'),
        if (next != null)
          SetupCommand(
            '777$next$pwd',
            'Nouveau mot de passe',
            reply: 'SET OK',
          ),
      ],
      LinkProtocol.gps103 => [
        SetupCommand('apn$pwd $apn', 'Internet de la puce', reply: 'APN OK'),
        SetupCommand(
          'adminip$pwd $host $port',
          'Adresse du serveur Topp',
          reply: 'adminip OK',
        ),
        SetupCommand('time zone$pwd 0', 'Heure universelle', reply: 'time OK'),
        SetupCommand('gprs$pwd', 'Mode internet (GPRS)'),
        SetupCommand(
          seconds < 1000
              ? 'fix${seconds.toString().padLeft(3, '0')}s***n$pwd'
              : 'fix${(seconds ~/ 60).toString().padLeft(3, '0')}m***n$pwd',
          'Fréquence d’envoi',
        ),
        if (next != null)
          SetupCommand(
            'password$pwd $next',
            'Nouveau mot de passe',
            reply: 'password OK',
          ),
      ],
      // Sans identifiant SMS défini, la commande commence par deux espaces.
      LinkProtocol.teltonika => [
        SetupCommand(
          '  setparam 2001:$apn;2004:$host;2005:$port;2006:0',
          'Internet de la puce et serveur Topp',
          reply: 'New value',
        ),
      ],
      LinkProtocol.phone || LinkProtocol.jt808 || LinkProtocol.osmand =>
        const [],
    };
  }
}

/// Où en est la liaison avec le boîtier, vue depuis le serveur.
enum DeviceLinkState {
  waiting('En attente du boîtier', 'Il n’a pas encore joint le serveur.'),
  connectedNoFix(
    'Boîtier connecté',
    'Il attend le signal GPS : placez-le dehors, ciel dégagé, quelques '
        'minutes.',
  ),
  working('Positions reçues', 'Le boîtier fonctionne.'),
  silent(
    'Boîtier muet',
    'Plus de nouvelles depuis un moment : batterie, crédit ou couverture '
        'réseau ?',
  );

  const DeviceLinkState(this.title, this.detail);

  final String title;
  final String detail;

  static DeviceLinkState of({
    required DateTime? seenAt,
    required DateTime? lastFixAt,
    required DateTime now,
  }) {
    final latest = [?seenAt, ?lastFixAt]
        .fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);
    if (latest == null) return DeviceLinkState.waiting;
    if (now.difference(latest) > const Duration(hours: 1)) {
      return DeviceLinkState.silent;
    }
    final freshFix =
        lastFixAt != null &&
        now.difference(lastFixAt) <= const Duration(hours: 1);
    return freshFix ? DeviceLinkState.working : DeviceLinkState.connectedNoFix;
  }
}

/// Ce que l'utilisateur a saisi pour un boîtier, pour le régler à nouveau
/// plus tard sans tout retaper. Gardé sur le téléphone, jamais envoyé.
class DeviceProfile {
  const DeviceProfile({
    this.sim = '',
    this.operator = MobileOperator.orange,
    this.apn = '',
    this.rate,
    this.password,
  });

  final String sim;
  final MobileOperator operator;
  final String apn;
  final ReportRate? rate;

  /// Mot de passe actuel du boîtier (après changement), s'il en a un.
  final String? password;

  Map<String, dynamic> toJson() => {
    'sim': sim,
    'operator': operator.name,
    'apn': apn,
    'rate': ?rate?.name,
    'password': ?password,
  };

  static DeviceProfile? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    return DeviceProfile(
      sim: json['sim'] as String? ?? '',
      operator:
          MobileOperator.values.asNameMap()[json['operator']] ??
          MobileOperator.other,
      apn: json['apn'] as String? ?? '',
      rate: ReportRate.values.asNameMap()[json['rate']],
      password: json['password'] as String?,
    );
  }

  static Map<String, DeviceProfile> decodeAll(String? source) {
    if (source == null || source.isEmpty) return const {};
    try {
      final map = jsonDecode(source);
      if (map is! Map<String, dynamic>) return const {};
      return {
        for (final MapEntry(:key, :value) in map.entries)
          if (fromJson(value) case final profile?) key: profile,
      };
    } on FormatException {
      return const {};
    }
  }

  static String encodeAll(Map<String, DeviceProfile> profiles) => jsonEncode({
    for (final MapEntry(:key, :value) in profiles.entries) key: value.toJson(),
  });
}
