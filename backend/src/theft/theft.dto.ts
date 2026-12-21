import { ApiProperty, ApiPropertyOptional } from '@nestjs/swagger';
import {
  IsBoolean,
  IsISO8601,
  IsInt,
  IsNumber,
  IsOptional,
  IsString,
  Length,
  Max,
  Min,
} from 'class-validator';

export class ReportTheftDto {
  @ApiPropertyOptional({
    description:
      'Dernier moment où l’animal était sûrement en sécurité. Par défaut : juste avant la première alerte des 24 dernières heures.',
  })
  @IsOptional()
  @IsISO8601({ strict: true })
  since?: string;

  @ApiPropertyOptional({ example: 'Disparu du parc la nuit, traces de camion.' })
  @IsOptional()
  @IsString()
  @Length(0, 500)
  note?: string;

  @ApiProperty({ description: 'Prévenir les éleveurs voisins inscrits (sans nom ni numéro)' })
  @IsBoolean()
  shareCommunity!: boolean;
}

export class TheftReportDto {
  @ApiProperty() id!: string;
  @ApiProperty() trackerId!: string;
  @ApiProperty({ enum: ['stolen', 'found'] }) status!: 'stolen' | 'found';
  @ApiProperty() since!: string;
  @ApiProperty() reportedAt!: string;
  @ApiPropertyOptional({ nullable: true }) foundAt!: string | null;
  @ApiPropertyOptional({ nullable: true }) note!: string | null;
  @ApiProperty() sharedWithCommunity!: boolean;
}

export class DocumentLinkDto {
  @ApiProperty({ description: 'Lien vers le dossier PDF, à remettre à la gendarmerie' })
  url!: string;
  @ApiProperty() expiresAt!: string;
}

export class WatchInputDto {
  @ApiProperty({ example: 15.34 })
  @IsNumber({ allowNaN: false, allowInfinity: false })
  @Min(-90)
  @Max(90)
  lat!: number;

  @ApiProperty({ example: -15.4 })
  @IsNumber({ allowNaN: false, allowInfinity: false })
  @Min(-180)
  @Max(180)
  lng!: number;

  @ApiProperty({ example: 20, description: 'Rayon surveillé, de 5 à 100 km' })
  @IsInt()
  @Min(5)
  @Max(100)
  radiusKm!: number;
}

export class WatchDto {
  @ApiProperty({ description: 'Position arrondie au kilomètre' }) lat!: number;
  @ApiProperty() lng!: number;
  @ApiProperty() radiusKm!: number;
}

export class CommunityAlertDto {
  @ApiProperty() id!: number;
  @ApiProperty({ example: '40 bovins' }) label!: string;
  @ApiPropertyOptional({ nullable: true, example: 'nord' }) heading!: string | null;
  @ApiProperty({ enum: ['stolen', 'found'] }) status!: 'stolen' | 'found';
  @ApiProperty() createdAt!: string;
  @ApiProperty({ description: 'Zone arrondie au kilomètre' }) lat!: number;
  @ApiProperty() lng!: number;
  @ApiProperty() distanceKm!: number;
  @ApiProperty({ description: 'Ma propre déclaration' }) isOwn!: boolean;
}
