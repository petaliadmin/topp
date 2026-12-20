import { ApiProperty, ApiPropertyOptional } from '@nestjs/swagger';
import { Type } from 'class-transformer';
import {
  ArrayMaxSize,
  ArrayMinSize,
  IsArray,
  IsInt,
  IsISO8601,
  IsNumber,
  IsOptional,
  Max,
  Min,
  ValidateNested,
} from 'class-validator';

export const MAX_BATCH = 500;

export class PositionDto {
  @ApiProperty({ example: '2026-12-19T10:30:00Z' })
  @IsISO8601({ strict: true })
  recordedAt!: string;

  @ApiProperty({ example: 14.791 })
  @IsNumber({ allowNaN: false, allowInfinity: false })
  @Min(-90)
  @Max(90)
  lat!: number;

  @ApiProperty({ example: -16.926 })
  @IsNumber({ allowNaN: false, allowInfinity: false })
  @Min(-180)
  @Max(180)
  lng!: number;

  @ApiPropertyOptional({ default: 0 })
  @IsOptional()
  @IsNumber({ allowNaN: false, allowInfinity: false })
  @Min(0)
  @Max(400)
  speedKmh?: number;

  @ApiPropertyOptional({ default: 0 })
  @IsOptional()
  @IsNumber({ allowNaN: false, allowInfinity: false })
  @Min(0)
  @Max(360)
  heading?: number;

  @ApiPropertyOptional()
  @IsOptional()
  @IsNumber({ allowNaN: false, allowInfinity: false })
  @Min(0)
  @Max(100_000)
  accuracyM?: number;

  @ApiPropertyOptional()
  @IsOptional()
  @IsInt()
  @Min(0)
  @Max(100)
  battery?: number;
}

export class PositionBatchDto {
  @ApiProperty({ type: [PositionDto], maxItems: MAX_BATCH })
  @IsArray()
  @ArrayMinSize(1)
  @ArrayMaxSize(MAX_BATCH)
  @ValidateNested({ each: true })
  @Type(() => PositionDto)
  positions!: PositionDto[];
}

export class HistoryQueryDto {
  @ApiPropertyOptional({
    description: 'Début du trajet. Par défaut : il y a 24 heures. Au plus 7 jours.',
  })
  @IsOptional()
  @IsISO8601({ strict: true })
  since?: string;
}

export class PositionPointDto {
  @ApiProperty() recordedAt!: string;
  @ApiProperty() lat!: number;
  @ApiProperty() lng!: number;
  @ApiProperty() speedKmh!: number;
  @ApiProperty() heading!: number;
}

export class PositionBatchResultDto {
  @ApiProperty({ description: 'Positions nouvellement enregistrées' })
  accepted!: number;

  @ApiProperty({ description: 'Positions déjà reçues, ignorées sans erreur' })
  duplicates!: number;

  @ApiProperty({
    description:
      'Positions refusées car trop anciennes, dans le futur ou au point (0, 0). ' +
      'Le téléphone peut les oublier.',
  })
  rejected!: number;
}
