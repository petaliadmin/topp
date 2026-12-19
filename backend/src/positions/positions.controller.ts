import { Body, Controller, HttpCode, Param, ParseUUIDPipe, Post } from '@nestjs/common';
import { ApiBearerAuth, ApiOperation, ApiTags } from '@nestjs/swagger';
import { CurrentUser } from '../auth/auth.guard';
import type { AuthUser } from '../auth/token-verifier';
import { PositionBatchDto, PositionBatchResultDto } from './positions.dto';
import { PositionsService } from './positions.service';

@ApiTags('positions')
@ApiBearerAuth()
@Controller('trackers/:trackerId/positions')
export class PositionsController {
  constructor(private readonly positions: PositionsService) {}

  @Post()
  @HttpCode(200)
  @ApiOperation({
    summary: 'Envoie un lot de positions du téléphone suivi',
    description: 'Jusqu’à 500 positions. Renvoyer un lot déjà reçu ne crée aucun doublon.',
  })
  record(
    @CurrentUser() user: AuthUser,
    @Param('trackerId', new ParseUUIDPipe()) trackerId: string,
    @Body() batch: PositionBatchDto,
  ): Promise<PositionBatchResultDto> {
    return this.positions.record(user.id, trackerId, batch);
  }
}
