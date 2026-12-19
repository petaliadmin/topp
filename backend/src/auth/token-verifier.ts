import { Inject, Injectable, Optional } from '@nestjs/common';
import { createRemoteJWKSet, JWTPayload, jwtVerify, JWTVerifyGetKey } from 'jose';
import { ENV, Env } from '../config/env';

export interface AuthUser {
  readonly id: string;
  readonly phone?: string;
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/** Remplace le point JWKS distant, pour les tests. */
export const JWKS_OVERRIDE = Symbol('JWKS_OVERRIDE');

export class InvalidTokenError extends Error {}

/**
 * Vérifie les jetons émis par Supabase Auth : signature, émetteur, audience
 * et expiration. Les clés publiques sont lues sur le point JWKS du projet et
 * mises en cache par `jose`, ce qui suit leur rotation sans redémarrage.
 */
@Injectable()
export class TokenVerifier {
  private readonly issuer: string;
  private readonly key: JWTVerifyGetKey | Uint8Array;
  private readonly algorithms: string[];

  constructor(
    @Inject(ENV) env: Env,
    @Optional() @Inject(JWKS_OVERRIDE) keyOverride?: JWTVerifyGetKey,
  ) {
    this.issuer = `${env.supabaseUrl}/auth/v1`;
    if (env.jwtSecret) {
      this.key = new TextEncoder().encode(env.jwtSecret);
      this.algorithms = ['HS256'];
    } else {
      this.key =
        keyOverride ??
        createRemoteJWKSet(new URL(`${this.issuer}/.well-known/jwks.json`), {
          cooldownDuration: 30_000,
          cacheMaxAge: 10 * 60_000,
        });
      this.algorithms = ['ES256', 'RS256'];
    }
  }

  async verify(token: string): Promise<AuthUser> {
    let payload: JWTPayload;
    try {
      ({ payload } = await jwtVerify(token, this.key as JWTVerifyGetKey, {
        issuer: this.issuer,
        audience: 'authenticated',
        algorithms: this.algorithms,
        clockTolerance: 30,
      }));
    } catch {
      throw new InvalidTokenError();
    }
    if (typeof payload.sub !== 'string' || !UUID.test(payload.sub)) {
      throw new InvalidTokenError();
    }
    const phone = typeof payload.phone === 'string' && payload.phone ? payload.phone : undefined;
    return { id: payload.sub.toLowerCase(), phone };
  }
}
