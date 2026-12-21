import { ApiProperty, ApiPropertyOptional } from '@nestjs/swagger';
import { IsBoolean, IsIn, IsOptional, IsString, Length, Matches } from 'class-validator';
import { PROTOCOLS, Protocol, TRACKER_TYPES, TrackerType } from './identifiers';
import { NightWatchDto, TheftWatchDto } from '../safety/safety.dto';
import { ZoneDto } from '../zones/zones.dto';

export class CreateTrackerDto {
  @ApiProperty({ example: 'Jakarta de Modou' })
  @IsString()
  @Length(1, 60)
  @Matches(/\S/, { message: 'le nom ne peut pas être vide' })
  name!: string;

  @ApiProperty({ enum: TRACKER_TYPES })
  @IsIn(TRACKER_TYPES)
  type!: TrackerType;

  @ApiProperty({ enum: PROTOCOLS })
  @IsIn(PROTOCOLS)
  protocol!: Protocol;

  @ApiPropertyOptional({
    description: 'IMEI ou numéro du boîtier. Absent pour un téléphone : le serveur le crée.',
    example: '490154203237518',
  })
  @IsOptional()
  @IsString()
  @Length(4, 32)
  identifier?: string;

  @ApiPropertyOptional({
    description: 'Obligatoire pour suivre une personne : elle a donné son accord.',
  })
  @IsOptional()
  @IsBoolean()
  consent?: boolean;
}

export class LastPositionDto {
  @ApiProperty() recordedAt!: string;
  @ApiProperty() lat!: number;
  @ApiProperty() lng!: number;
  @ApiProperty() speedKmh!: number;
  @ApiProperty() heading!: number;
  @ApiPropertyOptional({ nullable: true }) battery!: number | null;
}

export class GeofenceDto {
  @ApiProperty() lat!: number;
  @ApiProperty() lng!: number;
  @ApiProperty() radiusM!: number;
  @ApiProperty({ description: 'Hors de la zone à la dernière position' })
  isOutside!: boolean;
}

export class TrackerDto {
  @ApiProperty() id!: string;
  @ApiProperty() name!: string;
  @ApiProperty({ enum: TRACKER_TYPES }) type!: TrackerType;
  @ApiProperty({ enum: PROTOCOLS }) protocol!: Protocol;
  @ApiProperty() identifier!: string;
  @ApiProperty({ enum: ['owner', 'viewer'] }) role!: 'owner' | 'viewer';
  @ApiPropertyOptional({ type: LastPositionDto, nullable: true })
  lastPosition!: LastPositionDto | null;
  @ApiPropertyOptional({ type: GeofenceDto, nullable: true })
  geofence!: GeofenceDto | null;
  @ApiPropertyOptional({ nullable: true, description: 'Heure de retour prévue' })
  returnBy!: string | null;
  @ApiPropertyOptional({ nullable: true, description: 'Troupeau du collier' })
  herdId!: string | null;
  @ApiProperty({ description: 'Un vol est déclaré et pas encore retrouvé' })
  stolen!: boolean;
  @ApiPropertyOptional({ nullable: true, description: 'Alerte d’immobilité en journée, en minutes' })
  stillMinutes!: number | null;
  @ApiPropertyOptional({
    nullable: true,
    description: 'Dernière connexion du boîtier à la passerelle, même sans position',
  })
  deviceSeenAt!: string | null;
  @ApiPropertyOptional({ type: NightWatchDto, nullable: true })
  nightWatch!: NightWatchDto | null;
  @ApiPropertyOptional({ type: TheftWatchDto, nullable: true })
  theftWatch!: TheftWatchDto | null;
  @ApiProperty({ type: [ZoneDto], description: 'Toutes les zones actives' })
  zones!: ZoneDto[];
}
