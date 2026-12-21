import { ApiProperty } from '@nestjs/swagger';
import { IsInt, Max, Min } from 'class-validator';

export class CreateShareLinkDto {
  @ApiProperty({ example: 60, description: 'Durée de 15 minutes à 7 jours' })
  @IsInt()
  @Min(15)
  @Max(7 * 24 * 60)
  durationMinutes!: number;
}

export class ShareLinkDto {
  @ApiProperty() id!: string;
  @ApiProperty() expiresAt!: string;
}

export class CreatedShareLinkDto extends ShareLinkDto {
  @ApiProperty({ description: 'À envoyer : il ne sera plus jamais affiché.' })
  url!: string;
}

export class SharedPositionDto {
  @ApiProperty() name!: string;
  @ApiProperty() type!: string;
  @ApiProperty() expiresAt!: string;
  @ApiProperty({ nullable: true })
  position!: { lat: number; lng: number; recordedAt: string; speedKmh: number } | null;
}
