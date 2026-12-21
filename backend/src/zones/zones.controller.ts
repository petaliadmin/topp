import { Body, Controller, Delete, Get, HttpCode, Param, ParseUUIDPipe, Post, Put } from '@nestjs/common';
import { ApiBearerAuth, ApiOperation, ApiTags } from '@nestjs/swagger';
import { CurrentUser } from '../auth/auth.guard';
import type { AuthUser } from '../auth/token-verifier';
import { ZoneDto, ZoneInputDto } from './zones.dto';
import { ZonesService } from './zones.service';

@ApiTags('zones')
@ApiBearerAuth()
@Controller()
export class ZonesController {
  constructor(private readonly zones: ZonesService) {}

  @Get('trackers/:id/zones')
  @ApiOperation({ summary: 'Zones d’un traceur' })
  list(@CurrentUser() user: AuthUser, @Param('id', new ParseUUIDPipe()) id: string): Promise<ZoneDto[]> {
    return this.zones.list(user.id, id);
  }

  @Post('trackers/:id/zones')
  @ApiOperation({ summary: 'Ajoute une zone dessinée ou ronde (propriétaire)' })
  create(
    @CurrentUser() user: AuthUser,
    @Param('id', new ParseUUIDPipe()) id: string,
    @Body() body: ZoneInputDto,
  ): Promise<ZoneDto> {
    return this.zones.create(user.id, id, body);
  }

  @Put('zones/:zoneId')
  @ApiOperation({ summary: 'Modifie une zone (propriétaire)' })
  update(
    @CurrentUser() user: AuthUser,
    @Param('zoneId', new ParseUUIDPipe()) zoneId: string,
    @Body() body: ZoneInputDto,
  ): Promise<ZoneDto> {
    return this.zones.update(user.id, zoneId, body);
  }

  @Delete('zones/:zoneId')
  @HttpCode(204)
  @ApiOperation({ summary: 'Supprime une zone (propriétaire)' })
  remove(@CurrentUser() user: AuthUser, @Param('zoneId', new ParseUUIDPipe()) zoneId: string): Promise<void> {
    return this.zones.remove(user.id, zoneId);
  }
}
