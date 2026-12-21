import 'package:flutter_test/flutter_test.dart';
import 'package:topp/domain/herd.dart';

void main() {
  test('couverture du troupeau par les colliers', () {
    const herd = Herd(
      id: 'h',
      name: 'Samba',
      species: Species.ovins,
      headCount: 45,
      trackerIds: ['a', 'b'],
    );
    expect(herd.headsPerCollar, 23);
    expect(
      const Herd(id: 'h', name: 'S', species: Species.ovins, headCount: 9)
          .headsPerCollar,
      isNull,
    );
  });

  test('un troupeau se relit, même avec une espèce inconnue', () {
    final herd = Herd.fromJson({
      'id': 'h1',
      'name': 'Troupeau de Samba',
      'species': 'dromadaires',
      'headCount': 40,
      'isolationM': 500,
      'isOwner': false,
      'trackerIds': ['t1', 42],
    })!;
    expect(herd.species, Species.autre);
    expect(herd.isOwner, isFalse);
    expect(herd.trackerIds, ['t1']);
    expect(Herd.fromJson(herd.toJson())!.isolationM, 500);
    expect(Herd.fromJson({'id': 'h2'}), isNull);
  });
}
