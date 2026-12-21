import 'dart:async';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/config.dart';
import 'api_client.dart';
import 'push.dart';

/// Connexion par numéro de téléphone et code reçu par SMS.
abstract interface class AuthGateway {
  bool get isSignedIn;
  String? get phone;

  /// Émet à chaque connexion ou déconnexion.
  Stream<bool> get signedInChanges;

  Future<String?> accessToken({bool refresh = false});
  Future<void> sendCode(String phone);
  Future<void> verifyCode(String phone, String code);
  Future<void> signOut();
}

/// Erreur de connexion, avec un message montrable tel quel.
class AuthFailure implements Exception {
  const AuthFailure(this.message);

  final String message;

  @override
  String toString() => 'AuthFailure($message)';
}

/// Signale qu'une position a changé sur le serveur.
abstract interface class LiveFeed {
  void start(void Function() onChange);
  void stop();
}

/// Tout ce dont l'application a besoin quand un compte est disponible.
class Backend {
  const Backend({
    required this.auth,
    required this.api,
    required this.live,
    this.gpsServerHost,
    this.push,
  });

  final AuthGateway auth;
  final ToppApi api;
  final LiveFeed live;

  /// Adresse du serveur qui reçoit les boîtiers, une fois installé.
  final String? gpsServerHost;

  /// Alertes poussées ; null sans réglages Firebase.
  final PushChannel? push;

  static Future<Backend> supabase(AppConfig config) async {
    await Supabase.initialize(
      url: config.supabaseUrl.toString(),
      publishableKey: config.supabaseKey,
    );
    final client = Supabase.instance.client;
    final auth = SupabaseAuthGateway(client.auth);
    final firebase = config.firebase;
    return Backend(
      auth: auth,
      api: ToppApi(config.apiUrl, auth.accessToken),
      live: SupabaseLiveFeed(client),
      gpsServerHost: config.gpsServerHost,
      push: firebase == null
          ? null
          : await FirebasePushChannel.create(firebase),
    );
  }
}

class SupabaseAuthGateway implements AuthGateway {
  SupabaseAuthGateway(this._auth);

  final GoTrueClient _auth;

  @override
  bool get isSignedIn => _auth.currentSession != null;

  @override
  String? get phone {
    final value = _auth.currentUser?.phone;
    if (value == null || value.isEmpty) return null;
    return value.startsWith('+') ? value : '+$value';
  }

  @override
  Stream<bool> get signedInChanges =>
      _auth.onAuthStateChange.map((state) => state.session != null).distinct();

  @override
  Future<String?> accessToken({bool refresh = false}) async {
    final session = _auth.currentSession;
    if (session == null) return null;
    if (refresh || session.isExpired) {
      try {
        await _auth.refreshSession();
      } on AuthException {
        return null;
      } on SocketException {
        // Hors ligne : l'appel échouera de toute façon et sera refait.
      }
    }
    return _auth.currentSession?.accessToken;
  }

  @override
  Future<void> sendCode(String phone) =>
      _guard(() => _auth.signInWithOtp(phone: phone));

  @override
  Future<void> verifyCode(String phone, String code) => _guard(
    () => _auth.verifyOTP(type: OtpType.sms, phone: phone, token: code),
  );

  @override
  Future<void> signOut() async {
    try {
      await _auth.signOut();
    } on Exception {
      // Hors ligne, la session locale est quand même effacée.
    }
  }

  static Future<void> _guard(Future<Object?> Function() action) async {
    try {
      await action();
    } on AuthException catch (e) {
      throw AuthFailure(_message(e));
    } on SocketException {
      throw const AuthFailure(ToppApi.offlineMessage);
    }
  }

  static String _message(AuthException e) {
    final code = e.code ?? '';
    if (code == 'otp_expired' || code == 'invalid_otp') {
      return 'Code incorrect ou expiré.';
    }
    if (e.statusCode == '429' || code.contains('rate_limit')) {
      return 'Trop de demandes : patientez une minute.';
    }
    if (code == 'sms_send_failed') {
      return 'L’envoi du SMS a échoué. Vérifiez le numéro.';
    }
    if (code == 'phone_provider_disabled') {
      return 'La connexion par SMS n’est pas encore activée.';
    }
    return 'Connexion impossible pour le moment. Réessayez.';
  }
}

/// Écoute les tables `last_positions` et `alerts`. La base filtre déjà selon les droits
/// de l'utilisateur : on ne reçoit que ses traceurs.
class SupabaseLiveFeed implements LiveFeed {
  SupabaseLiveFeed(this._client);

  final SupabaseClient _client;
  RealtimeChannel? _channel;

  @override
  void start(void Function() onChange) {
    stop();
    _channel = _client
        .channel('topp-last-positions')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'last_positions',
          callback: (_) => onChange(),
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'alerts',
          callback: (_) => onChange(),
        )
        .subscribe();
  }

  @override
  void stop() {
    final channel = _channel;
    _channel = null;
    if (channel != null) unawaited(_client.removeChannel(channel));
  }
}
