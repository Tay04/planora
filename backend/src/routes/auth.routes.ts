import { Router } from 'express';
import type { TokenVerifier } from '../config/firebaseAdmin.js';
import {
  createVerifyFirebaseToken,
  type AuthenticatedRequest,
} from '../middleware/verifyFirebaseToken.js';

export function createAuthRouter(verifier?: TokenVerifier) {
  const router = Router();
  const requireAuth = createVerifyFirebaseToken(verifier);

  /**
   * Protected identity check used by Flutter clients to confirm BFF JWT sync.
   */
  router.get('/auth/me', requireAuth, (req: AuthenticatedRequest, res) => {
    res.status(200).json({
      ok: true,
      data: {
        uid: req.user?.uid,
        email: req.user?.email ?? null,
        name: req.user?.name ?? null,
      },
    });
  });

  return router;
}
