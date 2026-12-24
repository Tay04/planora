import { Router } from 'express';
import { z } from 'zod';
import { AppError } from '../middleware/errorHandler.js';
import type { AuthenticatedRequest } from '../middleware/verifyFirebaseToken.js';
import { RequestCancelledError } from '../services/ai/gemini.js';
import type { AiOrchestrator } from '../services/ai/orchestrator.js';
import {
  judgeRouteRequestSchema,
  parseLinkRequestSchema,
  scanReceiptRequestSchema,
  translatePhotoRequestSchema,
  visionChatRequestSchema,
  type Phase4AiToolsService,
} from '../services/ai/phase4Tools.js';
import {
  aiChatRequestSchema,
  aiGeneratePlanRequestSchema,
  aiRouteStopSchema,
  budgetTypeSchema,
  travelTasteSchema,
} from '../services/ai/schemas.js';
import type { PriceResearchService } from '../services/pricing/price-research.js';
import { researchPricingRequestSchema } from '../services/pricing/pricing-schema.js';

/**
 * AI assistant routes:
 * - POST /api/v1/ai/chat           (standard JSON response)
 * - POST /api/v1/ai/chat/stream    (real NDJSON progress events + cancellation via AbortController)
 * - POST /api/v1/ai/generate-plan  (direct itinerary generation for complete validated state)
 * - POST /api/v1/ai/scan-receipt   (Phase 4 multimodal receipt OCR for AI Log)
 * - POST /api/v1/ai/translate-photo (Phase 4 multimodal menu/sign English translator)
 * - POST /api/v1/ai/parse-link     (Phase 4 travel blog URL / text stop extractor + Geoapify grounding)
 * - POST /api/v1/ai/judge-route    (Phase 4 itinerary pacing, backtracking & weather judge)
 */
