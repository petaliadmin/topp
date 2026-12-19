import { createLocalJWKSet, exportJWK, generateKeyPair, SignJWT } from 'jose';
import type { Env } from '../config/env';
import { InvalidTokenError, TokenVerifier } from './token-verifier';

const env = {
  supabaseUrl: 'https://abcd.supabase.co',
} as Env;
const issuer = 'https://abcd.supabase.co/auth/v1';
const userId = '6f1d3c2a-8b4e-4f5a-9c7d-1e2f3a4b5c6d';

describe('TokenVerifier (clés asymétriques)', () => {
  let sign: (claims: Record<string, unknown>, options?: { iss?: string; exp?: string }) => Promise<string>;
  let verifier: TokenVerifier;

  beforeAll(async () => {
    const { privateKey, publicKey } = await generateKeyPair('ES256');
    const jwk = { ...(await exportJWK(publicKey)), kid: 'cle-1', alg: 'ES256' };
    verifier = new TokenVerifier(env, createLocalJWKSet({ keys: [jwk] }));
    sign = (claims, options = {}) =>
      new SignJWT(claims)
        .setProtectedHeader({ alg: 'ES256', kid: 'cle-1' })
        .setIssuer(options.iss ?? issuer)
        .setAudience('authenticated')
        .setIssuedAt()
        .setExpirationTime(options.exp ?? '1h')
        .sign(privateKey);
  });

  it('accepte un jeton Supabase valide', async () => {
    const user = await verifier.verify(await sign({ sub: userId, phone: '221770000001' }));
    expect(user).toEqual({ id: userId, phone: '221770000001' });
  });

  it.each([
    ['un autre émetteur', () => sign({ sub: userId }, { iss: 'https://pirate.example/auth/v1' })],
    ['un jeton expiré', () => sign({ sub: userId }, { exp: '-2m' })],
    ['un sujet qui n’est pas un compte', () => sign({ sub: 'service' })],
    ['un jeton modifié', async () => `${await sign({ sub: userId })}x`],
    ['une signature avec « none »', () => {
      const body = Buffer.from(JSON.stringify({ sub: userId, iss: issuer, aud: 'authenticated', exp: 9e9 })).toString('base64url');
      return Promise.resolve(`${Buffer.from('{"alg":"none"}').toString('base64url')}.${body}.`);
    }],
  ])('refuse %s', async (_, token) => {
    await expect(verifier.verify(await token())).rejects.toBeInstanceOf(InvalidTokenError);
  });
});

describe('TokenVerifier (secret partagé)', () => {
  it('vérifie un jeton HS256 et refuse un autre secret', async () => {
    const secret = 'un-secret-de-test-tres-long-de-plus-de-32-car';
    const verifier = new TokenVerifier({ ...env, jwtSecret: secret });
    const make = (key: string) =>
      new SignJWT({ sub: userId })
        .setProtectedHeader({ alg: 'HS256' })
        .setIssuer(issuer)
        .setAudience('authenticated')
        .setExpirationTime('1h')
        .sign(new TextEncoder().encode(key));
    await expect(verifier.verify(await make(secret))).resolves.toMatchObject({ id: userId });
    await expect(verifier.verify(await make(`${secret}!`))).rejects.toBeInstanceOf(
      InvalidTokenError,
    );
  });
});
