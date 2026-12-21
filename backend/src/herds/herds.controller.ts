import { Body, Controller, Delete, Get, HttpCode, Param, ParseUUIDPipe, Post, Put } from '@nestjs/common';
import { ApiBearerAuth, ApiOperation, ApiTags } from '@nestjs/swagger';
import { CurrentUser } from '../auth/auth.guard';
import type { AuthUser } from '../auth/token-verifier';
import { CopySettingsDto, HerdCollarsDto, HerdDto, HerdInputDto } from './herds.dto';
import { HerdsService } from './herds.service';

const HerdId = () => Param('id', new ParseUUIDPipe());

@ApiTags('troupeaux')
@ApiBearerAuth()
@Controller('herds')
export class HerdsController {
  constructor(private readonly herds: HerdsService) {}

  @Get()
  @ApiOperation({ summary: 'Mes troupeaux, et ceux dont je suis un collier' })
  list(@CurrentUser() user: AuthUser): Promise<HerdDto[]> {
    return this.herds.list(user.id);
  }

  @Post()
  @ApiOperation({ summary: 'Crée un troupeau' })
  create(@CurrentUser() user: AuthUser, @Body() body: HerdInputDto): Promise<HerdDto> {
    return this.herds.create(user.id, body);
  }

  @Put(':id')
  @ApiOperation({ summary: 'Modifie un troupeau (propriétaire)' })
  update(@CurrentUser() user: AuthUser, @HerdId() id: string, @Body() body: HerdInputDto): Promise<HerdDto> {
    return this.herds.update(user.id, id, body);
  }

  @Delete(':id')
  @HttpCode(204)
  @ApiOperation({ summary: 'Supprime le troupeau ; les colliers restent (propriétaire)' })
  remove(@CurrentUser() user: AuthUser, @HerdId() id: string): Promise<void> {
    return this.herds.remove(user.id, id);
  }

  @Put(':id/trackers')
  @ApiOperation({ summary: 'Fixe les colliers du troupeau (propriétaire)' })
  setCollars(
    @CurrentUser() user: AuthUser,
    @HerdId() id: string,
    @Body() body: HerdCollarsDto,
  ): Promise<HerdDto> {
    return this.herds.setCollars(user.id, id, body.trackerIds);
  }

  @Post(':id/copy-settings')
  @ApiOperation({ summary: 'Applique les réglages d’un collier à tout le troupeau (propriétaire)' })
  copySettings(
    @CurrentUser() user: AuthUser,
    @HerdId() id: string,
    @Body() body: CopySettingsDto,
  ): Promise<{ updated: number }> {
    return this.herds.copySettings(user.id, id, body.fromTrackerId);
  }
}
