import { Controller, Get, ServiceUnavailableException } from '@nestjs/common';
import { ApiOperation, ApiTags } from '@nestjs/swagger';
import { SkipThrottle } from '@nestjs/throttler';
import { Public } from '../auth/auth.guard';
import { Database } from '../database/database.module';

@ApiTags('santé')
@Controller('health')
export class HealthController {
  constructor(private readonly db: Database) {}

  @Get()
  @Public()
  @SkipThrottle()
  @ApiOperation({ summary: 'Vérifie que l’API et la base répondent' })
  async check(): Promise<{ status: 'ok' }> {
    try {
      await this.db.query('select 1');
    } catch {
      throw new ServiceUnavailableException('Base de données injoignable');
    }
    return { status: 'ok' };
  }
}
