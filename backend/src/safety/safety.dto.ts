import { ApiProperty, ApiPropertyOptional } from '@nestjs/swagger';
import { Type } from 'class-transformer';
import {
  IsInt,
  IsISO8601,
  IsNumber,
  IsOptional,
  Matches,
  Max,
  Min,
  ValidateIf,
} from 'class-validator';
import { CLOCK } from '../zones/zones.dto';

export const ALERT_KINDS = [
  'left_zone',
  'entered_zone',
  'sos',
  'not_returned',
  'night_movement',
  'speeding',
  'silent',
  'low_battery',
  'isolated',
  'immobile',
  'arrived',
] as const;
export type AlertKind = (typeof ALERT_KINDS)[number];

export class GeofenceInputDto {
  @ApiProperty({ example: 14.918 })
  @IsNumber({ allowNaN: false, allowInfinity: false })
  @Min(-90)
  @Max(90)
  lat!: number;

  @ApiProperty({ example: -17.12 })
  @IsNumber({ allowNaN: false, allowInfinity: false })
  @Min(-180)
  @Max(180)
  lng!: number;

  @ApiProperty({ example: 1000, description: 'Rayon en mètres, de 50 m à 200 km' })
  @IsInt()
  @Min(50)
  @Max(200_000)
  radiusM!: number;
}

export class ReturnInputDto {
  @ApiProperty({
    nullable: true,
    description: 'Heure de retour prévue, dans les 7 jours. null pour l’annuler.',
  })
  @ValidateIf((_, value) => value !== null)
  @IsISO8601({ strict: true })
  returnBy!: string | null;
}

export class NightWatchDto {
  @ApiProperty({ example: '20:00', description: 'Début de la nuit, heure du Sénégal' })
  @Matches(CLOCK, { message: 'Heure attendue au format HH:MM' })
  from!: string;

  @ApiProperty({ example: '06:00' })
  @Matches(CLOCK, { message: 'Heure attendue au format HH:MM' })
  until!: string;

  @ApiProperty({ example: 300, description: 'Distance depuis le point de repos, de 100 m à 5 km' })
  @IsInt()
  @Min(100)
  @Max(5000)
  distanceM!: number;
}

/** Protection contre le vol ; un champ nul désactive cette alerte. */
export class TheftWatchDto {
  @ApiProperty({ nullable: true, example: 12, description: 'Vitesse au-delà de laquelle alerter (5 à 200 km/h)' })
  @ValidateIf((_, v) => v !== null)
  @IsInt()
  @Min(5)
  @Max(200)
  speedLimitKmh!: number | null;

  @ApiProperty({ nullable: true, example: 240, description: 'Alerte sans position depuis (30 min à 48 h)' })
  @ValidateIf((_, v) => v !== null)
  @IsInt()
  @Min(30)
  @Max(2880)
  silenceMinutes!: number | null;

  @ApiProperty({ nullable: true, example: 20, description: 'Alerte batterie à ce pourcentage (5 à 50)' })
  @ValidateIf((_, v) => v !== null)
  @IsInt()
  @Min(5)
  @Max(50)
  batteryMinPct!: number | null;
}

export class AlertsQueryDto {
  @ApiPropertyOptional({ default: 50, maximum: 200 })
  @IsOptional()
  @Type(() => Number)
  @IsInt()
  @Min(1)
  @Max(200)
  limit?: number;
}

export class AlertDto {
  @ApiProperty() id!: number;
  @ApiProperty() trackerId!: string;
  @ApiProperty({ enum: ALERT_KINDS })
  kind!: AlertKind;
  @ApiPropertyOptional({ nullable: true, description: 'Zone concernée, si elle a un nom' })
  zoneName!: string | null;
  @ApiPropertyOptional({ nullable: true, description: 'Distance parcourue la nuit, en mètres' })
  movedM!: number | null;
  @ApiPropertyOptional({ nullable: true, description: 'Vitesse relevée (alerte de vitesse)' })
  speedKmh!: number | null;
  @ApiPropertyOptional({ nullable: true, description: 'Batterie restante, en %' })
  battery!: number | null;
  @ApiPropertyOptional({ nullable: true, description: 'Dernière position avant le silence' })
  lastSeen!: string | null;
  @ApiPropertyOptional({ nullable: true, description: 'Distance au collier le plus proche (animal isolé)' })
  nearestM!: number | null;
  @ApiPropertyOptional({ nullable: true, description: 'Minutes sans bouger (immobilité)' })
  stillMinutes!: number | null;
  @ApiProperty() occurredAt!: string;
  @ApiPropertyOptional({ nullable: true }) lat!: number | null;
  @ApiPropertyOptional({ nullable: true }) lng!: number | null;
}
