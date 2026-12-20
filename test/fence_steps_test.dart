import 'package:flutter_test/flutter_test.dart';
import 'package:topp/features/map/tracker_details.dart';

void main() {
  test('les rayons vont de 100 m à 60 km et s’affichent lisiblement', () {
    expect(formatRadius(0.1), '100 m');
    expect(formatRadius(0.5), '500 m');
    expect(formatRadius(5), '5 km');
    expect(fenceStepsKm[nearestFenceStep(0.18)], 0.2);
    expect(fenceStepsKm[nearestFenceStep(5)], 5);
    expect(fenceStepsKm[nearestFenceStep(1000)], 60);
  });
}
