import {
  Body,
  Controller,
  Delete,
  Get,
  HttpCode,
  Inject,
  Param,
  ParseUUIDPipe,
  Post,
  Put,
  Req,
  Res,
} from '@nestjs/common';
import { ApiBearerAuth, ApiOperation, ApiTags } from '@nestjs/swagger';
import { Throttle } from '@nestjs/throttler';
import type { Request, Response } from 'express';
import { CurrentUser, Public } from '../auth/auth.guard';
import type { AuthUser } from '../auth/token-verifier';
import { ENV, Env } from '../config/env';
import {
  CommunityAlertDto,
  DocumentLinkDto,
  ReportTheftDto,
  TheftReportDto,
  WatchDto,
  WatchInputDto,
} from './theft.dto';
import { TheftService } from './theft.service';

@ApiTags('vol')
@Controller()
export class TheftController {
  constructor(
    private readonly theft: TheftService,
    @Inject(ENV) private readonly env: Env,
  ) {}

  @Post('trackers/:id/theft-reports')
  @ApiBearerAuth()
  @ApiOperation({ summary: 'Déclare un vol (propriétaire)' })
  report(
    @CurrentUser() user: AuthUser,
    @Param('id', new ParseUUIDPipe()) id: string,
    @Body() body: ReportTheftDto,
  ): Promise<TheftReportDto> {
    return this.theft.report(user.id, id, body);
  }

  @Get('theft-reports')
  @ApiBearerAuth()
  @ApiOperation({ summary: 'Déclarations de vol de mes traceurs' })
  list(@CurrentUser() user: AuthUser): Promise<TheftReportDto[]> {
    return this.theft.list(user.id);
  }

  @Put('theft-reports/:reportId/found')
  @ApiBearerAuth()
  @ApiOperation({ summary: 'Marque l’animal comme retrouvé (propriétaire)' })
  found(
    @CurrentUser() user: AuthUser,
    @Param('reportId', new ParseUUIDPipe()) reportId: string,
  ): Promise<TheftReportDto> {
    return this.theft.markFound(user.id, reportId);
  }

  @Post('theft-reports/:reportId/document')
  @ApiBearerAuth()
  @ApiOperation({ summary: 'Lien de 30 jours vers le dossier PDF pour la plainte (propriétaire)' })
  document(
    @CurrentUser() user: AuthUser,
    @Param('reportId', new ParseUUIDPipe()) reportId: string,
    @Req() request: Request,
  ): Promise<DocumentLinkDto> {
    const base = this.env.publicUrl ?? `${request.protocol}://${request.get('host')}`;
    return this.theft.createDocument(user.id, reportId, base);
  }

  @Get('d/:token')
  @Public()
  @Throttle({ default: { limit: 20, ttl: 60_000 } })
  @ApiOperation({ summary: 'Dossier de vol en PDF (lien partagé, sans connexion)' })
  async pdf(@Param('token') token: string, @Res() res: Response): Promise<void> {
    const pdf = await this.theft.document(token);
    res.setHeader('Content-Type', 'application/pdf');
    res.setHeader('Content-Disposition', 'inline; filename="dossier-de-vol-topp.pdf"');
    res.setHeader('Cache-Control', 'no-store');
    res.setHeader('X-Robots-Tag', 'noindex');
    res.send(pdf);
  }

  @Get('community/watch')
  @ApiBearerAuth()
  @ApiOperation({ summary: 'Mon inscription à l’alerte entre éleveurs' })
  getWatch(@CurrentUser() user: AuthUser): Promise<WatchDto | null> {
    return this.theft.getWatch(user.id);
  }

  @Put('community/watch')
  @ApiBearerAuth()
  @ApiOperation({ summary: 'M’inscrire : être prévenu des vols autour de moi' })
  setWatch(@CurrentUser() user: AuthUser, @Body() body: WatchInputDto): Promise<WatchDto> {
    return this.theft.setWatch(user.id, body);
  }

  @Delete('community/watch')
  @HttpCode(204)
  @ApiBearerAuth()
  @ApiOperation({ summary: 'Me désinscrire' })
  stopWatch(@CurrentUser() user: AuthUser): Promise<void> {
    return this.theft.stopWatch(user.id);
  }

  @Get('community/alerts')
  @ApiBearerAuth()
  @ApiOperation({ summary: 'Vols signalés autour de moi (48 h)' })
  communityAlerts(@CurrentUser() user: AuthUser): Promise<CommunityAlertDto[]> {
    return this.theft.communityAlerts(user.id);
  }
}
