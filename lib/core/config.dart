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
/// La clé publiable est faite pour être livrée dans l'application ; la clé
/// secrète de Supabase ne doit jamais s'y trouver.
class AppConfig {
  const AppConfig({
    required this.supabaseUrl,
    required this.supabaseKey,
    required this.apiUrl,
    this.gpsServerHost,
  });

  final Uri supabaseUrl;
  final String supabaseKey;
  final Uri apiUrl;

  /// Adresse du serveur qui reçoit les boîtiers GPS, quand il existe.
  final String? gpsServerHost;

  static AppConfig? fromEnvironment() => parse(
    supabaseUrl: const String.fromEnvironment('SUPABASE_URL'),
    supabaseKey: const String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY'),
    apiUrl: const String.fromEnvironment('API_URL'),
    gpsServerHost: const String.fromEnvironment('GPS_SERVER_HOST'),
  );

  static AppConfig? parse({
    required String supabaseUrl,
    required String supabaseKey,
    required String apiUrl,
    String gpsServerHost = '',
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
