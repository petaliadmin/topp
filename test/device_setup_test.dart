import 'package:flutter_test/flutter_test.dart';
import 'package:topp/domain/device_setup.dart';
import 'package:topp/domain/protocol.dart';
import 'package:topp/domain/tracker.dart';

void main() {
  DeviceSetup setup(
    LinkProtocol protocol, {
    String host = 'gps.topp.sn',
    String apn = 'internet',
    ReportRate rate = ReportRate.eco,
    String? password,
    String? newPassword,
  }) => DeviceSetup(
    protocol: protocol,
    host: host,
    apn: apn,
    rate: rate,
    password: password,
    newPassword: newPassword,
  );

  test('GT06 : APN, serveur par nom ou adresse IP, heure UTC, fréquence', () {
    expect(setup(LinkProtocol.gt06).commands.map((c) => c.text), [
      'APN,internet#',
      'SERVER,1,gps.topp.sn,5023,0#',
      'GMT,E,0,0#',
      'TIMER,60,300#',
      'RESET#',
    ]);
    expect(
      setup(LinkProtocol.gt06, host: '41.82.10.5').commands[1].text,
      'SERVER,0,41.82.10.5,5023,0#',
    );
  });

  test('SinoTrack H02 : mot de passe d’usine, changé en dernier', () {
    final commands = setup(
      LinkProtocol.h02,
      rate: ReportRate.normal,
      newPassword: '4821',
    ).commands.map((c) => c.text);
    expect(commands, [
      '7100000',
      '8030000 internet',
      '8040000 gps.topp.sn 5013',
      '8050000 60',
      '8960000E00',
      '77748210000',
    ]);
  });

  test('Coban GPS103 : commandes avec mot de passe, fréquence en secondes', () {
    final commands = setup(
      LinkProtocol.gps103,
      newPassword: '739151',
    ).commands.map((c) => c.text);
    expect(commands, [
      'apn123456 internet',
      'adminip123456 gps.topp.sn 5001',
      'time zone123456 0',
      'gprs123456',
      'fix300s***n123456',
      'password123456 739151',
    ]);
  });

  test('Teltonika : une seule commande, deux espaces en tête', () {
    expect(
      setup(LinkProtocol.teltonika).commands.single.text,
      '  setparam 2001:internet;2004:gps.topp.sn;2005:5027;2006:0',
    );
  });

  test('refuse un APN vide, un mot de passe mal formé ou inchangé', () {
    expect(setup(LinkProtocol.gt06, apn: '').problem, contains('APN'));
    expect(setup(LinkProtocol.gt06, apn: 'net#').problem, contains('invalide'));
    expect(setup(LinkProtocol.h02, password: '12').problem, contains('4 chiffres'));
    expect(
      setup(LinkProtocol.h02, newPassword: '0000').problem,
      contains('différent'),
    );
    expect(setup(LinkProtocol.gps103, newPassword: '739151').problem, isNull);
    expect(setup(LinkProtocol.jt808).problem, isNull);
    expect(setup(LinkProtocol.jt808).usesSms, isFalse);
  });

  test('l’économie est proposée aux colliers, le normal aux véhicules', () {
    expect(ReportRate.suggestedFor(TrackerType.animal), ReportRate.eco);
    expect(ReportRate.suggestedFor(TrackerType.moto), ReportRate.normal);
    expect(MobileOperator.orange.apn, 'internet');
    expect(MobileOperator.yas.apn, isNull);
  });

  test('état de la liaison vu du serveur', () {
    final now = DateTime.utc(2026, 12, 21, 15);
    DeviceLinkState state(Duration? seen, Duration? fix) => DeviceLinkState.of(
      seenAt: seen == null ? null : now.subtract(seen),
      lastFixAt: fix == null ? null : now.subtract(fix),
      now: now,
    );
    expect(state(null, null), DeviceLinkState.waiting);
    expect(state(const Duration(minutes: 2), null), DeviceLinkState.connectedNoFix);
    expect(
      state(const Duration(minutes: 2), const Duration(minutes: 3)),
      DeviceLinkState.working,
    );
    expect(
      state(const Duration(minutes: 1), const Duration(days: 2)),
      DeviceLinkState.connectedNoFix,
    );
    expect(state(const Duration(hours: 3), null), DeviceLinkState.silent);
  });

  test('les réglages d’un boîtier se relisent, même abîmés', () {
    const profile = DeviceProfile(
      sim: '771234567',
      operator: MobileOperator.yas,
      apn: 'web',
      rate: ReportRate.tight,
      password: '4821',
    );
    final back = DeviceProfile.decodeAll(
      DeviceProfile.encodeAll({'t1': profile}),
    )['t1']!;
    expect(back.sim, '771234567');
    expect(back.operator, MobileOperator.yas);
    expect(back.rate, ReportRate.tight);
    expect(back.password, '4821');
    expect(DeviceProfile.decodeAll('pas du json'), isEmpty);
  });
}
