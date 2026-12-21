import { Injectable } from '@nestjs/common';
import { Database } from '../database/database.module';
import { AppDomain, ProfileDto } from './profile.dto';

interface ProfileRow {
  domain: AppDomain | null;
  domain_updated_at: Date | null;
}

const toDto = (row: ProfileRow | undefined): ProfileDto => ({
  domain: row?.domain ?? null,
  domainUpdatedAt: row?.domain_updated_at?.toISOString() ?? null,
});

/** Profil de l'utilisateur : pour l'instant, son domaine d'utilisation. */
@Injectable()
export class ProfileService {
  constructor(private readonly db: Database) {}

  async get(userId: string): Promise<ProfileDto> {
    const rows = await this.db.query<ProfileRow>(
      'select domain, domain_updated_at from public.profiles where id = $1',
      [userId],
    );
    return toDto(rows[0]);
  }

  async setDomain(userId: string, domain: AppDomain): Promise<ProfileDto> {
    const rows = await this.db.query<ProfileRow>(
      `insert into public.profiles (id, domain, domain_updated_at)
       values ($1, $2, now())
       on conflict (id) do update
         set domain = excluded.domain, domain_updated_at = excluded.domain_updated_at
       returning domain, domain_updated_at`,
      [userId, domain],
    );
    return toDto(rows[0]);
  }
}
