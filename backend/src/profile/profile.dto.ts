import { ApiProperty } from '@nestjs/swagger';
import { IsIn } from 'class-validator';

export const APP_DOMAINS = ['elevage', 'peche', 'famille', 'transport', 'agriculture'] as const;
export type AppDomain = (typeof APP_DOMAINS)[number];

export class UpdateProfileDto {
  @ApiProperty({ enum: APP_DOMAINS, description: 'Domaine choisi à l’entrée de l’application' })
  @IsIn(APP_DOMAINS)
  domain!: AppDomain;
}

export class ProfileDto {
  @ApiProperty({ enum: APP_DOMAINS, nullable: true })
  domain!: AppDomain | null;

  @ApiProperty({ nullable: true, description: 'Date du dernier choix de domaine' })
  domainUpdatedAt!: string | null;
}
