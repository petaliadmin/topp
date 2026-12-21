import { ApiProperty, ApiPropertyOptional } from '@nestjs/swagger';
import { Type } from 'class-transformer';
import {
  ArrayMaxSize,
  ArrayMinSize,
  IsArray,
  IsBoolean,
  IsIn,
  IsInt,
  IsNumber,
  IsOptional,
  IsString,
  Length,
  Max,
  Min,
  Matches,
  ValidateNested,
} from 'class-validator';

export const ZONE_KINDS = ['allowed', 'forbidden'] as const;
export type ZoneKind = (typeof ZONE_KINDS)[number];

/** Une zone ne compte pas plus de sommets : au-delà, c'est une erreur de saisie. */
export const MAX_ZONE_POINTS = 100;
export const MAX_ZONES_PER_TRACKER = 20;

export class PointDto {
  @ApiProperty({ example: 15.345 })
  @IsNumber({ allowNaN: false, allowInfinity: false })
  @Min(-90)
  @Max(90)
  lat!: number;

  @ApiProperty({ example: -15.395 })
  @IsNumber({ allowNaN: false, allowInfinity: false })
  @Min(-180)
  @Max(180)
  lng!: number;
}

/** Heure locale du Sénégal, « HH:MM ». */
export const CLOCK = /^([01]\d|2[0-3]):[0-5]\d$/;

export class ZoneInputDto {
  @ApiProperty({ example: 'Pâturage nord' })
  @IsString()
  @Length(1, 40)
  name!: string;

  @ApiProperty({
    enum: ZONE_KINDS,
    description: 'allowed : alerte à la sortie ; forbidden : alerte à l’entrée',
  })
  @IsIn(ZONE_KINDS)
  kind!: ZoneKind;

  @ApiPropertyOptional({
    type: [PointDto],
    description: 'Sommets d’une zone dessinée (3 à 100), sans répéter le premier',
  })
  @IsOptional()
  @IsArray()
  @ArrayMinSize(3)
  @ArrayMaxSize(MAX_ZONE_POINTS)
  @ValidateNested({ each: true })
  @Type(() => PointDto)
  points?: PointDto[];

  @ApiPropertyOptional({ type: PointDto, description: 'Centre d’une zone ronde' })
  @IsOptional()
  @ValidateNested()
  @Type(() => PointDto)
  center?: PointDto;

  @ApiPropertyOptional({ example: 500, description: 'Rayon d’une zone ronde, de 50 m à 200 km' })
  @IsOptional()
  @IsInt()
  @Min(50)
  @Max(200_000)
  radiusM?: number;

  @ApiPropertyOptional({
    example: '20:00',
    description: 'Zone active seulement à partir de cette heure (enclos de nuit)',
  })
  @IsOptional()
  @Matches(CLOCK, { message: 'Heure attendue au format HH:MM' })
  activeFrom?: string;

  @ApiPropertyOptional({ example: '06:00', description: 'Fin de la plage active' })
  @IsOptional()
  @Matches(CLOCK, { message: 'Heure attendue au format HH:MM' })
  activeUntil?: string;

  @ApiPropertyOptional({
    default: false,
    description: 'Zone autorisée : prévenir aussi à l’arrivée (maison, école, quai)',
  })
  @IsOptional()
  @IsBoolean()
  notifyArrival?: boolean;

  @ApiPropertyOptional({
    default: 2,
    description: 'Positions de suite nécessaires pour changer d’état (contre les sauts du GPS)',
  })
  @IsOptional()
  @IsInt()
  @Min(1)
  @Max(5)
  confirmations?: number;
}

export class ZoneDto {
  @ApiProperty() id!: string;
  @ApiProperty() trackerId!: string;
  @ApiPropertyOptional({ nullable: true }) name!: string | null;
  @ApiProperty({ enum: ZONE_KINDS }) kind!: ZoneKind;
  @ApiProperty({ enum: ['circle', 'polygon'] }) shape!: 'circle' | 'polygon';
  @ApiPropertyOptional({ type: PointDto }) center?: PointDto;
  @ApiPropertyOptional() radiusM?: number;
  @ApiPropertyOptional({ type: [PointDto] }) points?: PointDto[];
  @ApiProperty({ description: 'Hors d’une zone autorisée, ou dans une zone interdite' })
  isViolated!: boolean;
  @ApiProperty({ description: 'Zone de l’ancienne API (une par traceur)' })
  isPrimary!: boolean;
  @ApiProperty() confirmations!: number;
  @ApiPropertyOptional({ nullable: true, example: '20:00' }) activeFrom!: string | null;
  @ApiPropertyOptional({ nullable: true, example: '06:00' }) activeUntil!: string | null;
  @ApiProperty() notifyArrival!: boolean;
}
