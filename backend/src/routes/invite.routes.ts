import { Router } from 'express';
import { z } from 'zod';
import { AppError } from '../middleware/errorHandler.js';
import type { AuthenticatedRequest } from '../middleware/verifyFirebaseToken.js';
import type { InviteService } from '../services/invites/inviteService.js';

const createInviteBodySchema = z.object({
  tripId: z.string().trim().min(1, 'tripId is required.').max(128),
  maxUses: z.number().int().min(1).max(10).optional(),
});

/**
 * Phase 3 Collaborative 24-Hour Invite Link routes:
 * - GET  /api/v1/invites/trip/:tripId  (fetches existing valid 24h invite if any)
 * - POST /api/v1/invites               (reuses active 24h invite or creates a new one if expired/missing)
 * - POST /api/v1/invites/:token/accept (validates 24h expiry & joins trip atomically)
 */
export function createInviteRouter(inviteService: InviteService) {
  const router = Router();

  router.get('/invites/trip/:tripId', async (req: AuthenticatedRequest, res, next) => {
    try {
      const tripId = String(req.params.tripId ?? '').trim();
      if (!tripId || tripId.length > 128) {
        throw new AppError(400, 'INVALID_INVITE_REQUEST', 'tripId is required.');
      }

      const uid = req.user?.uid;
      if (!uid) {
        throw new AppError(401, 'AUTH_REQUIRED', 'Authentication required.');
      }

      const active = await inviteService.getActiveInvite({
        tripId,
        requesterUid: uid,
      });

      res.status(200).json({
        ok: true,
        data: active,
        meta: {
          provider: 'firestore-invites',
          cached: active !== null,
          isMock: false,
        },
      });
    } catch (err) {
      next(err);
    }
  });

  router.post('/invites', async (req: AuthenticatedRequest, res, next) => {
    try {
      const parsed = createInviteBodySchema.safeParse(req.body);
      if (!parsed.success) {
        throw new AppError(
          400,
          'INVALID_INVITE_REQUEST',
          parsed.error.issues[0]?.message ?? 'Invalid invite request.',
        );
      }

      const uid = req.user?.uid;
      if (!uid) {
        throw new AppError(401, 'AUTH_REQUIRED', 'Authentication required.');
      }

      const result = await inviteService.createInvite({
        tripId: parsed.data.tripId,
        requesterUid: uid,
        maxUses: parsed.data.maxUses,
      });

      res.status(result.reused ? 200 : 201).json({
        ok: true,
        data: result,
        meta: {
          provider: 'firestore-invites',
          cached: result.reused,
          isMock: false,
        },
      });
    } catch (err) {
      next(err);
    }
  });

  router.post('/invites/:token/accept', async (req: AuthenticatedRequest, res, next) => {
    try {
      const token = String(req.params.token ?? '').trim();
      const uid = req.user?.uid;
      if (!uid) {
        throw new AppError(401, 'AUTH_REQUIRED', 'Authentication required.');
      }

      const accepted = await inviteService.acceptInvite({
        token,
        userUid: uid,
        userName: req.user?.name,
        userEmail: req.user?.email,
      });

      res.status(200).json({
        ok: true,
        data: accepted,
        meta: {
          provider: 'firestore-invites',
          cached: false,
          isMock: false,
        },
      });
    } catch (err) {
      next(err);
    }
  });

  router.delete('/invites/trip/:tripId', async (req: AuthenticatedRequest, res, next) => {
    try {
      const tripId = String(req.params.tripId ?? '').trim();
      if (!tripId || tripId.length > 128) {
        throw new AppError(400, 'INVALID_INVITE_REQUEST', 'tripId is required.');
      }

      const uid = req.user?.uid;
      if (!uid) {
        throw new AppError(401, 'AUTH_REQUIRED', 'Authentication required.');
      }

      const result = await inviteService.revokeTripInvites({
        tripId,
        requesterUid: uid,
      });

      res.status(200).json({
        ok: true,
        data: result,
        meta: {
          provider: 'firestore-invites',
          cached: false,
          isMock: false,
        },
      });
    } catch (err) {
      next(err);
    }
  });

  return router;
}
