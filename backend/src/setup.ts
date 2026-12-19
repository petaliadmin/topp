import { INestApplication, ValidationPipe } from '@nestjs/common';
import { NestExpressApplication } from '@nestjs/platform-express';
import { DocumentBuilder, SwaggerModule } from '@nestjs/swagger';
import helmet from 'helmet';
import { ENV, Env } from './config/env';

/** Réglages partagés par le serveur et les tests de bout en bout. */
export function configureApp(app: INestApplication): void {
  const env = app.get<Env>(ENV);
  const express = app as NestExpressApplication;
  express.use(helmet());
  express.useBodyParser('json', { limit: '256kb' });
  if (env.trustProxy) express.set('trust proxy', 1);
  app.useGlobalPipes(
    new ValidationPipe({
      whitelist: true,
      forbidNonWhitelisted: true,
      transform: true,
    }),
  );
  app.enableShutdownHooks();

  if (env.docsEnabled) {
    const config = new DocumentBuilder()
      .setTitle('API Topp')
      .setDescription('Suivi GPS : traceurs et positions.')
      .setVersion('0.1.0')
      .addBearerAuth()
      .build();
    SwaggerModule.setup('docs', app, () => SwaggerModule.createDocument(app, config));
  }
}
