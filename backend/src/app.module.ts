import { Module } from '@nestjs/common';
import { APP_GUARD, APP_INTERCEPTOR } from '@nestjs/core';
import { ThrottlerModule } from '@nestjs/throttler';
import { AuthGuard } from './auth/auth.guard';
import { TokenVerifier } from './auth/token-verifier';
import { RequestLoggerInterceptor } from './common/request-logger.interceptor';
import { UserThrottlerGuard } from './common/user-throttler.guard';
import { ConfigModule } from './config/config.module';
import { DatabaseModule } from './database/database.module';
import { HealthController } from './health/health.controller';
import { PositionsController } from './positions/positions.controller';
import { PositionsService } from './positions/positions.service';
import { TrackersController } from './trackers/trackers.controller';
import { TrackersService } from './trackers/trackers.service';

@Module({
  imports: [
    ConfigModule,
    DatabaseModule,
    // 120 requêtes par minute et par compte : un téléphone envoie un lot
    // toutes les 30 secondes au plus.
    ThrottlerModule.forRoot([{ ttl: 60_000, limit: 120 }]),
  ],
  controllers: [HealthController, TrackersController, PositionsController],
  providers: [
    TokenVerifier,
    TrackersService,
    PositionsService,
    // L'ordre compte : on identifie l'utilisateur avant de le limiter.
    { provide: APP_GUARD, useClass: AuthGuard },
    { provide: APP_GUARD, useClass: UserThrottlerGuard },
    { provide: APP_INTERCEPTOR, useClass: RequestLoggerInterceptor },
  ],
})
export class AppModule {}
