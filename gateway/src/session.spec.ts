import { silentLogger } from './log';
import { gt06 } from './protocols/gt06';
import { frame, gt06Location, gt06Login } from './testing/frames';
import { DeviceFix, Protocol } from './protocols/types';
import { cleanFix, maskIdentifier } from './rules';
import { DeviceSession } from './session';
import { PositionStore } from './store';

const NOW = new Date('2026-12-21T12:00:00Z');

class FakeStore implements PositionStore {
  saved: DeviceFix[] = [];
  fail = false;
  constructor(private readonly known: Record<string, string>) {}
  findTracker(_protocol: Protocol, identifier: string) {
    return Promise.resolve(this.known[identifier] ?? null);
  }
  savePositions(_id: string, fixes: readonly DeviceFix[]) {
    if (this.fail) return Promise.reject(new Error('base indisponible'));
    this.saved.push(...fixes);
    return Promise.resolve(fixes.length);
  }
  seen: string[] = [];
  markSeen(id: string) {
    this.seen.push(id);
    return Promise.resolve();
  }
  ping() {
    return Promise.resolve();
  }
}

function setup(store: PositionStore) {
  const written: Buffer[] = [];
  let closed = false;
  const session = new DeviceSession(
    gt06,
    store,
    { write: (b) => written.push(b), close: () => (closed = true) },
    silentLogger,
    1024,
    () => NOW,
  );
  return { session, written, isClosed: () => closed };
}

describe('Session', () => {
  it('range les positions d’un boîtier connu et acquitte', async () => {
    const store = new FakeStore({ '864895030123456': 'tracker-1' });
    const { session, written } = setup(store);
    await session.receive(gt06Login('864895030123456'));
    expect(written).toHaveLength(1);
    expect(store.seen).toEqual(['tracker-1']);
    await session.receive(gt06Location(new Date('2026-12-21T11:59:00Z'), 14.69, -17.44, 8, 45));
    expect(store.saved).toHaveLength(1);
    expect(store.saved[0]).toMatchObject({ lat: expect.closeTo(14.69, 4), lng: expect.closeTo(-17.44, 4) });
  });

  it('ferme la connexion d’un boîtier inconnu sans l’acquitter', async () => {
    const { session, written, isClosed } = setup(new FakeStore({}));
    await session.receive(gt06Login('111111111111111'));
    expect(written).toHaveLength(0);
    expect(isClosed()).toBe(true);
  });

  it('ferme une connexion qui envoie des positions sans se présenter', async () => {
    const store = new FakeStore({});
    const { session, isClosed } = setup(store);
    await session.receive(gt06Location(new Date('2026-12-21T11:59:00Z'), 14.69, -17.44, 8, 45));
    expect(store.saved).toHaveLength(0);
    expect(isClosed()).toBe(true);
  });

  it('reporte la batterie du battement de cœur sur la position suivante', async () => {
    const store = new FakeStore({ '864895030123456': 'tracker-1' });
    const { session } = setup(store);
    await session.receive(gt06Login('864895030123456'));
    await session.receive(frame(0x13, Buffer.from([0x45, 0x02, 0x04, 0x00, 0x01]), 2));
    await session.receive(gt06Location(new Date('2026-12-21T11:59:00Z'), 14.69, -17.44, 0, 0));
    expect(store.saved[0]?.battery).toBe(10);
  });

  it("n'acquitte pas si la base échoue (le boîtier renverra)", async () => {
    const store = new FakeStore({ '864895030123456': 'tracker-1' });
    const { session, written, isClosed } = setup(store);
    await session.receive(gt06Login('864895030123456'));
    store.fail = true;
    const alarm = Buffer.from(gt06Location(new Date('2026-12-21T11:59:00Z'), 14.69, -17.44, 0, 0));
    // Même contenu en trame d'alarme 0x16, qui demande un accusé.
    const content = alarm.subarray(4, alarm.length - 6);
    await session.receive(frame(0x16, content, 9));
    expect(written).toHaveLength(1); // Seulement l'accusé de connexion.
    expect(isClosed()).toBe(true);
  });

  it('ferme une connexion qui envoie du bruit sans fin', async () => {
    const { session, isClosed } = setup(new FakeStore({}));
    await session.receive(Buffer.concat([Buffer.from([0x78, 0x78, 0xff]), Buffer.alloc(5000, 0x78)]));
    expect(isClosed()).toBe(true);
  });
});

describe('Règles', () => {
  const fix: DeviceFix = { recordedAt: NOW, lat: 14.7, lng: -17.4, speedKmh: 10, heading: 370, valid: true };

  it('écarte les positions non établies, nulles, trop vieilles ou futures', () => {
    expect(cleanFix({ ...fix, valid: false }, NOW)).toBeNull();
    expect(cleanFix({ ...fix, lat: 0, lng: 0 }, NOW)).toBeNull();
    expect(cleanFix({ ...fix, recordedAt: new Date('2011-08-29T00:00:00Z') }, NOW)).toBeNull();
    expect(cleanFix({ ...fix, recordedAt: new Date(NOW.getTime() + 3_600_000) }, NOW)).toBeNull();
    expect(cleanFix({ ...fix, lat: 95 }, NOW)).toBeNull();
  });

  it('borne la vitesse, le cap et la batterie', () => {
    expect(cleanFix({ ...fix, speedKmh: 900, battery: 140 }, NOW)).toMatchObject({ speedKmh: 400, heading: 10, battery: 100 });
  });

  it('masque les identifiants dans les journaux', () => {
    expect(maskIdentifier('864895030123456')).toBe('…3456');
  });
});
