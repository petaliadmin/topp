import { Injectable } from '@nestjs/common';
import { ThrottlerGuard } from '@nestjs/throttler';
import type { AuthenticatedRequest } from '../auth/auth.guard';

/**
 * Limite par compte quand l'utilisateur est connecté : au Sénégal, beaucoup
 * de téléphones partagent la même adresse IP chez l'opérateur.
 */
@Injectable()
export class UserThrottlerGuard extends ThrottlerGuard {
  protected override getTracker(request: AuthenticatedRequest): Promise<string> {
    return Promise.resolve(request.user ? `user:${request.user.id}` : `ip:${request.ip}`);
  }
}
