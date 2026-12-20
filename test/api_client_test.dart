import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:topp/data/api_client.dart';
import 'package:topp/domain/protocol.dart';
import 'package:topp/domain/tracker.dart';

ToppApi _api(
  Future<http.Response> Function(http.Request) handler, {
  List<bool>? refreshes,
}) => ToppApi(
  Uri.parse('https://api.test/v1/'),
  ({bool refresh = false}) async {
    refreshes?.add(refresh);
    return refresh ? 'neuf' : 'ancien';
  },
  client: MockClient(handler),
);

http.Response _json(Object body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status);

void main() {
  test('lit les traceurs et ignore un type inconnu', () async {
    final api = _api((request) async {
      expect(request.url.toString(), 'https://api.test/v1/trackers');
      expect(request.headers['Authorization'], 'Bearer ancien');
      return _json([
        {
          'id': 'a',
          'name': 'Moto',
          'type': 'moto',
          'protocol': 'phone',
          'identifier': 'topp-a',
          'role': 'viewer',
          'lastPosition': {
            'recordedAt': '2026-12-20T10:00:00.000Z',
            'lat': 14.79,
            'lng': -16.92,
            'speedKmh': 42,
            'heading': 90,
            'battery': 80,
          },
        },
        {
          'id': 'b',
          'name': 'Drone',
          'type': 'drone',
          'protocol': 'phone',
          'identifier': 'topp-b',
          'role': 'owner',
          'lastPosition': null,
        },
      ]);
    });
    final list = await api.listTrackers();
    expect(list, hasLength(1));
    expect(list.single.tracker.isOwner, isFalse);
    expect(list.single.last!.speedKmh, 42);
    expect(list.single.last!.time, DateTime.utc(2026, 12, 20, 10));
  });

  test('renouvelle un jeton expiré une seule fois', () async {
    final refreshes = <bool>[];
    final api = _api((request) async {
      return request.headers['Authorization'] == 'Bearer neuf'
          ? _json([])
          : _json({'message': 'Session expirée ou invalide'}, 401);
    }, refreshes: refreshes);
    expect(await api.listTrackers(), isEmpty);
    expect(refreshes, [false, true]);
  });

  test('reprend le message du serveur', () async {
    final api = _api(
      (_) async => _json({'message': 'Cet appareil est déjà suivi.'}, 409),
    );
    await expectLater(
      api.createTracker(
        name: 'Camion',
        type: TrackerType.truck,
        protocol: LinkProtocol.gt06,
        identifier: '490154203237518',
      ),
      throwsA(
        isA<ApiException>()
            .having((e) => e.statusCode, 'statut', 409)
            .having((e) => e.message, 'message', 'Cet appareil est déjà suivi.'),
      ),
    );
  });

  test('sans réseau, l’erreur le dit', () async {
    final api = _api((_) async => throw http.ClientException('coupé'));
    await expectLater(
      api.listTrackers(),
      throwsA(isA<ApiException>().having((e) => e.isOffline, 'hors ligne', true)),
    );
  });

  test('un téléphone n’envoie pas d’identifiant ; une personne, son accord', () async {
    late Map<String, dynamic> sent;
    final api = _api((request) async {
      sent = jsonDecode(request.body) as Map<String, dynamic>;
      return _json({
        'id': 'c',
        'name': 'Fatou',
        'type': 'person',
        'protocol': 'phone',
        'identifier': 'topp-c',
        'role': 'owner',
        'lastPosition': null,
      }, 201);
    });
    await api.createTracker(
      name: 'Fatou',
      type: TrackerType.person,
      protocol: LinkProtocol.phone,
      identifier: 'ignoré',
      consent: true,
    );
    expect(sent, {
      'name': 'Fatou',
      'type': 'person',
      'protocol': 'phone',
      'consent': true,
    });
  });

  test('envoie des positions dans les bornes de l’API', () async {
    late List<dynamic> positions;
    final api = _api((request) async {
      positions = (jsonDecode(request.body) as Map)['positions'] as List;
      return _json({'accepted': 1, 'duplicates': 0, 'rejected': 0});
    });
    final result = await api.sendPositions('a', [
      Fix(
        lat: 14.7,
        lng: -17,
        time: DateTime.utc(2026, 12, 20, 10),
        speedKmh: 900,
        heading: 360,
        battery: 120,
      ),
    ]);
    expect(result.accepted, 1);
    expect(positions.single, {
      'recordedAt': '2026-12-20T10:00:00.000Z',
      'lat': 14.7,
      'lng': -17.0,
      'speedKmh': 400,
      'heading': 0.0,
    });
  });
}
