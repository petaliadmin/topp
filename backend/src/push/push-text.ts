/** Textes des notifications, en français (la voix wolof reste dans l'app). */
export type Severity = 'critical' | 'warning' | 'info';

export const SEVERITY: Record<string, Severity> = {
  sos: 'critical',
  night_movement: 'critical',
  speeding: 'critical',
  left_zone: 'warning',
  entered_zone: 'warning',
  not_returned: 'warning',
  silent: 'warning',
  isolated: 'warning',
  immobile: 'warning',
  low_battery: 'info',
  arrived: 'info',
};

/** Canaux Android créés par l'application (son et importance différents). */
export const CHANNEL: Record<Severity, string> = {
  critical: 'topp_urgent',
  warning: 'topp_alertes',
  info: 'topp_infos',
};

export function pushText(kind: string, name: string, details: Record<string, unknown>): { title: string; body: string } {
  const zone = typeof details.zone_name === 'string' ? details.zone_name : null;
  const body = ((): string => {
    switch (kind) {
      case 'left_zone':
        return zone ? `${name} est sorti de « ${zone} ».` : `${name} est sorti de la zone.`;
      case 'entered_zone':
        return zone ? `${name} est entré dans « ${zone} ».` : `${name} est entré dans une zone interdite.`;
      case 'sos':
        return `Appel au secours : ${name}.`;
      case 'night_movement':
        return `${name} se déplace pendant la nuit.`;
      case 'speeding':
        return `${name} va trop vite : il est peut-être dans un véhicule.`;
      case 'arrived':
        return zone ? `${name} est arrivé à « ${zone} ».` : `${name} est arrivé.`;
      case 'immobile':
        return `${name} ne bouge plus depuis longtemps : allez voir.`;
      case 'isolated':
        return `${name} s’est écarté du troupeau.`;
      case 'silent':
        return `${name} ne donne plus de nouvelles.`;
      case 'low_battery':
        return `La batterie de ${name} est presque vide.`;
      case 'not_returned':
        return `${name} n’est pas rentré à l’heure prévue.`;
      default:
        return `Nouvelle alerte pour ${name}.`;
    }
  })();
  const severity = SEVERITY[kind] ?? 'warning';
  const title = severity === 'critical' ? `Urgent — ${name}` : name;
  return { title, body };
}
