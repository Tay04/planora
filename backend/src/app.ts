import cors from 'cors';
import express, { type NextFunction, type Response } from 'express';
import rateLimit from 'express-rate-limit';
import helmet from 'helmet';
import { env } from './config/env.js';
import { getFirebaseAdminApp, type TokenVerifier } from './config/firebaseAdmin.js';
import { AppError, errorHandler } from './middleware/errorHandler.js';
import {
  createVerifyFirebaseToken,
  type AuthenticatedRequest,
} from './middleware/verifyFirebaseToken.js';
import { createAiRouter } from './routes/ai.routes.js';
import { createAuthRouter } from './routes/auth.routes.js';
import { createCurrencyAndSettlementRouter } from './routes/currency.routes.js';
import { createGeoRouter } from './routes/geo.routes.js';
import { healthRouter } from './routes/health.routes.js';
import { createInviteRouter } from './routes/invite.routes.js';
import { createMediaRouter } from './routes/media.routes.js';
import { AiOrchestrator } from './services/ai/orchestrator.js';
import { Phase4AiToolsService } from './services/ai/phase4Tools.js';
import { CurrencyExchangeService } from './services/currency/fxService.js';
import { GeoapifyService } from './services/geo/geoapify.js';
import { OpenMeteoService } from './services/geo/openMeteo.js';
import { InviteService } from './services/invites/inviteService.js';
import { CloudinaryMediaService } from './services/media/cloudinaryService.js';
import { PlacePriceCache } from './services/pricing/price-cache.js';
import { PriceResearchService } from './services/pricing/price-research.js';
import { DeepSeekSearchService } from './services/search/deepseek-search.js';

export interface AppDependencies {
  tokenVerifier?: TokenVerifier;
  geoapifyService?: GeoapifyService;
  openMeteoService?: OpenMeteoService;
  fxService?: CurrencyExchangeService;
  aiOrchestrator?: AiOrchestrator;
  phase4Tools?: Phase4AiToolsService;
  inviteService?: InviteService;
  mediaService?: CloudinaryMediaService;
  priceResearchService?: PriceResearchService;
}

/**
 * Enforces Firebase JWT verification whenever:
 * - A custom tokenVerifier is injected (automated tests), OR
 * - Firebase Admin SDK credentials are configured, OR
 * - Running in production.
 * In local development without Admin SDK service-account JSON yet, permits
 * local requests so Flutter Web/Emulator can test Phase 2 BFF routes cleanly.
 */
function createFlexibleProtectedGuard(tokenVerifier?: TokenVerifier) {
  const strictVerify = createVerifyFirebaseToken(tokenVerifier);
  return (req: AuthenticatedRequest, res: Response, next: NextFunction): void => {
    const enforceStrict =
      Boolean(tokenVerifier) ||
      env.NODE_ENV === 'production' ||
      getFirebaseAdminApp() !== null;

    if (enforceStrict) {
      void strictVerify(req, res, next);
      return;
    }

    req.user = { uid: 'local-dev-user' };
    next();
  };
}

/**
 * Creates the configured Express application.
 * Accepts optional dependency overrides for deterministic automated testing.
 */
export function createApp(deps: AppDependencies = {}) {
  const app = express();
  // Trust the first reverse proxy (Render / Cloud Run / Nginx) so express-rate-limit
  // reads the real client IP from X-Forwarded-For without throwing validation errors.
  app.set('trust proxy', 1);

  const geoapifyService = deps.geoapifyService ?? new GeoapifyService();
  const openMeteoService = deps.openMeteoService ?? new OpenMeteoService();
  const fxService = deps.fxService ?? new CurrencyExchangeService();
  const inviteService = deps.inviteService ?? new InviteService();
  const mediaService = deps.mediaService ?? new CloudinaryMediaService();
  const deepSeekSearchService = new DeepSeekSearchService();
  const priceResearchService =
    deps.priceResearchService ??
    new PriceResearchService({
      searchService: deepSeekSearchService,
      cache: new PlacePriceCache(),
    });
  const aiOrchestrator =
    deps.aiOrchestrator ??
    new AiOrchestrator({
      geoapify: geoapifyService,
      fxService,
      openMeteo: openMeteoService,
      priceResearchService,
      searchService: deepSeekSearchService,
    });
  const phase4Tools =
    deps.phase4Tools ??
    new Phase4AiToolsService({
      geoapify: geoapifyService,
      openMeteo: openMeteoService,
    });

  app.use(helmet());
  app.use(
    cors({
      origin: (origin, callback) => {
        if (!origin || env.corsOrigins.includes(origin) || env.NODE_ENV !== 'production') {
          callback(null, true);
          return;
        }
        callback(new AppError(403, 'CORS_BLOCKED', 'Origin is not allowed by CORS policy.'));
      },
    }),
  );
  app.use(express.json({ limit: '8mb' }));

  app.use(
    '/api',
    rateLimit({
      windowMs: 60 * 1000,
      max: 120,
      standardHeaders: true,
      legacyHeaders: false,
      message: {
        ok: false,
        error: {
          code: 'RATE_LIMITED',
          message: 'Too many requests. Please wait a moment and try again.',
          retryable: true,
        },
      },
    }),
  );

  const protectedGuard = createFlexibleProtectedGuard(deps.tokenVerifier);

  app.use('/api/v1', healthRouter);
  app.use('/api/v1', createAuthRouter(deps.tokenVerifier));
  app.use('/api/v1/places', protectedGuard);
  app.use('/api/v1/routes', protectedGuard);
  app.use('/api/v1/weather', protectedGuard);
  app.use('/api/v1/ai', protectedGuard);
  app.use('/api/v1/pricing', protectedGuard);
  app.use('/api/v1/currency', protectedGuard);
  app.use('/api/v1/settlement', protectedGuard);
  app.use('/api/v1/trips', protectedGuard);
  app.use('/api/v1/invites', protectedGuard);
  app.use('/api/v1/media', protectedGuard);
  app.use('/api/v1', createGeoRouter(geoapifyService, openMeteoService));
  app.use('/api/v1', createAiRouter(aiOrchestrator, phase4Tools, priceResearchService));
  app.use('/api/v1', createCurrencyAndSettlementRouter(fxService));
  app.use('/api/v1', createInviteRouter(inviteService));
  app.use('/api/v1', createMediaRouter(mediaService));

  app.use((_req, _res, next) => {
    next(new AppError(404, 'NOT_FOUND', 'Requested API endpoint does not exist.'));
  });

  app.use(errorHandler);
  return app;
}
