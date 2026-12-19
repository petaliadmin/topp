import { Global, Module } from '@nestjs/common';
import { ENV, loadEnv } from './env';

/** La configuration est lue une fois et partagée par tous les modules. */
@Global()
@Module({
  providers: [{ provide: ENV, useFactory: () => loadEnv() }],
  exports: [ENV],
})
export class ConfigModule {}
