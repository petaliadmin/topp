import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../domain/tracker.dart';

String mapLink(Fix fix) {
  final lat = fix.lat.toStringAsFixed(5), lng = fix.lng.toStringAsFixed(5);
  return 'https://www.openstreetmap.org/?mlat=$lat&mlon=$lng#map=16/$lat/$lng';
}

/// Ouvre WhatsApp avec le message prêt, vers [phone] s'il est donné,
/// sinon vers le contact que la personne choisit. L'envoi reste à elle.
Future<void> openWhatsApp(
  BuildContext context,
  String message, {
  String phone = '',
}) => _open(
  context,
  Uri.parse(
    'https://wa.me/${phone.replaceAll(RegExp(r'[^0-9]'), '')}'
    '?text=${Uri.encodeComponent(message)}',
  ),
  'WhatsApp ne s’ouvre pas sur ce téléphone.',
);

/// Ouvre le clavier d'appel avec le numéro. L'appel reste à la personne.
Future<void> openDialer(BuildContext context, String phone) => _open(
  context,
  Uri(scheme: 'tel', path: phone),
  'Impossible d’ouvrir le téléphone.',
);

/// Ouvre l'application SMS avec le texte prêt. L'envoi reste à la personne.
Future<void> openSms(
  BuildContext context,
  String phone,
  String message,
) => _open(
  context,
  // Uri.queryParameters coderait les espaces en « + », que les
  // applications SMS affichent tels quels.
  Uri.parse(
    'sms:${Uri.encodeComponent(phone)}?body=${Uri.encodeComponent(message)}',
  ),
  'Aucune application SMS trouvée.',
);

/// Ouvre l'itinéraire jusqu'à [fix] dans Google Maps, ou dans le navigateur.
Future<void> openDirections(BuildContext context, Fix fix) => _open(
  context,
  Uri.parse(
    'https://www.google.com/maps/dir/?api=1'
    '&destination=${fix.lat.toStringAsFixed(6)},${fix.lng.toStringAsFixed(6)}',
  ),
  'Aucune application de cartes trouvée.',
);

Future<void> openWeb(BuildContext context, String url) =>
    _open(context, Uri.parse(url), 'Impossible d’ouvrir $url');

Future<void> _open(BuildContext context, Uri uri, String failure) async {
  final messenger = ScaffoldMessenger.of(context);
  var opened = false;
  try {
    opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
  } on Exception catch (e) {
    debugPrint('Ouverture impossible : $e');
  }
  if (!opened) messenger.showSnackBar(SnackBar(content: Text(failure)));
}
