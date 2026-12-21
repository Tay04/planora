import { Router } from 'express';
import { env } from '../config/env.js';

export const healthRouter = Router();

/**
 * Public liveness endpoint used for Render cold-start warmup and local checks.
 * Reports boolean readiness only — never exposes secret values.
 */
healthRouter.get('/health', (_req, res) => {
  res.status(200).json({
    ok: true,
    data: {
      service: 'planora-bff',
      status: 'healthy',
      aiMode: 'live',
      providers: {
        geminiConfigured: Boolean(env.GEMINI_API_KEY),
        groqConfigured: Boolean(env.GROQ_API_KEY),
        geoapifyConfigured: Boolean(env.GEOAPIFY_API_KEY),
        exchangeRateKeyConfigured: Boolean(env.EXCHANGERATE_API_KEY),
      },
      timestamp: new Date().toISOString(),
    },
  });
});
