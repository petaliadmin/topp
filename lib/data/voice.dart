import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../domain/phrases.dart';

/// Lit les alertes à voix haute.
///
/// Android n'a pas de voix wolof : la voix française lit le texte en attendant
/// de vrais enregistrements.
class Voice {
  FlutterTts? _tts;

  Future<void> speak(Phrase phrase, VoiceLanguage language) async {
    try {
      final tts = _tts ??= FlutterTts();
      await tts.setLanguage('fr-FR');
      await tts.setSpeechRate(0.45);
      await tts.speak(phrase.inLanguage(language));
    } on Exception catch (e) {
      // Une voix absente ne doit jamais bloquer une alerte affichée.
      debugPrint('Voix indisponible : $e');
    }
  }
}
