import { Body, Controller, Get, HttpCode, Param, ParseUUIDPipe, Post, Query } from '@nestjs/common';
import { ApiBearerAuth, ApiOperation, ApiTags } from '@nestjs/swagger';
import { CurrentUser } from '../auth/auth.guard';
import type { AuthUser } from '../auth/token-verifier';
import {
  HistoryQueryDto,
  PositionBatchDto,
  PositionBatchResultDto,
  PositionPointDto,
} from './positions.dto';
import { PositionsService } from './positions.service';

@ApiTags('positions')
@ApiBearerAuth()
@Controller('trackers/:trackerId/positions')
export class PositionsController {
  constructor(private readonly positions: PositionsService) {}

  @Get()
  @ApiOperation({ summary: 'Trajet d’un traceur que je possède ou que je suis' })
  history(
    @CurrentUser() user: AuthUser,
    @Param('trackerId', new ParseUUIDPipe()) trackerId: string,
    @Query() query: HistoryQueryDto,
  ): Promise<PositionPointDto[]> {
    return this.positions.history(user.id, trackerId, query.since);
  }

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
