import { ApiProperty, ApiPropertyOptional } from '@nestjs/swagger';
import { Type } from 'class-transformer';
import { IsInt, IsISO8601, IsNumber, IsOptional, Max, Min, ValidateIf } from 'class-validator';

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
  @ApiProperty({ enum: ['left_zone', 'entered_zone', 'sos', 'not_returned'] })
  kind!: 'left_zone' | 'entered_zone' | 'sos' | 'not_returned';
  @ApiPropertyOptional({ nullable: true, description: 'Zone concernée, si elle a un nom' })
  zoneName!: string | null;
  @ApiProperty() occurredAt!: string;
  @ApiPropertyOptional({ nullable: true }) lat!: number | null;
  @ApiPropertyOptional({ nullable: true }) lng!: number | null;
}
