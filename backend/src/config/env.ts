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
  /** Connexions ouvertes par instance de l'API. */
  readonly dbPoolMax: number;
  /** Adresse publique de l'API, pour les liens de suivi. */
  readonly publicUrl?: string;
  /** Secret partagé avec la base pour déclencher l'envoi des notifications. */
  readonly pushSecret?: string;
  /** Compte de service Firebase (JSON) ; sans lui, aucune notification ne part. */
  readonly firebase?: FirebaseAccount;
}

export interface FirebaseAccount {
  readonly projectId: string;
  readonly clientEmail: string;
  readonly privateKey: string;
}

/** Accepte le fichier JSON tel quel ou encodé en base64. */
function parseFirebase(raw: string | undefined, errors: string[]): FirebaseAccount | undefined {
  const text = raw?.trim();
  if (!text) return undefined;
  try {
    const json = (text.startsWith('{') ? text : Buffer.from(text, 'base64').toString('utf8'));
    const data = JSON.parse(json) as Record<string, unknown>;
    const { project_id: projectId, client_email: clientEmail, private_key: privateKey } = data;
    if (typeof projectId !== 'string' || typeof clientEmail !== 'string' || typeof privateKey !== 'string'
        || !privateKey.includes('PRIVATE KEY')) {
      throw new Error('champs manquants');
    }
    return { projectId, clientEmail, privateKey };
  } catch {
    errors.push('FIREBASE_SERVICE_ACCOUNT doit être le fichier JSON du compte de service Firebase');
    return undefined;
  }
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
  // Sur Vercel, chaque instance garde peu de connexions : elles sont
  // nombreuses et passent par le pooler de Supabase.
  const dbPoolMax = Number(source.DB_POOL_MAX ?? (source.VERCEL ? 3 : 10));
  if (!Number.isInteger(dbPoolMax) || dbPoolMax < 1 || dbPoolMax > 50) {
    errors.push('DB_POOL_MAX doit être un entier entre 1 et 50');
  }
  const pushSecret = source.PUSH_SECRET?.trim() || undefined;
  if (pushSecret && pushSecret.length < 32) {
    errors.push('PUSH_SECRET doit faire au moins 32 caractères');
  }
  const firebase = parseFirebase(source.FIREBASE_SERVICE_ACCOUNT, errors);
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
    dbPoolMax,
    publicUrl: source.PUBLIC_URL?.trim().replace(/\/+$/, '') || undefined,
    pushSecret,
    firebase,
  };
}
