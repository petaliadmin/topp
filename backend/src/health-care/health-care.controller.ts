import {
  Body,
  Controller,
  Delete,
  Get,
  HttpCode,
  Param,
  ParseUUIDPipe,
  Post,
  Put,
  Query,
} from '@nestjs/common';
import { ApiBearerAuth, ApiOperation, ApiTags } from '@nestjs/swagger';
import { CurrentUser } from '../auth/auth.guard';
import type { AuthUser } from '../auth/token-verifier';
import {
  CareDto,
  CareInputDto,
  HealthWatchDto,
  NearbyQueryDto,
  WaterPointDto,
  WaterPointInputDto,
  WaterStatusDto,
} from './health-care.dto';
import { HealthCareService } from './health-care.service';

const Id = (name: string) => Param(name, new ParseUUIDPipe());

@ApiTags('santé')
@ApiBearerAuth()
@Controller()
export class HealthCareController {
  constructor(private readonly health: HealthCareService) {}

  @Put('trackers/:id/health-watch')
  @HttpCode(204)
  @ApiOperation({ summary: 'Alerte d’immobilité prolongée en journée (propriétaire)' })
  setHealthWatch(
    @CurrentUser() user: AuthUser,
    @Id('id') id: string,
    @Body() body: HealthWatchDto,
  ): Promise<void> {
    return this.health.setHealthWatch(user.id, id, body.stillMinutes);
  }

  @Get('herds/:id/care')
  @ApiOperation({ summary: 'Carnet sanitaire du troupeau' })
  care(@CurrentUser() user: AuthUser, @Id('id') id: string): Promise<CareDto[]> {
    return this.health.care(user.id, id);
  }

  @Post('herds/:id/care')
  @ApiOperation({ summary: 'Note un soin : vaccin, déparasitage… (propriétaire)' })
  addCare(@CurrentUser() user: AuthUser, @Id('id') id: string, @Body() body: CareInputDto): Promise<CareDto> {
    return this.health.addCare(user.id, id, body);
  }

  @Delete('care/:careId')
  @HttpCode(204)
  @ApiOperation({ summary: 'Retire une ligne du carnet (propriétaire)' })
  removeCare(@CurrentUser() user: AuthUser, @Id('careId') careId: string): Promise<void> {
    return this.health.removeCare(user.id, careId);
  }

  @Get('water-points')
  @ApiOperation({ summary: 'Points d’eau et pâturages autour d’un point' })
  waterPoints(@CurrentUser() user: AuthUser, @Query() query: NearbyQueryDto): Promise<WaterPointDto[]> {
    return this.health.waterPoints(user.id, query);
  }

  @Post('water-points')
  @ApiOperation({ summary: 'Ajoute un point d’eau ou un pâturage' })
  addWaterPoint(@CurrentUser() user: AuthUser, @Body() body: WaterPointInputDto): Promise<{ id: string }> {
    return this.health.addWaterPoint(user.id, body);
  }

  @Put('water-points/:pointId/status')
  @HttpCode(204)
  @ApiOperation({ summary: 'Signale l’état : en service, à sec, en panne' })
  setStatus(
    @CurrentUser() user: AuthUser,
    @Id('pointId') pointId: string,
    @Body() body: WaterStatusDto,
  ): Promise<void> {
    return this.health.setWaterStatus(user.id, pointId, body.status);
  }

  @Delete('water-points/:pointId')
  @HttpCode(204)
  @ApiOperation({ summary: 'Supprime un point d’eau (celui qui l’a ajouté)' })
  removeWaterPoint(@CurrentUser() user: AuthUser, @Id('pointId') pointId: string): Promise<void> {
    return this.health.removeWaterPoint(user.id, pointId);
  }
}
