import type { Database } from '../database/database.module';
import type { PointDto, ZoneDto, ZoneKind } from './zones.dto';

interface ZoneRow {
  id: string;
  tracker_id: string;
  name: string | null;
  kind: ZoneKind;
  center_lat: number | null;
  center_lng: number | null;
  radius_m: number | null;
  area_json: string | null;
  is_violated: boolean;
  is_primary: boolean;
  confirmations: number;
  active_from: string | null;
  active_until: string | null;
  notify_arrival: boolean;
}

export const ZONE_COLUMNS = `g.id, g.tracker_id, g.name, g.kind,
  extensions.st_y(g.center::extensions.geometry) as center_lat,
  extensions.st_x(g.center::extensions.geometry) as center_lng,
  g.radius_m, extensions.st_asgeojson(g.area) as area_json,
  g.is_violated, g.is_primary, g.confirmations,
  to_char(g.active_from, 'HH24:MI') as active_from,
  to_char(g.active_until, 'HH24:MI') as active_until, g.notify_arrival`;

/** Sommets d'un polygone GeoJSON, sans le point de fermeture. */
export function ringPoints(geojson: string): PointDto[] {
  const parsed = JSON.parse(geojson) as { coordinates: number[][][] };
  const ring = parsed.coordinates[0] ?? [];
  return ring.slice(0, -1).map(([lng, lat]) => ({ lat: lat!, lng: lng! }));
}

export function toZoneDto(row: ZoneRow): ZoneDto {
  const base = {
    id: row.id,
    trackerId: row.tracker_id,
    name: row.name,
    kind: row.kind,
    isViolated: row.is_violated,
    isPrimary: row.is_primary,
    confirmations: row.confirmations,
    activeFrom: row.active_from,
    activeUntil: row.active_until,
    notifyArrival: row.notify_arrival,
  };
  if (row.area_json) {
    return { ...base, shape: 'polygon', points: ringPoints(row.area_json) };
  }
  return {
    ...base,
    shape: 'circle',
    center: { lat: row.center_lat!, lng: row.center_lng! },
    radiusM: row.radius_m!,
  };
}

/** Zones actives de plusieurs traceurs, regroupées par traceur. */
export async function fetchZones(
  db: Database,
  trackerIds: string[],
): Promise<Map<string, ZoneDto[]>> {
  const byTracker = new Map<string, ZoneDto[]>();
  if (trackerIds.length === 0) return byTracker;
  const rows = await db.query<ZoneRow>(
    `select ${ZONE_COLUMNS} from public.geofences g
     where g.tracker_id = any($1::uuid[]) and g.is_active
     order by g.is_primary desc, g.created_at, g.id`,
    [trackerIds],
  );
  for (const row of rows) {
    const list = byTracker.get(row.tracker_id) ?? [];
    list.push(toZoneDto(row));
    byTracker.set(row.tracker_id, list);
  }
  return byTracker;
}

export type { ZoneRow };
