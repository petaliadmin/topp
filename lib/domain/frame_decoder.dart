import 'dart:typed_data';

import 'protocol.dart';
import 'tracker.dart';

class DecodedFrame {
  const DecodedFrame({
    required this.protocol,
    this.identifier,
    this.lat,
    this.lng,
    this.speedKmh,
    this.checksumOk,
  });

  final LinkProtocol protocol;
  final String? identifier;
  final double? lat;
  final double? lng;
  final double? speedKmh;

  /// Nul si le protocole ne porte pas de somme de contrôle vérifiée ici.
  final bool? checksumOk;

  bool get hasPosition =>
      lat != null && lng != null && Fix.isValid(lat!, lng!);
}

const _knotsToKmh = 1.852;

/// Reconnaît un message brut de traceur GPS, ou renvoie `null`.
///
/// L'entrée vient de l'extérieur : aucune donnée, même tronquée, ne doit
/// provoquer d'exception.
DecodedFrame? decodeFrame(String raw) {
  final text = raw.trim();
  if (text.isEmpty || text.length > 4096) return null;

  final hex = text.replaceAll(RegExp(r'[\s:]'), '').toLowerCase();
  if (hex.length.isEven && RegExp(r'^[0-9a-f]{10,}$').hasMatch(hex)) {
    final frame = _decodeHex(hex);
    if (frame != null) return frame;
  }
  if (text.startsWith('*')) return _decodeH02(text);
  if (text.toLowerCase().startsWith('imei:')) return _decodeGps103(text);
  return _decodeOsmand(text);
}

DecodedFrame? _decodeHex(String hex) {
  if (hex.startsWith('7878') || hex.startsWith('7979')) return _decodeGt06(hex);
  if (hex.startsWith('7e') && hex.endsWith('7e')) {
    return const DecodedFrame(protocol: LinkProtocol.jt808);
  }
  // Teltonika : données AVL (préambule nul) ou IMEI ASCII précédé de 000F.
  if (hex.startsWith('00000000') || hex.startsWith('000f3')) {
    return const DecodedFrame(protocol: LinkProtocol.teltonika);
  }
  return null;
}

DecodedFrame _decodeGt06(String hex) {
  const unknown = DecodedFrame(protocol: LinkProtocol.gt06);
  final bytes = Uint8List.fromList([
    for (var i = 0; i < hex.length; i += 2)
      int.parse(hex.substring(i, i + 2), radix: 16),
  ]);
  if (bytes[0] != 0x78 || bytes.length < 5) return unknown;

  final length = bytes[2];
  if (length < 5 || bytes.length < length + 5) return unknown;
  final crcOffset = length + 1;
  final expected = (bytes[crcOffset] << 8) | bytes[crcOffset + 1];
  final checksumOk = crcX25(bytes.sublist(2, crcOffset)) == expected;

  final type = bytes[3];
  if (type == 0x01 && length >= 13) {
    final id = hex.substring(8, 24);
    return DecodedFrame(
      protocol: LinkProtocol.gt06,
      identifier: id.startsWith('0') ? id.substring(1) : id,
      checksumOk: checksumOk,
    );
  }
  if ((type == 0x12 || type == 0x22) && length >= 21) {
    final data = ByteData.sublistView(bytes);
    final flags = data.getUint16(20);
    final isNorth = flags & 0x0400 != 0;
    final isWest = flags & 0x0800 != 0;
    final lat = data.getUint32(11) / 1800000;
    final lng = data.getUint32(15) / 1800000;
    return DecodedFrame(
      protocol: LinkProtocol.gt06,
      lat: isNorth ? lat : -lat,
      lng: isWest ? -lng : lng,
      speedKmh: bytes[19].toDouble(),
      checksumOk: checksumOk,
    );
  }
  return DecodedFrame(protocol: LinkProtocol.gt06, checksumOk: checksumOk);
}

/// CRC-16/X-25, utilisé par les trames GT06.
int crcX25(List<int> bytes) {
  var crc = 0xffff;
  for (final byte in bytes) {
    crc ^= byte;
    for (var i = 0; i < 8; i++) {
      crc = crc.isOdd ? (crc >> 1) ^ 0x8408 : crc >> 1;
    }
  }
  return ~crc & 0xffff;
}

DecodedFrame? _decodeH02(String text) {
  final parts = text.split(',');
  if (parts.length < 3 || !RegExp(r'^\*\w\w$').hasMatch(parts[0])) return null;
  // L'état « A » (valide) ou « V » précède toujours la latitude.
  final status = parts.indexWhere((p) => p == 'A' || p == 'V', 3);
  final hasPosition = status > 0 && parts.length > status + 5;
  return DecodedFrame(
    protocol: LinkProtocol.h02,
    identifier: parts[1],
    lat: hasPosition ? _nmea(parts[status + 1], parts[status + 2]) : null,
    lng: hasPosition ? _nmea(parts[status + 3], parts[status + 4]) : null,
    speedKmh: hasPosition ? _knots(parts[status + 5]) : null,
  );
}

DecodedFrame _decodeGps103(String text) {
  final parts = text.split(',');
  final hasPosition = parts.length > 11;
  return DecodedFrame(
    protocol: LinkProtocol.gps103,
    identifier: parts[0].substring(5),
    lat: hasPosition ? _nmea(parts[7], parts[8]) : null,
    lng: hasPosition ? _nmea(parts[9], parts[10]) : null,
    speedKmh: hasPosition ? _knots(parts[11]) : null,
  );
}

DecodedFrame? _decodeOsmand(String text) {
  String? value(String key) =>
      RegExp('(?:^|[?&\\s])$key=([^&\\s]+)').firstMatch(text)?.group(1);
  final lat = double.tryParse(value('lat') ?? '');
  final lng = double.tryParse(value('lon') ?? '');
  if (lat == null || lng == null) return null;
  return DecodedFrame(
    protocol: LinkProtocol.osmand,
    identifier: value('id') ?? value('deviceid'),
    lat: lat,
    lng: lng,
    speedKmh: _knots(value('speed') ?? '0'),
  );
}

double? _knots(String value) {
  final knots = double.tryParse(value);
  return knots == null ? null : knots * _knotsToKmh;
}

/// Convertit « 1447.4600, N » (degrés et minutes) en degrés décimaux.
double? _nmea(String value, String hemisphere) {
  final number = double.tryParse(value);
  if (number == null || !number.isFinite) return null;
  final degrees = (number / 100).truncateToDouble();
  final decimal = degrees + (number - degrees * 100) / 60;
  return hemisphere == 'S' || hemisphere == 'W' ? -decimal : decimal;
}
