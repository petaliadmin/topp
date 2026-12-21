import { Body, Controller, Delete, Headers, HttpCode, NotFoundException, Param, Post, Put, UnauthorizedException, Inject } from '@nestjs/common';
import { ApiBearerAuth, ApiExcludeEndpoint, ApiOperation, ApiTags } from '@nestjs/swagger';
import { SkipThrottle } from '@nestjs/throttler';
import { timingSafeEqual } from 'node:crypto';
import { CurrentUser, Public } from '../auth/auth.guard';
import type { AuthUser } from '../auth/token-verifier';
import { ENV, Env } from '../config/env';
import { FlushResultDto, PushDeviceDto } from './push.dto';
import { PushService } from './push.service';

@ApiTags('notifications')
@Controller()
export class PushController {
  constructor(
    private readonly push: PushService,
    @Inject(ENV) private readonly env: Env,
  ) {}

  @Put('me/devices')
  @HttpCode(204)
  @ApiBearerAuth()
  @ApiOperation({ summary: 'Enregistre ce téléphone pour recevoir les alertes' })
  async register(@CurrentUser() user: AuthUser, @Body() body: PushDeviceDto): Promise<void> {
    await this.push.register(user.id, body.token, body.platform);
  }

  @Delete('me/devices/:token')
  @HttpCode(204)
  @ApiBearerAuth()
  @ApiOperation({ summary: 'Ce téléphone ne reçoit plus les alertes (déconnexion)' })
  async unregister(@CurrentUser() user: AuthUser, @Param('token') token: string): Promise<void> {
    await this.push.unregister(user.id, token);
  }

  /** Appelée par la base (pg_net) : protégée par un secret partagé. */
  @Post('push/flush')
  @Public()
  @SkipThrottle()
  @HttpCode(200)
  @ApiExcludeEndpoint()
  flush(@Headers('x-push-secret') secret: string | undefined): Promise<FlushResultDto> {
    const expected = this.env.pushSecret;
    if (!expected) throw new NotFoundException();
    const given = Buffer.from(secret ?? '');
    const wanted = Buffer.from(expected);
    if (given.length !== wanted.length || !timingSafeEqual(given, wanted)) {
      throw new UnauthorizedException();
    }
    return this.push.flush();
  }
}
