import 'package:flutter/material.dart';

/// Heures « HH:MM » échangées avec le serveur (heure du Sénégal).
String formatHm(TimeOfDay time) =>
    '${time.hour.toString().padLeft(2, '0')}:'
    '${time.minute.toString().padLeft(2, '0')}';

TimeOfDay parseHm(String value) {
  final parts = value.split(':');
  return TimeOfDay(
    hour: int.tryParse(parts.first) ?? 0,
    minute: parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0,
  );
}

/// « 20 h », « 20 h 30 ».
String formatHour(String hm) {
  final t = parseHm(hm);
  return t.minute == 0
      ? '${t.hour} h'
      : '${t.hour} h ${t.minute.toString().padLeft(2, '0')}';
}

/// « 20 h – 6 h ».
String formatRange(String from, String until) =>
    '${formatHour(from)} – ${formatHour(until)}';

/// Choix d'une heure, renvoyée en « HH:MM ».
Future<String?> pickHm(BuildContext context, String current, String help) async {
  final picked = await showTimePicker(
    context: context,
    helpText: help,
    initialTime: parseHm(current),
  );
  return picked == null ? null : formatHm(picked);
}

/// Deux boutons « de … à … » pour une plage horaire.
class HourRange extends StatelessWidget {
  const HourRange({
    required this.from,
    required this.until,
    required this.onChanged,
    super.key,
  });

  final String from;
  final String until;
  final void Function(String from, String until) onChanged;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      const Text('De'),
      TextButton(
        onPressed: () async {
          final value = await pickHm(context, from, 'Début');
          if (value != null) onChanged(value, until);
        },
        child: Text(formatHour(from)),
      ),
      const Text('à'),
      TextButton(
        onPressed: () async {
          final value = await pickHm(context, until, 'Fin');
          if (value != null) onChanged(from, value);
        },
        child: Text(formatHour(until)),
      ),
    ],
  );
}
