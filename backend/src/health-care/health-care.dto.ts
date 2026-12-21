import { ApiProperty, ApiPropertyOptional } from '@nestjs/swagger';
import { Type } from 'class-transformer';
import {
  IsBoolean,
  IsIn,
  IsInt,
  IsISO8601,
  IsNumber,
  IsOptional,
  IsString,
  Length,
  Max,
  Min,
  ValidateIf,
} from 'class-validator';

export class HealthWatchDto {
  @ApiProperty({
    nullable: true,
    example: 180,
    description: 'Alerte si immobile en journée pendant (60 à 720 min) ; null pour arrêter',
  })
  @ValidateIf((_, v) => v !== null)
  @IsInt()
  @Min(60)
  @Max(720)
  stillMinutes!: number | null;
}

export const CARE_KINDS = ['vaccination', 'deworming', 'treatment', 'vet_visit', 'other'] as const;
export type CareKind = (typeof CARE_KINDS)[number];

export class CareInputDto {
  @ApiProperty({ enum: CARE_KINDS })
  @IsIn(CARE_KINDS)
  kind!: CareKind;

  @ApiProperty({ example: 'PPCB' })
  @IsString()
  @Length(1, 80)
  label!: string;

  @ApiProperty({ example: '2026-12-21' })
  @IsISO8601({ strict: true })
  doneOn!: string;

  @ApiPropertyOptional({ example: '2027-12-21', description: 'Prochain rappel' })
  @IsOptional()
  @IsISO8601({ strict: true })
  nextDue?: string;

  @ApiPropertyOptional({ example: 38, description: 'Têtes concernées' })
  @IsOptional()
  @IsInt()
  @Min(1)
  @Max(10000)
  heads?: number;

  @ApiPropertyOptional()
  @IsOptional()
  @IsString()
  @Length(0, 300)
  note?: string;
}

export class CareDto {
  @ApiProperty() id!: string;
  @ApiProperty() herdId!: string;
  @ApiProperty({ enum: CARE_KINDS }) kind!: CareKind;
  @ApiProperty() label!: string;
  @ApiProperty() doneOn!: string;
  @ApiPropertyOptional({ nullable: true }) nextDue!: string | null;
  @ApiPropertyOptional({ nullable: true }) heads!: number | null;
  @ApiPropertyOptional({ nullable: true }) note!: string | null;
}

export const WATER_KINDS = ['forage', 'puits', 'mare', 'abreuvoir', 'paturage'] as const;
export const WATER_STATUSES = ['ok', 'dry', 'broken'] as const;

export class NearbyQueryDto {
  @ApiProperty()
  @Type(() => Number)
  @IsNumber()
  @Min(-90)
  @Max(90)
  lat!: number;

  @ApiProperty()
  @Type(() => Number)
  @IsNumber()
  @Min(-180)
  @Max(180)
  lng!: number;

  @ApiPropertyOptional({ default: 30, maximum: 100 })
  @IsOptional()
  @Type(() => Number)
  @IsInt()
  @Min(1)
  @Max(100)
  radiusKm?: number;
}

export class WaterPointInputDto {
  @ApiProperty({ enum: WATER_KINDS })
  @IsIn(WATER_KINDS)
  kind!: (typeof WATER_KINDS)[number];

  @ApiProperty({ example: 'Forage de Dahra' })
  @IsString()
  @Length(1, 60)
  name!: string;

  @ApiProperty()
  @IsNumber({ allowNaN: false, allowInfinity: false })
  @Min(-90)
  @Max(90)
  lat!: number;

  @ApiProperty()
  @IsNumber({ allowNaN: false, allowInfinity: false })
  @Min(-180)
  @Max(180)
  lng!: number;

  @ApiProperty({ description: 'Visible des éleveurs à moins de 50 km' })
  @IsBoolean()
  shared!: boolean;
}

export class WaterStatusDto {
  @ApiProperty({ enum: WATER_STATUSES })
  @IsIn(WATER_STATUSES)
  status!: (typeof WATER_STATUSES)[number];
}

export class WaterPointDto {
  @ApiProperty() id!: string;
  @ApiProperty({ enum: WATER_KINDS }) kind!: string;
  @ApiProperty() name!: string;
  @ApiProperty() lat!: number;
  @ApiProperty() lng!: number;
  @ApiProperty() shared!: boolean;
  @ApiProperty({ enum: WATER_STATUSES }) status!: string;
  @ApiProperty() statusAt!: string;
  @ApiProperty() distanceKm!: number;
  @ApiProperty() isOwn!: boolean;
}
