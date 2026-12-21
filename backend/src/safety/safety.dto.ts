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
  @ApiProperty({ enum: ['left_zone', 'entered_zone', 'sos', 'not_returned', 'night_movement'] })
  kind!: 'left_zone' | 'entered_zone' | 'sos' | 'not_returned' | 'night_movement';
  @ApiPropertyOptional({ nullable: true, description: 'Zone concernée, si elle a un nom' })
  zoneName!: string | null;
  @ApiPropertyOptional({ nullable: true, description: 'Distance parcourue la nuit, en mètres' })
  movedM!: number | null;
  @ApiProperty() occurredAt!: string;
  @ApiPropertyOptional({ nullable: true }) lat!: number | null;
  @ApiPropertyOptional({ nullable: true }) lng!: number | null;
}
