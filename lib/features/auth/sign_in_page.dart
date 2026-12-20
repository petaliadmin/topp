import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/app_store.dart';
import '../../data/backend.dart';
import '../../domain/phone_number.dart';

/// Connexion en deux temps : le numéro, puis le code reçu par SMS.
class SignInPage extends StatefulWidget {
  const SignInPage({required this.store, super.key});

  final AppStore store;

  @override
  State<SignInPage> createState() => _SignInPageState();
}

class _SignInPageState extends State<SignInPage> {
  static const _resendDelay = 60;

  final _phone = TextEditingController();
  final _code = TextEditingController();
  String? _sentTo;
  String? _error;
  bool _busy = false;
  int _wait = 0;
  Timer? _countdown;

  @override
  void dispose() {
    _countdown?.cancel();
    _phone.dispose();
    _code.dispose();
    super.dispose();
  }

  Future<void> _sendCode() async {
    final phone = normalizeSenegalMobile(_phone.text);
    if (phone == null) {
      setState(() => _error = 'Numéro de mobile sénégalais à 9 chiffres, '
          'par exemple 77 123 45 67.');
      return;
    }
    await _run(() async {
      await widget.store.sendCode(phone);
      _code.clear();
      _sentTo = phone;
      _startCountdown();
    });
  }

  Future<void> _verify() async {
    final code = _code.text.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      setState(() => _error = 'Le code compte 6 chiffres.');
      return;
    }
    // En cas de succès, l'application passe d'elle-même à l'accueil.
    await _run(() => widget.store.verifyCode(_sentTo!, code));
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on AuthFailure catch (e) {
      _error = e.message;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _startCountdown() {
    _countdown?.cancel();
    _wait = _resendDelay;
    _countdown = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return timer.cancel();
      setState(() => _wait--);
      if (_wait <= 0) timer.cancel();
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final sentTo = _sentTo;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 32, 24, 24),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: scheme.primary,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Icon(Icons.place, size: 36, color: scheme.onPrimary),
            ),
            ),
            const SizedBox(height: 28),
            Text(
              sentTo == null ? 'Bienvenue sur Topp' : 'Entrez le code',
              style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            Text(
              sentTo == null
                  ? 'Votre numéro de téléphone suffit. Nous vous envoyons un '
                        'code par SMS.'
                  : 'Envoyé par SMS au ${formatSenegalMobile(sentTo)}.',
              style: TextStyle(fontSize: 17, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 28),
            if (sentTo == null) ..._buildPhoneStep() else ..._buildCodeStep(),
            if (_error case final error?) ...[
              const SizedBox(height: 14),
              Text(
                error,
                style: TextStyle(color: scheme.error, fontSize: 15),
              ),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _buildPhoneStep() => [
    TextField(
      controller: _phone,
      autofocus: true,
      keyboardType: TextInputType.phone,
      autofillHints: const [AutofillHints.telephoneNumberNational],
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'[\d +]')),
        LengthLimitingTextInputFormatter(17),
      ],
      style: const TextStyle(fontSize: 20, letterSpacing: 1),
      onSubmitted: (_) => _sendCode(),
      decoration: const InputDecoration(
        labelText: 'Numéro de téléphone',
        prefixText: '+221 ',
        hintText: '77 123 45 67',
      ),
    ),
    const SizedBox(height: 18),
    FilledButton(
      onPressed: _busy ? null : _sendCode,
      child: Text(_busy ? 'Envoi…' : 'Recevoir le code'),
    ),
  ];

  List<Widget> _buildCodeStep() => [
    TextField(
      controller: _code,
      autofocus: true,
      keyboardType: TextInputType.number,
      autofillHints: const [AutofillHints.oneTimeCode],
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(6),
      ],
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 28, letterSpacing: 10),
      onChanged: (value) {
        if (value.length == 6 && !_busy) unawaited(_verify());
      },
      decoration: const InputDecoration(labelText: 'Code à 6 chiffres'),
    ),
    const SizedBox(height: 18),
    FilledButton(
      onPressed: _busy ? null : _verify,
      child: Text(_busy ? 'Vérification…' : 'Valider'),
    ),
    const SizedBox(height: 8),
    TextButton(
      onPressed: _busy || _wait > 0 ? null : _sendCode,
      child: Text(_wait > 0 ? 'Renvoyer le code dans $_wait s' : 'Renvoyer le code'),
    ),
    TextButton(
      onPressed: _busy
          ? null
          : () => setState(() {
              _sentTo = null;
              _error = null;
            }),
      child: const Text('Changer de numéro'),
    ),
  ];
}