export function createAiRouter(
  orchestrator: AiOrchestrator,
  phase4Tools?: Phase4AiToolsService,
  priceResearchService?: PriceResearchService,
) {
  const router = Router();

  router.post('/ai/chat', async (req: AuthenticatedRequest, res, next) => {
    const abortController = new AbortController();
    req.on('close', () => {
      if (!res.writableEnded) abortController.abort();
    });

    try {
      const parsed = aiChatRequestSchema.safeParse(req.body);
      if (!parsed.success) {
        throw new AppError(
          400,
          'INVALID_AI_REQUEST',
          parsed.error.issues[0]?.message ?? 'Invalid AI chat request payload.',
        );
      }

      const result = await orchestrator.chat(parsed.data, {
        userId: req.user?.uid ?? '',
        signal: abortController.signal,
      });

      res.status(200).json({
        ok: true,
        data: result.data,
        meta: result.meta,
      });
    } catch (err) {
      if (err instanceof RequestCancelledError) {
        if (!res.writableEnded) {
          res.status(499).json({
            ok: false,
            error: {
              code: 'GENERATION_CANCELLED',
              message: err.message,
              retryable: true,
            },
          });
        }
        return;
      }
      next(err);
    }
  });

  /**
   * Streams real backend processing states as newline-delimited JSON (NDJSON):
   * - `{"type":"status","status":"CONVERTING_CURRENCY","message":"Converting your currency..."}`
   * - `{"type":"result","ok":true,"data":{...},"meta":{...}}`
   * Never uses fake timers — every event corresponds to an actual backend pipeline stage.
   */
  router.post('/ai/chat/stream', async (req: AuthenticatedRequest, res) => {
    const parsed = aiChatRequestSchema.safeParse(req.body);
    if (!parsed.success) {
      res.status(400).json({
        ok: false,
        error: {
          code: 'INVALID_AI_REQUEST',
          message: parsed.error.issues[0]?.message ?? 'Invalid AI chat request payload.',
          retryable: false,
        },
      });
      return;
    }

    res.setHeader('Content-Type', 'application/x-ndjson; charset=utf-8');
    res.setHeader('Cache-Control', 'no-cache, no-transform');
    res.setHeader('Connection', 'keep-alive');
    res.flushHeaders?.();

    const abortController = new AbortController();
    req.on('close', () => {
      if (!res.writableEnded) abortController.abort();
    });

    const writeLine = (payload: unknown) => {
      if (!res.writableEnded && !abortController.signal.aborted) {
        res.write(`${JSON.stringify(payload)}\n`);
      }
    };

    try {
      const result = await orchestrator.chat(parsed.data, {
        userId: req.user?.uid ?? '',
        signal: abortController.signal,
        onProgress: (event) => {
          writeLine({ type: 'status', ...event });
        },
      });

      writeLine({
        type: 'result',
        ok: true,
        data: result.data,
        meta: result.meta,
      });
      res.end();
    } catch (err) {
      if (err instanceof RequestCancelledError) {
        writeLine({
          type: 'error',
          ok: false,
          error: {
            code: 'GENERATION_CANCELLED',
            message: err.message,
            retryable: true,
          },
        });
        res.end();
        return;
      }
      const appErr =
        err instanceof AppError
          ? err
          : new AppError(
              500,
              'AI_STREAM_ERROR',
              err instanceof Error ? err.message : 'Unexpected AI streaming error.',
              true,
            );
      writeLine({
        type: 'error',
        ok: false,
        error: {
          code: appErr.code,
          message: appErr.message,
          retryable: appErr.retryable,
        },
      });
      res.end();
    }
  });

  router.post('/ai/generate-plan', async (req: AuthenticatedRequest, res, next) => {
    const abortController = new AbortController();
    req.on('close', () => {
      if (!res.writableEnded) abortController.abort();
    });

    try {
      const parsed = aiGeneratePlanRequestSchema.safeParse(req.body);
      if (!parsed.success) {
        throw new AppError(
          400,
          'INVALID_PLAN_REQUEST',
          parsed.error.issues[0]?.message ?? 'Invalid itinerary generation request.',
        );
      }

      const result = await orchestrator.generatePlan(parsed.data, {
        signal: abortController.signal,
      });
      res.status(200).json({
        ok: true,
        data: result.data,
        meta: result.meta,
      });
    } catch (err) {
      if (err instanceof RequestCancelledError) {
        if (!res.writableEnded) {
          res.status(499).json({
            ok: false,
            error: {
              code: 'GENERATION_CANCELLED',
              message: err.message,
              retryable: true,
            },
          });
        }
        return;
      }
      next(err);
    }
  });

  router.post('/ai/scan-receipt', async (req: AuthenticatedRequest, res, next) => {
    try {
      if (!phase4Tools) {
        throw new AppError(503, 'VISION_UNAVAILABLE', 'Receipt scanner service is not mounted.');
      }
      const parsed = scanReceiptRequestSchema.safeParse(req.body);
      if (!parsed.success) {
        throw new AppError(
          400,
          'INVALID_RECEIPT_REQUEST',
          parsed.error.issues[0]?.message ?? 'Invalid receipt scan payload.',
        );
      }
      const result = await phase4Tools.scanReceipt(parsed.data);
      res.status(200).json({ ok: true, data: result.data, meta: result.meta });
    } catch (err) {
      next(err);
    }
  });

  router.post('/ai/translate-photo', async (req: AuthenticatedRequest, res, next) => {
    try {
      if (!phase4Tools) {
        throw new AppError(503, 'VISION_UNAVAILABLE', 'Photo translator service is not mounted.');
      }
      const parsed = translatePhotoRequestSchema.safeParse(req.body);
      if (!parsed.success) {
        throw new AppError(
          400,
          'INVALID_TRANSLATE_REQUEST',
          parsed.error.issues[0]?.message ?? 'Invalid photo translation payload.',
        );
      }
      const result = await phase4Tools.translatePhoto(parsed.data);
      res.status(200).json({ ok: true, data: result.data, meta: result.meta });
    } catch (err) {
      next(err);
    }
  });

  router.post('/ai/vision-chat', async (req: AuthenticatedRequest, res, next) => {
    const abortController = new AbortController();
    req.on('close', () => {
      if (!res.writableEnded) abortController.abort();
    });

    try {
      if (!phase4Tools) {
        throw new AppError(503, 'VISION_UNAVAILABLE', 'Multimodal AI service is not mounted.');
      }
      const parsed = visionChatRequestSchema.safeParse(req.body);
      if (!parsed.success) {
        throw new AppError(
          400,
          'INVALID_VISION_CHAT_REQUEST',
          parsed.error.issues[0]?.message ?? 'Invalid multimodal chat payload.',
        );
      }
      const result = await phase4Tools.analyzeImageChat(
        parsed.data,
        abortController.signal,
      );
      res.status(200).json({ ok: true, data: result.data, meta: result.meta });
    } catch (err) {
      if (err instanceof RequestCancelledError) {
        if (!res.writableEnded) {
          res.status(499).json({
            ok: false,
            error: {
              code: 'GENERATION_CANCELLED',
              message: err.message,
              retryable: true,
            },
          });
        }
        return;
      }
      next(err);
    }
  });

  router.post('/ai/parse-link', async (req: AuthenticatedRequest, res, next) => {
    try {
      if (!phase4Tools) {
        throw new AppError(503, 'PARSER_UNAVAILABLE', 'Link parser service is not mounted.');
      }
      const parsed = parseLinkRequestSchema.safeParse(req.body);
      if (!parsed.success) {
        throw new AppError(
          400,
          'INVALID_PARSE_LINK_REQUEST',
          parsed.error.issues[0]?.message ?? 'Invalid parse-link request payload.',
        );
      }
      const result = await phase4Tools.parseLink(parsed.data);
      res.status(200).json({ ok: true, data: result.data, meta: result.meta });
    } catch (err) {
      next(err);
    }
  });

  router.post('/ai/judge-route', async (req: AuthenticatedRequest, res, next) => {
    try {
      if (!phase4Tools) {
        throw new AppError(503, 'JUDGE_UNAVAILABLE', 'Itinerary judge service is not mounted.');
      }
      const parsed = judgeRouteRequestSchema.safeParse(req.body);
      if (!parsed.success) {
        throw new AppError(
          400,
          'INVALID_JUDGE_REQUEST',
          parsed.error.issues[0]?.message ?? 'Invalid itinerary judge request payload.',
        );
      }
      const result = await phase4Tools.judgeRoute(parsed.data);
      res.status(200).json({ ok: true, data: result.data, meta: result.meta });
    } catch (err) {
      next(err);
    }
  });

  /**
   * POST /api/v1/ai/recalculate-budget
   * Authoritative deterministic backend budget recalculation after live DeepSeek
   * pricing resolves or when the user selects only a subset of AI activities.
   */
  const recalculateBudgetRequestSchema = z.object({
    stops: z.array(aiRouteStopSchema).max(180),
    userBudgetAmount: z.number().positive(),
    userBudgetCurrency: z.string().trim().min(3).max(4),
    destinationCurrency: z.string().trim().min(3).max(4),
    budgetType: budgetTypeSchema.default('TOTAL_GROUP'),
    groupSize: z.number().int().min(1).max(50).default(1),
    adultsCount: z.number().int().min(0).max(50).nullable().optional(),
    childrenCount: z.number().int().min(0).max(50).nullable().optional(),
    budgetIncludesAccommodation: z.boolean().nullable().optional(),
    budgetIncludesFlights: z.boolean().nullable().optional(),
    pricingStatus: z.enum(['PENDING', 'COMPLETE']).optional().default('COMPLETE'),
    optimizationApplied: z.boolean().optional().default(false),
    optimizationNote: z.string().max(400).nullable().optional(),
    recomputeRoutes: z.boolean().optional().default(false),
    weatherNotice: z.string().max(320).nullable().optional(),
    travelTaste: travelTasteSchema.optional(),
    additionalPreferences: z.array(z.string().max(60)).max(12).optional(),
  });

  router.post(
    '/ai/recalculate-budget',
    async (req: AuthenticatedRequest, res, next) => {
      try {
        const parsed = recalculateBudgetRequestSchema.safeParse(req.body);
        if (!parsed.success) {
          throw new AppError(
            400,
            'INVALID_BUDGET_RECALC_REQUEST',
            parsed.error.issues[0]?.message ??
              'Invalid budget recalculation payload.',
          );
        }
        const recalculated = await orchestrator.recalculateBudgetWithRoutes(
          parsed.data,
        );
        res.status(200).json({
          ok: true,
          data: {
            budgetSummary: recalculated.budgetSummary,
            stops: recalculated.stops,
          },
        });
      } catch (err) {
        next(err);
      }
    },
  );

  /**
   * POST /api/v1/pricing/research
   * Live DeepSeek Search + Fetch place-based pricing lookup with Firestore caching.
   * Used when adding/replacing stops or updating travel dates in Trip Planning.
   */
  router.post('/pricing/research', async (req: AuthenticatedRequest, res, next) => {
    const abortController = new AbortController();
    req.on('close', () => {
      if (!res.writableEnded) abortController.abort();
    });

    try {
      if (!priceResearchService) {
        throw new AppError(
          503,
          'PRICING_UNAVAILABLE',
          'Place pricing research service is not mounted.',
          true,
        );
      }
      const parsed = researchPricingRequestSchema.safeParse(req.body);
      if (!parsed.success) {
        throw new AppError(
          400,
          'INVALID_PRICING_REQUEST',
          parsed.error.issues[0]?.message ?? 'Invalid place pricing request payload.',
        );
      }

      const researched = await priceResearchService.researchPlaces(
        parsed.data.places,
        { signal: abortController.signal },
      );

      const results = parsed.data.places.map((item) => {
        const key = priceResearchService.buildItemKey(item);
        return {
          placeId: item.placeId ?? null,
          placeName: item.placeName,
          city: item.city,
          country: item.country,
          pricing: researched.byKey.get(key) ?? null,
        };
      });

      res.status(200).json({
        ok: true,
        data: {
          results,
          summary: researched.summary,
        },
        meta: {
          provider: 'deepseek-search',
          telemetry: researched.telemetry,
          usage: priceResearchService.getUsageStats(),
        },
      });
    } catch (err) {
      if (err instanceof RequestCancelledError) {
        if (!res.writableEnded) {
          res.status(499).json({
            ok: false,
            error: {
              code: 'GENERATION_CANCELLED',
              message: err.message,
              retryable: true,
            },
          });
        }
        return;
      }
      next(err);
    }
  });

  /**
   * POST /api/v1/pricing/research/stream
   * Progressive NDJSON streaming place-based pricing lookup:
   * - Emits `{"type":"price_update","results":[...]}` as cache hits & each extraction chunk complete
   * - Emits `{"type":"done","ok":true,"summary":{...},"telemetry":{...}}` when finished
   * Used by Ask AI so itineraries render immediately while prices update asynchronously.
   */
  router.post(
    '/pricing/research/stream',
    async (req: AuthenticatedRequest, res) => {
      if (!priceResearchService) {
        res.status(503).json({
          ok: false,
          error: {
            code: 'PRICING_UNAVAILABLE',
            message: 'Place pricing research service is not mounted.',
            retryable: true,
          },
        });
        return;
      }
      const parsed = researchPricingRequestSchema.safeParse(req.body);
      if (!parsed.success) {
        res.status(400).json({
          ok: false,
          error: {
            code: 'INVALID_PRICING_REQUEST',
            message:
              parsed.error.issues[0]?.message ??
              'Invalid place pricing request payload.',
            retryable: false,
          },
        });
        return;
      }

      res.setHeader('Content-Type', 'application/x-ndjson; charset=utf-8');
      res.setHeader('Cache-Control', 'no-cache, no-transform');
      res.setHeader('Connection', 'keep-alive');
      res.flushHeaders?.();

      const abortController = new AbortController();
      req.on('close', () => {
        if (!res.writableEnded) abortController.abort();
      });

      const writeLine = (payload: unknown) => {
        if (!res.writableEnded && !abortController.signal.aborted) {
          res.write(`${JSON.stringify(payload)}\n`);
        }
      };

      // Map research item key -> all matching caller items so duplicate places both update
      const itemsByKey = new Map<string, typeof parsed.data.places>();
      for (const item of parsed.data.places) {
        const key = priceResearchService.buildItemKey(item);
        const list = itemsByKey.get(key) ?? [];
        list.push(item);
        itemsByKey.set(key, list);
      }

      try {
        const researched = await priceResearchService.researchPlaces(
          parsed.data.places,
          {
            signal: abortController.signal,
            onChunkResolved: (chunkMap) => {
              const results: Array<{
                placeId: string | null;
                placeName: string;
                city: string;
                country: string;
                pricing: unknown;
              }> = [];
              for (const [key, pricing] of chunkMap.entries()) {
                for (const item of itemsByKey.get(key) ?? []) {
                  results.push({
                    placeId: item.placeId ?? null,
                    placeName: item.placeName,
                    city: item.city,
                    country: item.country,
                    pricing,
                  });
                }
              }
              if (results.length > 0) {
                writeLine({ type: 'price_update', results });
              }
            },
          },
        );

        writeLine({
          type: 'done',
          ok: true,
          summary: researched.summary,
          telemetry: researched.telemetry,
        });
        res.end();
      } catch (err) {
        if (err instanceof RequestCancelledError) {
          writeLine({
            type: 'error',
            ok: false,
            error: {
              code: 'GENERATION_CANCELLED',
              message: err.message,
              retryable: true,
            },
          });
          res.end();
          return;
        }
        writeLine({
          type: 'error',
          ok: false,
          error: {
            code: 'PRICING_STREAM_ERROR',
            message:
              err instanceof Error
                ? err.message
                : 'Unable to check live place prices right now.',
            retryable: true,
          },
        });
        res.end();
      }
    },
  );

  return router;
}
