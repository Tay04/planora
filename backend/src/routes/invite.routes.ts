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
 * - POST /api/v1/invites
 * - POST /api/v1/invites/:token/accept
 */
export function createInviteRouter(inviteService: InviteService) {
  const router = Router();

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

      const created = await inviteService.createInvite({
        tripId: parsed.data.tripId,
        requesterUid: uid,
        maxUses: parsed.data.maxUses,
      });

      res.status(201).json({
        ok: true,
        data: created,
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

  return router;
}
