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
import { ProfileController } from './profile/profile.controller';
import { ProfileService } from './profile/profile.service';
import { TheftController } from './theft/theft.controller';
import { TheftService } from './theft/theft.service';
import { HealthCareController } from './health-care/health-care.controller';
import { HealthCareService } from './health-care/health-care.service';
import { HerdsController } from './herds/herds.controller';
import { HerdsService } from './herds/herds.service';
import { ZonesController } from './zones/zones.controller';
import { ZonesService } from './zones/zones.service';
import { SafetyController } from './safety/safety.controller';
import { SafetyService } from './safety/safety.service';
import { SharingController } from './sharing/sharing.controller';
import { SharingService } from './sharing/sharing.service';
import { TrackersController } from './trackers/trackers.controller';
import { TrackersService } from './trackers/trackers.service';
import { PushController } from './push/push.controller';
import { PUSH_FETCH, PushService } from './push/push.service';

@Module({
  imports: [
    ConfigModule,
    DatabaseModule,
    // 120 requêtes par minute et par compte : un téléphone envoie un lot
    // toutes les 30 secondes au plus.
    ThrottlerModule.forRoot([{ ttl: 60_000, limit: 120 }]),
  ],
  controllers: [
    HealthController,
    TrackersController,
    PositionsController,
    SafetyController,
    SharingController,
    ProfileController,
    ZonesController,
    HerdsController,
    TheftController,
    HealthCareController,
    PushController,
  ],
  providers: [
    TokenVerifier,
    TrackersService,
    PositionsService,
    SafetyService,
    SharingService,
    ProfileService,
    ZonesService,
    HerdsService,
    TheftService,
    HealthCareService,
    PushService,
    // Remplacé dans les tests par un faux Firebase.
    { provide: PUSH_FETCH, useValue: ((input, init) => fetch(input, init)) satisfies typeof fetch },
    // L'ordre compte : on identifie l'utilisateur avant de le limiter.
    { provide: APP_GUARD, useClass: AuthGuard },
    { provide: APP_GUARD, useClass: UserThrottlerGuard },
    { provide: APP_INTERCEPTOR, useClass: RequestLoggerInterceptor },
  ],
})
export class AppModule {}
