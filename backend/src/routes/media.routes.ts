import { Router } from 'express';
import { z } from 'zod';
import { AppError } from '../middleware/errorHandler.js';
import type { AuthenticatedRequest } from '../middleware/verifyFirebaseToken.js';
import type { CloudinaryMediaService } from '../services/media/cloudinaryService.js';

const signUploadRequestSchema = z.object({
  folder: z.enum(['receipts', 'menus', 'avatars', 'covers']).default('receipts'),
});

/**
 * Signed media upload routes:
 * - POST /api/v1/media/sign-upload (returns short-lived Cloudinary signed params)
 */
export function createMediaRouter(mediaService: CloudinaryMediaService) {
  const router = Router();

  router.post('/media/sign-upload', (req: AuthenticatedRequest, res, next) => {
    try {
      const parsed = signUploadRequestSchema.safeParse(req.body ?? {});
      if (!parsed.success) {
        throw new AppError(
          400,
          'INVALID_MEDIA_REQUEST',
          parsed.error.issues[0]?.message ?? 'Invalid media upload request.',
        );
      }

      const uid = req.user?.uid ?? 'anonymous';
      const signed = mediaService.signUpload({
        uid,
        folder: parsed.data.folder,
      });

      res.status(200).json({
        ok: true,
        data: signed,
        meta: {
          provider: 'cloudinary',
          cached: false,
        },
      });
    } catch (err) {
      next(err);
    }
  });

  return router;
}
