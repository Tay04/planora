import type { NextFunction, Request, Response } from 'express';
import {
  defaultFirebaseTokenVerifier,
  type TokenVerifier,
  type VerifiedUser,
} from '../config/firebaseAdmin.js';
import { AppError } from './errorHandler.js';

export interface AuthenticatedRequest extends Request {
  user?: VerifiedUser;
}

/**
 * Express middleware that verifies `Authorization: Bearer <Firebase_ID_Token>`.
 * Accepts an injectable `verifier` so automated tests can verify auth behavior
 * cleanly without live Firebase Admin credentials.
 */
export function createVerifyFirebaseToken(
  verifier: TokenVerifier = defaultFirebaseTokenVerifier,
) {
  return async (
    req: AuthenticatedRequest,
    _res: Response,
    next: NextFunction,
  ): Promise<void> => {
    const authHeader = req.headers.authorization;
    if (!authHeader || !authHeader.startsWith('Bearer ')) {
      next(
        new AppError(
          401,
          'AUTH_MISSING_TOKEN',
          'Missing or malformed Authorization Bearer token.',
        ),
      );
      return;
    }

    const token = authHeader.slice('Bearer '.length).trim();
    if (!token) {
      next(
        new AppError(
          401,
          'AUTH_EMPTY_TOKEN',
          'Authorization Bearer token cannot be empty.',
        ),
      );
      return;
    }

    try {
      const verified = await verifier(token);
      if (verified.emailVerified === false) {
        next(
          new AppError(
            403,
            'EMAIL_NOT_VERIFIED',
            'Please verify your email before signing in.',
          ),
        );
        return;
      }

      req.user = verified;
      next();
    } catch (err) {
      if (err instanceof Error && err.message === 'FIREBASE_ADMIN_UNCONFIGURED') {
        next(
          new AppError(
            503,
            'AUTH_SERVICE_UNCONFIGURED',
            'Firebase Admin SDK credentials are not configured on this server.',
            true,
          ),
        );
        return;
      }
      next(
        new AppError(
          401,
          'AUTH_INVALID_TOKEN',
          'Invalid or expired Firebase ID token.',
        ),
      );
    }
  };
}
