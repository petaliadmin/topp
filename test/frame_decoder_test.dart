import 'package:flutter_test/flutter_test.dart';
import 'package:topp/domain/frame_decoder.dart';
import 'package:topp/domain/protocol.dart';

/// Construit une trame GT06 de position valide, somme de contrôle comprise.
String gt06Frame(double lat, double lng, {int speed = 38}) {
  List<int> u32(double degrees) {
    final raw = (degrees.abs() * 1800000).round();
    return [for (final shift in [24, 16, 8, 0]) (raw >> shift) & 0xff];
  }

  final flags = 0x1000 | (lat >= 0 ? 0x0400 : 0) | (lng < 0 ? 0x0800 : 0) | 90;
  final body = [
    0x1f, 0x12, 26, 12, 15, 10, 30, 0, 0xc9, //
    ...u32(lat), ...u32(lng), speed, flags >> 8, flags & 0xff,
    2, 0x60, 1, 0x12, 0x34, 0, 0x56, 0x78, 0, 1,
  ];
  final crc = crcX25(body);
  return [0x78, 0x78, ...body, crc >> 8, crc & 0xff, 0x0d, 0x0a]
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join()
      .toUpperCase();
}

void main() {
  test('CRC-16/X-25 : valeur de référence publiée', () {
    expect(crcX25('123456789'.codeUnits), 0x906e);
  });

  test('GT06 : position à Kaolack', () {
    final frame = decodeFrame(gt06Frame(14.152, -16.073))!;
    expect(frame.protocol, LinkProtocol.gt06);
    expect(frame.lat, closeTo(14.152, 1e-5));
    expect(frame.lng, closeTo(-16.073, 1e-5));
    expect(frame.speedKmh, 38);
    expect(frame.checksumOk, isTrue);
  });

  test('GT06 : un message abîmé est signalé', () {
    final good = gt06Frame(14.152, -16.073);
    final bad = good.replaceRange(24, 26, good.substring(24, 26) == '00' ? '01' : '00');
    expect(decodeFrame(bad)!.checksumOk, isFalse);
  });

  test('H02 : minutes, hémisphères et nœuds', () {
    final frame = decodeFrame(
      '*HQ,9170123456,V1,120530,A,1447.4600,N,01655.5600,W,012.50,090,151226,FFFFFFFF#',
    )!;
    expect(frame.protocol, LinkProtocol.h02);
    expect(frame.identifier, '9170123456');
    expect(frame.lat, closeTo(14.791, 1e-4));
    expect(frame.lng, closeTo(-16.926, 1e-4));
    expect(frame.speedKmh, closeTo(23.15, 0.01));
  });

  test('GPS103 et OsmAnd', () {
    final coban = decodeFrame(
      'imei:490154203237518,tracker,261215120530,,F,120530.000,A,'
      '1425.2000,N,01657.8400,W,5.20,0;',
    )!;
    expect(coban.protocol, LinkProtocol.gps103);
    expect(coban.identifier, '490154203237518');
    expect(coban.lat, closeTo(14.42, 1e-4));

    final phone = decodeFrame('/?id=abc12&lat=16.0263&lon=-16.5&speed=10')!;
    expect(phone.protocol, LinkProtocol.osmand);
    expect(phone.identifier, 'abc12');
    expect(phone.lng, -16.5);
  });

  test('aucune entrée hostile ou tronquée ne provoque d’erreur', () {
    final full = gt06Frame(14.152, -16.073);
    final inputs = [
      '', 'bonjour', '*HQ', '*HQ,,,A,,', 'imei:', 'lat=x&lon=y', //
      '7878', '78780512000000000000', '7e00007e', 'A' * 10000,
      for (var i = 0; i < full.length; i++) full.substring(0, i),
    ];
    for (final input in inputs) {
      expect(() => decodeFrame(input), returnsNormally, reason: input);
    }
  });

  test('IMEI : la clé de contrôle détecte une faute de frappe', () {
    expect(isValidImei('490154203237518'), isTrue);
    expect(isValidImei('490154203237519'), isFalse);
    expect(isValidImei('12345'), isFalse);
  });
}
