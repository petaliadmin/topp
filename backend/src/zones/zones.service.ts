import {
  BadRequestException,
  ConflictException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import { Database } from '../database/database.module';
import { TrackersService } from '../trackers/trackers.service';
import { fetchZones, toZoneDto, ZONE_COLUMNS, ZoneRow } from './zone-rows';
import { MAX_ZONES_PER_TRACKER, ZoneDto, ZoneInputDto } from './zones.dto';

/** Plus petit et plus grand pâturage acceptés : 200 m² à 2 000 km². */
const MIN_AREA_M2 = 200;
const MAX_AREA_M2 = 2_000_000_000;

interface Shape {
  /** EWKT du polygone, ou nul pour un cercle. */
  area: string | null;
  centerLng: number | null;
  centerLat: number | null;
  radiusM: number | null;
}

/**
 * L'état de départ suit la dernière position connue : dessiner une zone
 * autour d'un troupeau déjà dehors ne déclenche pas d'alerte à lui seul.
 */
const INITIAL_VIOLATION = `coalesce((
  select case when $2::public.zone_kind = 'allowed'
    then not private.zone_contains(z.area, z.center, z.radius_m, lp.location)
    else private.zone_contains(z.area, z.center, z.radius_m, lp.location) end
  from public.last_positions lp,
    (select extensions.st_geogfromtext($3) as area,
            case when $4::float8 is null then null else
              extensions.st_setsrid(extensions.st_makepoint($4::float8, $5::float8), 4326)::extensions.geography
            end as center,
            $6::int as radius_m) z
  where lp.tracker_id = $1
), false)`;

@Injectable()
export class ZonesService {
  constructor(
    private readonly db: Database,
    private readonly trackers: TrackersService,
  ) {}

  async list(userId: string, trackerId: string): Promise<ZoneDto[]> {
    await this.trackers.roleOf(userId, trackerId);
    return (await fetchZones(this.db, [trackerId])).get(trackerId) ?? [];
  }

  async create(userId: string, trackerId: string, input: ZoneInputDto): Promise<ZoneDto> {
    await this.trackers.assertOwner(userId, trackerId);
    const shape = await this.shapeOf(input);
    const count = await this.db.query<{ n: number }>(
      'select count(*)::int as n from public.geofences where tracker_id = $1',
      [trackerId],
    );
    if ((count[0]?.n ?? 0) >= MAX_ZONES_PER_TRACKER) {
      throw new ConflictException(
        `${MAX_ZONES_PER_TRACKER} zones au plus par traceur : supprimez-en une d’abord.`,
      );
    }
    const rows = await this.db.query<ZoneRow>(
      `with created as (
         insert into public.geofences
           (tracker_id, kind, area, center, radius_m, name, confirmations,
            active_from, active_until, notify_arrival, is_violated)
         values ($1, $2, extensions.st_geogfromtext($3),
                 case when $4::float8 is null then null else
                   extensions.st_setsrid(extensions.st_makepoint($4::float8, $5::float8), 4326)::extensions.geography
                 end,
                 $6, $7, $8, $9::time, $10::time, $11, ${INITIAL_VIOLATION})
         returning *
       )
       select ${ZONE_COLUMNS} from created g`,
      [
        trackerId,
        input.kind,
        shape.area,
        shape.centerLng,
        shape.centerLat,
        shape.radiusM,
        input.name.trim(),
        input.confirmations ?? 2,
        ...this.scheduleOf(input),
        this.arrivalOf(input),
      ],
    );
    return toZoneDto(rows[0]!);
  }

  async update(userId: string, zoneId: string, input: ZoneInputDto): Promise<ZoneDto> {
    const trackerId = await this.trackerOf(zoneId);
    await this.trackers.assertOwner(userId, trackerId);
    const shape = await this.shapeOf(input);
    const rows = await this.db.query<ZoneRow>(
      `with changed as (
         update public.geofences set
           kind = $2, area = extensions.st_geogfromtext($3),
           center = case when $4::float8 is null then null else
             extensions.st_setsrid(extensions.st_makepoint($4::float8, $5::float8), 4326)::extensions.geography
           end,
           radius_m = $6, name = $7, confirmations = $8, streak = 0,
           active_from = $10::time, active_until = $11::time, notify_arrival = $12,
           is_violated = ${INITIAL_VIOLATION}
         where id = $9 and tracker_id = $1
         returning *
       )
       select ${ZONE_COLUMNS} from changed g`,
      [
        trackerId,
        input.kind,
        shape.area,
        shape.centerLng,
        shape.centerLat,
        shape.radiusM,
        input.name.trim(),
        input.confirmations ?? 2,
        zoneId,
        ...this.scheduleOf(input),
        this.arrivalOf(input),
      ],
    );
    return toZoneDto(rows[0]!);
  }

  async remove(userId: string, zoneId: string): Promise<void> {
    const trackerId = await this.trackerOf(zoneId);
    await this.trackers.assertOwner(userId, trackerId);
    await this.db.query('delete from public.geofences where id = $1', [zoneId]);
  }

  private async trackerOf(zoneId: string): Promise<string> {
    const rows = await this.db.query<{ tracker_id: string }>(
      'select tracker_id from public.geofences where id = $1',
      [zoneId],
    );
    const trackerId = rows[0]?.tracker_id;
    if (!trackerId) throw new NotFoundException('Zone introuvable');
    return trackerId;
  }

  /** L'arrivée n'a de sens que pour une zone autorisée. */
  private arrivalOf(input: ZoneInputDto): boolean {
    return input.kind === 'allowed' && input.notifyArrival === true;
  }

  /** Les deux heures ensemble, et différentes ; sinon zone active tout le temps. */
  private scheduleOf(input: ZoneInputDto): [string | null, string | null] {
    const { activeFrom, activeUntil } = input;
    if ((activeFrom === undefined) !== (activeUntil === undefined)) {
      throw new BadRequestException('Donnez l’heure de début et l’heure de fin.');
    }
    if (activeFrom !== undefined && activeFrom === activeUntil) {
      throw new BadRequestException('Le début et la fin doivent être différents.');
    }
    return [activeFrom ?? null, activeUntil ?? null];
  }

  /** Vérifie la forme : soit un polygone valide, soit un cercle. */
  private async shapeOf(input: ZoneInputDto): Promise<Shape> {
    const hasCircle = input.center !== undefined || input.radiusM !== undefined;
    if (input.points && hasCircle) {
      throw new BadRequestException('Une zone est soit dessinée, soit ronde, pas les deux.');
    }
    if (!input.points) {
      if (!input.center || input.radiusM === undefined) {
        throw new BadRequestException('Donnez les sommets de la zone, ou son centre et son rayon.');
      }
      return {
        area: null,
        centerLng: input.center.lng,
        centerLat: input.center.lat,
        radiusM: input.radiusM,
      };
    }
    const ring = [...input.points, input.points[0]!];
    const ewkt = `SRID=4326;POLYGON((${ring.map((p) => `${p.lng} ${p.lat}`).join(', ')}))`;
    const rows = await this.db.query<{ valid: boolean; area: number }>(
      `select extensions.st_isvalid(extensions.st_geomfromewkt($1)) as valid,
              extensions.st_area(extensions.st_geogfromtext($1)) as area`,
      [ewkt],
    );
    const { valid, area } = rows[0]!;
    if (!valid) {
      throw new BadRequestException('Les bords de la zone se croisent : redessinez-la.');
    }
    if (area < MIN_AREA_M2 || area > MAX_AREA_M2) {
      throw new BadRequestException('La zone doit faire entre 200 m² et 2 000 km².');
    }
    return { area: ewkt, centerLng: null, centerLat: null, radiusM: null };
  }
}
