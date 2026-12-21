import { ApiProperty } from '@nestjs/swagger';
import {
  ArrayMaxSize,
  IsArray,
  IsIn,
  IsInt,
  IsString,
  IsUUID,
  Length,
  Max,
  Min,
  ValidateIf,
} from 'class-validator';

export const SPECIES = ['bovins', 'ovins', 'caprins', 'mixte', 'chevaux', 'autre'] as const;
export type Species = (typeof SPECIES)[number];

export const MAX_HERDS = 50;
export const MAX_COLLARS_PER_HERD = 200;

export class HerdInputDto {
  @ApiProperty({ example: 'Troupeau de Samba' })
  @IsString()
  @Length(1, 40)
  name!: string;

  @ApiProperty({ enum: SPECIES, example: 'bovins' })
  @IsIn(SPECIES)
  species!: Species;

  @ApiProperty({ example: 40, description: 'Nombre réel de bêtes, colliers ou non' })
  @IsInt()
  @Min(1)
  @Max(10000)
  headCount!: number;

  @ApiProperty({
    nullable: true,
    example: 500,
    description: 'Alerte si un collier s’éloigne des autres de plus de (100 m à 10 km)',
  })
  @ValidateIf((_, v) => v !== null)
  @IsInt()
  @Min(100)
  @Max(10000)
  isolationM!: number | null;
}

export class HerdCollarsDto {
  @ApiProperty({ type: [String], description: 'Colliers du troupeau (les autres en sortent)' })
  @IsArray()
  @ArrayMaxSize(MAX_COLLARS_PER_HERD)
  @IsUUID('all', { each: true })
  trackerIds!: string[];
}

export class CopySettingsDto {
  @ApiProperty({ description: 'Collier dont les réglages servent de modèle' })
  @IsUUID()
  fromTrackerId!: string;
}

export class HerdDto {
  @ApiProperty() id!: string;
  @ApiProperty() name!: string;
  @ApiProperty({ enum: SPECIES }) species!: Species;
  @ApiProperty() headCount!: number;
  @ApiProperty({ nullable: true }) isolationM!: number | null;
  @ApiProperty() isOwner!: boolean;
  @ApiProperty({ type: [String], description: 'Colliers visibles par l’utilisateur' })
  trackerIds!: string[];
  @ApiProperty({
    nullable: true,
    description: 'Prochain rappel du carnet sanitaire',
    example: { label: 'PPCB', dueOn: '2027-06-01' },
  })
  nextCare!: { label: string; dueOn: string } | null;
}
