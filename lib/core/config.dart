/// Réglages fournis à la compilation :
///
/// ```
/// flutter run \
///   --dart-define=SUPABASE_URL=https://xxxx.supabase.co \
///   --dart-define=SUPABASE_PUBLISHABLE_KEY=sb_publishable_... \
///   --dart-define=API_URL=https://api.exemple.sn
/// ```
///
/// Sans eux, Topp fonctionne en mode local : rien ne quitte le téléphone.
///
/// Les alertes poussées (application fermée) demandent en plus les réglages
/// Firebase : FIREBASE_API_KEY, FIREBASE_APP_ID, FIREBASE_SENDER_ID et
/// FIREBASE_PROJECT_ID. Ils sont publics par nature, comme la clé publiable.
/// La clé publiable est faite pour être livrée dans l'application ; la clé
/// secrète de Supabase ne doit jamais s'y trouver.
class AppConfig {
  const AppConfig({
    required this.supabaseUrl,
    required this.supabaseKey,
    required this.apiUrl,
    this.gpsServerHost,
    this.firebase,
  });

  final Uri supabaseUrl;
  final String supabaseKey;
  final Uri apiUrl;

  /// Adresse du serveur qui reçoit les boîtiers GPS, quand il existe.
  final String? gpsServerHost;

  /// Réglages Firebase ; absents, les alertes n'arrivent qu'app ouverte.
  final FirebaseConfig? firebase;

  static AppConfig? fromEnvironment() => parse(
    supabaseUrl: const String.fromEnvironment('SUPABASE_URL'),
    supabaseKey: const String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY'),
    apiUrl: const String.fromEnvironment('API_URL'),
    gpsServerHost: const String.fromEnvironment('GPS_SERVER_HOST'),
    firebase: FirebaseConfig.parse(
      apiKey: const String.fromEnvironment('FIREBASE_API_KEY'),
      appId: const String.fromEnvironment('FIREBASE_APP_ID'),
      senderId: const String.fromEnvironment('FIREBASE_SENDER_ID'),
      projectId: const String.fromEnvironment('FIREBASE_PROJECT_ID'),
    ),
  );

  static AppConfig? parse({
    required String supabaseUrl,
    required String supabaseKey,
    required String apiUrl,
    String gpsServerHost = '',
    FirebaseConfig? firebase,
  }) {
    final supabase = secureUrl(supabaseUrl);
    final api = secureUrl(apiUrl);
    if (supabase == null || api == null || supabaseKey.trim().isEmpty) {
      return null;
    }
    return AppConfig(
      supabaseUrl: supabase,
      supabaseKey: supabaseKey.trim(),
      apiUrl: api,
      gpsServerHost: gpsServerHost.trim().isEmpty ? null : gpsServerHost.trim(),
      firebase: firebase,
    );
  }

  /// HTTPS obligatoire, sauf pour un serveur de test sur l'ordinateur.
  static Uri? secureUrl(String value) {
    final uri = Uri.tryParse(value.trim());
    if (uri == null || uri.host.isEmpty) return null;
    const local = {'localhost', '127.0.0.1', '10.0.2.2'};
    final allowed =
        uri.scheme == 'https' ||
        (uri.scheme == 'http' && local.contains(uri.host));
    return allowed ? uri : null;
  }
}

/// Identifiants publics de l'application Firebase (pas de secret ici).
class FirebaseConfig {
  const FirebaseConfig({
    required this.apiKey,
    required this.appId,
    required this.senderId,
    required this.projectId,
  });

  final String apiKey;
  final String appId;
  final String senderId;
  final String projectId;

  /// Null si un seul des quatre manque : mieux vaut pas de notification
  /// qu'une application qui plante au démarrage.
  static FirebaseConfig? parse({
    required String apiKey,
    required String appId,
    required String senderId,
    required String projectId,
  }) {
    final values = [apiKey, appId, senderId, projectId].map((v) => v.trim());
    if (values.any((v) => v.isEmpty)) return null;
    final [key, app, sender, project] = values.toList();
    return FirebaseConfig(
      apiKey: key,
      appId: app,
      senderId: sender,
      projectId: project,
    );
  }
}
