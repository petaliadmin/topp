export const ENV = Symbol('ENV');

export interface Env {
  readonly port: number;
  readonly isProduction: boolean;
  readonly databaseUrl: string;
  /** Adresse du projet Supabase, sans barre finale. */
  readonly supabaseUrl: string;
  /** Secret HS256 des anciens projets ; absent avec les clés asymétriques. */
  readonly jwtSecret?: string;
  readonly trustProxy: boolean;
  readonly docsEnabled: boolean;
}

/** Lit et valide la configuration une fois, au démarrage. */
export function loadEnv(source: NodeJS.ProcessEnv = process.env): Env {
  const errors: string[] = [];
  const required = (name: string): string => {
    const value = source[name]?.trim();
    if (!value) errors.push(`${name} est obligatoire`);
    return value ?? '';
  };

  const databaseUrl = required('DATABASE_URL');
  const supabaseUrl = required('SUPABASE_URL').replace(/\/+$/, '');
  if (supabaseUrl && !/^https?:\/\/[^/]+$/.test(supabaseUrl)) {
    errors.push('SUPABASE_URL doit être une adresse comme https://xxxx.supabase.co');
  }
  const port = Number(source.PORT ?? 3000);
  if (!Number.isInteger(port) || port < 1 || port > 65535) {
    errors.push('PORT doit être un numéro de port');
  }
  const jwtSecret = source.SUPABASE_JWT_SECRET?.trim() || undefined;
  if (jwtSecret && jwtSecret.length < 32) {
    errors.push('SUPABASE_JWT_SECRET doit faire au moins 32 caractères');
  }
  const isProduction = source.NODE_ENV === 'production';
  if (isProduction && supabaseUrl.startsWith('http://')) {
    errors.push('SUPABASE_URL doit être en https en production');
  }
  if (errors.length > 0) {
    throw new Error(`Configuration invalide :\n- ${errors.join('\n- ')}`);
  }

  return {
    port,
    isProduction,
    databaseUrl,
    supabaseUrl,
    jwtSecret,
    trustProxy: source.TRUST_PROXY === 'true',
    docsEnabled: source.DOCS_ENABLED !== 'false',
  };
}
