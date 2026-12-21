import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:topp/core/clock.dart';

void main() {
  test('heures lues et écrites comme le serveur les attend', () {
    expect(formatHm(const TimeOfDay(hour: 6, minute: 5)), '06:05');
    expect(parseHm('20:30'), const TimeOfDay(hour: 20, minute: 30));
    expect(formatHour('20:00'), '20 h');
    expect(formatHour('06:30'), '6 h 30');
    expect(formatRange('20:00', '06:00'), '20 h – 6 h');
  });
}
