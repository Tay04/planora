import crypto from 'node:crypto';
import { env } from '../../config/env.js';
import { AppError } from '../../middleware/errorHandler.js';

export type MediaUploadFolder = 'receipts' | 'menus' | 'avatars' | 'covers';

export interface SignedUploadParams {
  cloudName: string;
  apiKey: string;
  timestamp: number;
  folder: string;
  publicId: string;
  signature: string;
  uploadUrl: string;
  expiresInSeconds: number;
}

export interface CloudinaryConfig {
  cloudName?: string;
  apiKey?: string;
  apiSecret?: string;
}

/**
 * Generates short-lived Cloudinary SHA-1 signed upload parameters server-side so
 * `CLOUDINARY_API_SECRET` never leaves the Express BFF.
 */
export class CloudinaryMediaService {
  constructor(
    private readonly getConfig: () => CloudinaryConfig = () => ({
      cloudName: env.CLOUDINARY_CLOUD_NAME,
      apiKey: env.CLOUDINARY_API_KEY,
      apiSecret: env.CLOUDINARY_API_SECRET,
    }),
  ) {}

  isConfigured(): boolean {
    const cfg = this.getConfig();
    return Boolean(cfg.cloudName && cfg.apiKey && cfg.apiSecret);
  }

  signUpload(params: {
    uid: string;
    folder: MediaUploadFolder;
    now?: Date;
  }): SignedUploadParams {
    const cfg = this.getConfig();
    if (!cfg.cloudName || !cfg.apiKey || !cfg.apiSecret) {
      throw new AppError(
        503,
        'CLOUDINARY_UNCONFIGURED',
        'Cloudinary upload credentials are not configured on the server.',
        false,
      );
    }

    const safeUid = params.uid.replace(/[^a-zA-Z0-9_-]/g, '').slice(0, 48) || 'user';
    const timestamp = Math.floor((params.now ?? new Date()).getTime() / 1000);
    const folder = `planora/${params.folder}/${safeUid}`;
    const randomSuffix = crypto.randomBytes(6).toString('hex');
    const publicId = `${params.folder}_${timestamp}_${randomSuffix}`;

    // Cloudinary signature: sort params alphabetically (`folder`, `public_id`, `timestamp`),
    // join with `&`, append API secret, and SHA-1 hex digest.
    const toSign = `folder=${folder}&public_id=${publicId}&timestamp=${timestamp}${cfg.apiSecret}`;
    const signature = crypto.createHash('sha1').update(toSign).digest('hex');

    return {
      cloudName: cfg.cloudName,
      apiKey: cfg.apiKey,
      timestamp,
      folder,
      publicId,
      signature,
      uploadUrl: `https://api.cloudinary.com/v1_1/${cfg.cloudName}/image/upload`,
      expiresInSeconds: 3600,
    };
  }
}
