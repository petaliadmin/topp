import { h02 } from './h02';

describe('H02', () => {
  it('lit une trame texte V1', () => {
    const text = '*HQ,865205030330012,V1,145452,A,1447.4600,N,01726.6460,W,10.00,182,211226,FFFFFBFF#';
    const result = h02.decode(Buffer.from(text));
    expect(result.consumed).toBe(text.length);
    const [message] = result.messages;
    if (message?.kind !== 'fix') throw new Error('position attendue');
    expect(message.identifier).toBe('865205030330012');
    expect(message.fix.recordedAt.toISOString()).toBe('2026-12-21T14:54:52.000Z');
    expect(message.fix.lat).toBeCloseTo(14.791, 3);
    expect(message.fix.lng).toBeCloseTo(-17.4441, 3);
    expect(message.fix.speedKmh).toBeCloseTo(18.52, 2);
    expect(message.fix.heading).toBe(182);
    expect(message.fix.valid).toBe(true);
  });

  it('garde une trame incomplète et marque une position non établie', () => {
    const text = '*HQ,865205030330012,V1,145452,V,1447.4600,N,01726.6460,W,0,0,211226,FFFFFBFF#';
    const first = h02.decode(Buffer.from(text.slice(0, 30)));
    expect(first).toEqual({ messages: [], replies: [], consumed: 0 });
    const [message] = h02.decode(Buffer.from(text)).messages;
    expect(message?.kind === 'fix' && message.fix.valid).toBe(false);
  });

  it('ignore un identifiant invalide', () => {
    expect(h02.decode(Buffer.from('*HQ,abc,V1,1,A,1,N,1,E,0,0,211226,F#')).messages).toHaveLength(0);
  });
});
