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
  Req,
  Res,
} from '@nestjs/common';
import { ApiBearerAuth, ApiExcludeEndpoint, ApiOperation, ApiTags } from '@nestjs/swagger';
import { Throttle } from '@nestjs/throttler';
import type { Request, Response } from 'express';
import { randomBytes } from 'node:crypto';
import { CurrentUser, Public } from '../auth/auth.guard';
import type { AuthUser } from '../auth/token-verifier';
import { ENV, Env } from '../config/env';
import { CreatedShareLinkDto, CreateShareLinkDto, SharedPositionDto, ShareLinkDto } from './sharing.dto';
import { sharePage } from './share-page';
import { SharingService } from './sharing.service';

@ApiTags('partage')
@Controller()
export class SharingController {
  constructor(
    private readonly sharing: SharingService,
    @Inject(ENV) private readonly env: Env,
  ) {}

  @Post('trackers/:id/share-links')
  @ApiBearerAuth()
  @ApiOperation({ summary: 'Crée un lien de suivi en direct, valable un temps limité' })
  async create(
    @CurrentUser() user: AuthUser,
    @Param('id', new ParseUUIDPipe()) id: string,
    @Body() body: CreateShareLinkDto,
    @Req() request: Request,
  ): Promise<CreatedShareLinkDto> {
    const { token, ...link } = await this.sharing.create(user.id, id, body.durationMinutes);
    const base = this.env.publicUrl ?? `${request.protocol}://${request.get('host')}`;
    return { ...link, url: `${base}/s/${token}` };
  }

  @Get('trackers/:id/share-links')
  @ApiBearerAuth()
  @ApiOperation({ summary: 'Liens de suivi encore actifs' })
  list(
    @CurrentUser() user: AuthUser,
    @Param('id', new ParseUUIDPipe()) id: string,
  ): Promise<ShareLinkDto[]> {
    return this.sharing.list(user.id, id);
  }

  @Delete('share-links/:linkId')
  @HttpCode(204)
  @ApiBearerAuth()
  @ApiOperation({ summary: 'Arrête un lien de suivi tout de suite' })
  revoke(
    @CurrentUser() user: AuthUser,
    @Param('linkId', new ParseUUIDPipe()) linkId: string,
  ): Promise<void> {
    return this.sharing.revoke(user.id, linkId);
  }

  @Get('s/:token/data')
  @Public()
  @Throttle({ default: { limit: 30, ttl: 60_000 } })
  @ApiOperation({ summary: 'Position vue par le destinataire d’un lien (sans connexion)' })
  async data(@Param('token') token: string, @Res({ passthrough: true }) res: Response): Promise<SharedPositionDto> {
    res.setHeader('Cache-Control', 'no-store');
    res.setHeader('X-Robots-Tag', 'noindex');
    return this.sharing.resolve(token);
  }

  @Get('s/:token')
  @Public()
  @Throttle({ default: { limit: 30, ttl: 60_000 } })
  @ApiExcludeEndpoint()
  page(@Res() res: Response): void {
    const nonce = randomBytes(16).toString('base64');
    res.setHeader(
      'Content-Security-Policy',
      [
        "default-src 'none'",
        `script-src 'nonce-${nonce}'`,
        `style-src 'nonce-${nonce}'`,
        'img-src https://tile.openstreetmap.org',
        "connect-src 'self'",
        "base-uri 'none'",
        "form-action 'none'",
        "frame-ancestors 'none'",
      ].join('; '),
    );
    res.setHeader('Cache-Control', 'no-store');
    res.setHeader('X-Robots-Tag', 'noindex');
    res.type('html').send(sharePage(nonce));
  }
}
