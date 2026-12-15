import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Ce que Topp sait des réglages du téléphone qui peuvent couper le suivi.
@immutable
class PhoneStatus {
  const PhoneStatus({
    required this.sdk,
    required this.manufacturer,
    required this.notificationsAllowed,
    required this.batteryOptimized,
  });

  final int sdk;
  final String manufacturer;
  final bool notificationsAllowed;

  /// Vrai si Android peut endormir Topp pour économiser la batterie.
  final bool batteryOptimized;

  /// Vrai si rien, côté réglages, ne menace le suivi.
  bool get allGood => notificationsAllowed && !batteryOptimized;
}

/// Pont vers MainActivity.kt. Hors Android (tests), tout répond « rien ».
class PhoneSystem {
  const PhoneSystem();

  static const _channel = MethodChannel('sn.topp.app/system');

  Future<T?> _call<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      debugPrint('Réglage du téléphone illisible : $e');
      return null;
    }
  }

  Future<PhoneStatus?> status() async {
    final map = await _call<Map<Object?, Object?>>('status');
    if (map == null) return null;
    return PhoneStatus(
      sdk: map['sdk'] as int? ?? 0,
      manufacturer: map['manufacturer'] as String? ?? '',
      notificationsAllowed: map['notificationsAllowed'] == true,
      batteryOptimized: map['batteryOptimized'] == true,
    );
  }

  /// Demande l'accord (Android 13 et plus). Renvoie vrai s'il est donné.
  Future<bool> requestNotifications() async =>
      await _call<bool>('requestNotifications') ?? true;

  Future<void> openBatterySettings() => _call<bool>('openBatterySettings');

  Future<void> openNotificationSettings() =>
      _call<bool>('openNotificationSettings');

  /// Retenu par Android pour prévenir après un redémarrage.
  Future<void> setTrackingWanted(bool wanted) =>
      _call<void>('setTrackingWanted', wanted);

  Future<void> notifyTrackingStopped(String title, String body) =>
      _call<void>('notifyTrackingStopped', {'title': title, 'body': body});

  Future<void> cancelTrackingStopped() => _call<void>('cancelTrackingStopped');
}

/// Conseil propre à la marque du téléphone, et page dontkillmyapp.com
/// correspondante. Les chemins de menus varient selon les versions.
({String tip, String guide}) batteryAdvice(String manufacturer) {
  const site = 'https://dontkillmyapp.com';
  final brand = manufacturer.toLowerCase();
  if (brand.contains('samsung')) {
    return (
      tip:
          'Paramètres\u00a0› Batterie\u00a0› Limites d’utilisation en arrière-plan : '
          'Topp ne doit pas être dans les applis en veille.',
      guide: '$site/samsung',
    );
  }
  if (brand.contains('xiaomi') ||
      brand.contains('redmi') ||
      brand.contains('poco')) {
    return (
      tip:
          'Paramètres\u00a0› Applis\u00a0› Topp\u00a0› Économiseur de batterie : '
          '« Pas de restrictions ». Activez aussi le démarrage automatique.',
      guide: '$site/xiaomi',
    );
  }
  if (brand.contains('huawei')) {
    return (
      tip:
          'Paramètres\u00a0› Batterie\u00a0› Lancement d’applis : Topp en gestion '
          'manuelle, tout coché.',
      guide: '$site/huawei',
    );
  }
  if (brand.contains('tecno') ||
      brand.contains('infinix') ||
      brand.contains('itel')) {
    return (
      tip:
          'Ouvrez Phone Master, ou Paramètres\u00a0› Batterie : autorisez Topp '
          'à fonctionner en arrière-plan et à démarrer seul.',
      guide: brand.contains('tecno') ? '$site/tecno' : '$site/general',
    );
  }
  for (final known in ['oppo', 'realme', 'motorola', 'google', 'nokia']) {
    if (brand.contains(known)) {
      return (
        tip:
            'Paramètres\u00a0› Batterie : autorisez Topp à fonctionner en '
            'arrière-plan, sans restriction.',
        guide: '$site/$known',
      );
    }
  }
  return (
    tip:
        'Paramètres\u00a0› Batterie : autorisez Topp à fonctionner en '
        'arrière-plan, sans restriction.',
    guide: '$site/general',
  );
}
