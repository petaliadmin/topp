import { loadEnv } from './env';

const base = {
  DATABASE_URL: 'postgresql://localhost/topp',
  SUPABASE_URL: 'https://abcd.supabase.co/',
};

describe('loadEnv', () => {
  it('lit une configuration complète et retire la barre finale', () => {
    const env = loadEnv(base);
    expect(env.supabaseUrl).toBe('https://abcd.supabase.co');
    expect(env.port).toBe(3000);
    expect(env.jwtSecret).toBeUndefined();
    expect(env.dbPoolMax).toBe(10);
    expect(loadEnv({ ...base, VERCEL: '1' }).dbPoolMax).toBe(3);
  });

  it('liste toutes les erreurs d’un coup', () => {
    expect(() => loadEnv({ PORT: 'abc', SUPABASE_JWT_SECRET: 'court' })).toThrow(
      /DATABASE_URL[\s\S]*SUPABASE_URL[\s\S]*PORT[\s\S]*32 caractères/,
    );
  });

  it('exige HTTPS en production', () => {
    expect(() =>
      loadEnv({ ...base, SUPABASE_URL: 'http://abcd.supabase.co', NODE_ENV: 'production' }),
    ).toThrow(/https/);
  });
});
