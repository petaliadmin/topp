/// « 12 000 F » : montants en francs CFA, sans décimales.
String formatCfa(int amount) {
  final digits = '$amount';
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(' ');
    buffer.write(digits[i]);
  }
  return '$buffer F';
}

String formatAge(DateTime time, DateTime now) {
  final minutes = now.difference(time).inMinutes;
  if (minutes < 2) return 'à l’instant';
  if (minutes < 60) return 'il y a $minutes min';
  if (minutes < 60 * 24) return 'il y a ${minutes ~/ 60} h';
  final days = minutes ~/ (60 * 24);
  return 'il y a $days jour${days > 1 ? 's' : ''}';
}

String formatClock(DateTime time) {
  final local = time.toLocal();
  String two(int n) => '$n'.padLeft(2, '0');
  return '${two(local.hour)}:${two(local.minute)}';
}

String formatKm(double km) =>
    '${km.toStringAsFixed(km < 10 ? 1 : 0).replaceFirst('.', ',')} km';

String capitalize(String text) =>
    text.isEmpty ? text : text[0].toUpperCase() + text.substring(1);
