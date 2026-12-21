import { ApiProperty } from '@nestjs/swagger';
import { IsIn, IsString, Length, Matches } from 'class-validator';

export class PushDeviceDto {
  @ApiProperty({ description: 'Jeton Firebase du téléphone' })
  @IsString()
  @Length(20, 4096)
  @Matches(/^[A-Za-z0-9_:\-.]+$/)
  token!: string;

  @ApiProperty({ enum: ['android', 'ios'] })
  @IsIn(['android', 'ios'])
  platform!: 'android' | 'ios';
}

export class FlushResultDto {
  @ApiProperty() alerts!: number;
  @ApiProperty() sent!: number;
  @ApiProperty() removedTokens!: number;
}
