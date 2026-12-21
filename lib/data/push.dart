import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../core/config.dart';

/// Réception des alertes poussées par le serveur.
abstract interface class PushChannel {
  /// 'android' ou 'ios', comme l'attend l'API.
  String get platform;

  /// Demande l'autorisation (Android 13+, iOS) puis renvoie le jeton du
  /// téléphone ; null si l'utilisateur refuse ou si Firebase est injoignable.
  Future<String?> token();

  /// Le jeton change parfois (réinstallation, nettoyage par Google).
  Stream<String> get tokenRefreshes;

  /// Une alerte arrive pendant que l'application est ouverte.
  Stream<void> get foregroundMessages;
}

/// Firebase Cloud Messaging. Le téléphone affiche lui-même la notification
/// quand l'application est fermée : aucun code ne tourne en arrière-plan, ce
/// qui épargne la batterie des téléphones d'entrée de gamme.
class FirebasePushChannel implements PushChannel {
  FirebasePushChannel._(this._messaging);

  final FirebaseMessaging _messaging;

  static Future<FirebasePushChannel?> create(FirebaseConfig config) async {
    try {
      await Firebase.initializeApp(
        options: FirebaseOptions(
          apiKey: config.apiKey,
          appId: config.appId,
          messagingSenderId: config.senderId,
          projectId: config.projectId,
        ),
      );
      return FirebasePushChannel._(FirebaseMessaging.instance);
    } on Object catch (e) {
      debugPrint('Notifications indisponibles : $e');
      return null;
    }
  }

  @override
  String get platform => Platform.isIOS ? 'ios' : 'android';

  @override
  Future<String?> token() async {
    try {
      final settings = await _messaging.requestPermission();
      if (settings.authorizationStatus == AuthorizationStatus.denied) {
        return null;
      }
      // getToken est marqué « déprécié » depuis la version 17 au profit d'une
      // inscription par identifiant d'installation, encore peu documentée ;
      // il reste pris en charge. À migrer quand la nouvelle API sera stable.
      // ignore: deprecated_member_use
      return await _messaging.getToken().timeout(const Duration(seconds: 20));
    } on Object catch (e) {
      // Pas de réseau ou services Google absents : on réessaiera.
      debugPrint('Jeton de notification indisponible : $e');
      return null;
    }
  }

  @override
  // ignore: deprecated_member_use
  Stream<String> get tokenRefreshes => _messaging.onTokenRefresh;

  @override
  Stream<void> get foregroundMessages =>
      FirebaseMessaging.onMessage.map((_) {});
}
