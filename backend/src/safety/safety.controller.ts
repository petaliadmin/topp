import { Body, Controller, Delete, Get, HttpCode, Param, ParseUUIDPipe, Post, Put, Query } from '@nestjs/common';
import { ApiBearerAuth, ApiOperation, ApiTags } from '@nestjs/swagger';
import { Throttle } from '@nestjs/throttler';
import { CurrentUser } from '../auth/auth.guard';
import type { AuthUser } from '../auth/token-verifier';
import { GeofenceDto } from '../trackers/trackers.dto';
import {
  AlertDto,
  AlertsQueryDto,
  GeofenceInputDto,
  NightWatchDto,
  ReturnInputDto,
  TheftWatchDto,
} from './safety.dto';
import { SafetyService } from './safety.service';

const TrackerId = () => Param('id', new ParseUUIDPipe());

@ApiTags('sécurité')
@ApiBearerAuth()
@Controller()
export class SafetyController {
  constructor(private readonly safety: SafetyService) {}

  @Put('trackers/:id/geofence')
  @ApiOperation({ summary: 'Place ou déplace la zone d’alerte (propriétaire)' })
  setGeofence(
    @CurrentUser() user: AuthUser,
    @TrackerId() id: string,
    @Body() body: GeofenceInputDto,
  ): Promise<GeofenceDto> {
    return this.safety.setGeofence(user.id, id, body);
  }

  @Delete('trackers/:id/geofence')
  @HttpCode(204)
  @ApiOperation({ summary: 'Retire la zone d’alerte (propriétaire)' })
  removeGeofence(@CurrentUser() user: AuthUser, @TrackerId() id: string): Promise<void> {
    return this.safety.removeGeofence(user.id, id);
  }

  @Put('trackers/:id/return')
  @HttpCode(204)
  @ApiOperation({ summary: 'Heure de retour prévue, ou null pour l’annuler (propriétaire)' })
  setReturn(
    @CurrentUser() user: AuthUser,
    @TrackerId() id: string,
    @Body() body: ReturnInputDto,
  ): Promise<void> {
    return this.safety.setReturn(user.id, id, body.returnBy);
  }

  @Put('trackers/:id/night-watch')
  @HttpCode(204)
  @ApiOperation({ summary: 'Surveillance des déplacements de nuit (propriétaire)' })
  setNightWatch(
    @CurrentUser() user: AuthUser,
    @TrackerId() id: string,
    @Body() body: NightWatchDto,
  ): Promise<void> {
    return this.safety.setNightWatch(user.id, id, body);
  }

  @Delete('trackers/:id/night-watch')
  @HttpCode(204)
  @ApiOperation({ summary: 'Arrête la surveillance de nuit (propriétaire)' })
  stopNightWatch(@CurrentUser() user: AuthUser, @TrackerId() id: string): Promise<void> {
    return this.safety.setNightWatch(user.id, id, null);
  }

  @Put('trackers/:id/theft-watch')
  @HttpCode(204)
  @ApiOperation({ summary: 'Protection contre le vol : vitesse, silence, batterie (propriétaire)' })
  setTheftWatch(
    @CurrentUser() user: AuthUser,
    @TrackerId() id: string,
    @Body() body: TheftWatchDto,
  ): Promise<void> {
    return this.safety.setTheftWatch(user.id, id, body);
  }

  @Post('trackers/:id/sos')
  @Throttle({ default: { limit: 5, ttl: 60_000 } })
  @ApiOperation({ summary: 'Lance un SOS visible par tous les membres' })
  sos(@CurrentUser() user: AuthUser, @TrackerId() id: string): Promise<{ id: number }> {
    return this.safety.sos(user.id, id);
  }

  @Get('alerts')
  @ApiOperation({ summary: 'Alertes de mes traceurs, les plus récentes d’abord' })
  alerts(@CurrentUser() user: AuthUser, @Query() query: AlertsQueryDto): Promise<AlertDto[]> {
    return this.safety.alerts(user.id, query.limit);
  }
}
