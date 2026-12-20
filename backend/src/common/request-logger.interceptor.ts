import { CallHandler, ExecutionContext, Injectable, Logger, NestInterceptor } from '@nestjs/common';
import type { Request, Response } from 'express';
import { Observable, tap } from 'rxjs';

/**
 * Une ligne par requête : méthode, route (sans les identifiants), statut et
 * durée. Ni corps, ni jeton, ni position : les journaux ne contiennent
 * aucune donnée personnelle.
 */
@Injectable()
export class RequestLoggerInterceptor implements NestInterceptor {
  private readonly logger = new Logger('HTTP');

  intercept(context: ExecutionContext, next: CallHandler): Observable<unknown> {
    const started = performance.now();
    const http = context.switchToHttp();
    const request = http.getRequest<Request>();
    const route = (request.route as { path?: string } | undefined)?.path ?? 'inconnue';
    const log = (status: number) =>
      this.logger.log(
        `${request.method} ${route} ${status} ${Math.round(performance.now() - started)} ms`,
      );
    return next.handle().pipe(
      tap({
        next: () => log(http.getResponse<Response>().statusCode),
        error: (error: { status?: number }) => log(error.status ?? 500),
      }),
    );
  }
}
