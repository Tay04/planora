import { Router } from 'express';
import { z } from 'zod';
import { AppError } from '../middleware/errorHandler.js';
import type { GeoapifyService } from '../services/geo/geoapify.js';
import type { OpenMeteoService } from '../services/geo/openMeteo.js';

const searchQuerySchema = z.object({
  q: z.string().trim().min(2, 'Search query must be at least 2 characters.').max(120),
  lat: z.coerce.number().min(-90).max(90).optional(),
  lng: z.coerce.number().min(-180).max(180).optional(),
  category: z.string().trim().max(40).optional(),
  limit: z.coerce.number().int().min(1).max(15).optional(),
});

const directionsBodySchema = z.object({
  mode: z.enum(['walk', 'drive', 'transit']).default('walk'),
  waypoints: z
    .array(
      z.object({
        lat: z.number().min(-90).max(90),
        lng: z.number().min(-180).max(180),
        title: z.string().max(120).optional(),
      }),
    )
    .min(2, 'At least 2 waypoints are required to calculate a route.')
    .max(20, 'Maximum 20 waypoints per route request.'),
});

const weatherQuerySchema = z.object({
  lat: z.coerce.number().min(-90).max(90),
  lng: z.coerce.number().min(-180).max(180),
  date: z
    .string()
    .regex(/^\d{4}-\d{2}-\d{2}$/, 'Date must use YYYY-MM-DD format.')
    .optional(),
});

/**
 * Geo & Weather proxy routes:
 * - GET  /api/v1/places/search
 * - POST /api/v1/routes/directions
 * - GET  /api/v1/weather/forecast
 */
export function createGeoRouter(
  geoapify: GeoapifyService,
  openMeteo: OpenMeteoService,
) {
  const router = Router();

  router.get('/places/search', async (req, res, next) => {
    try {
      const parsed = searchQuerySchema.safeParse(req.query);
      if (!parsed.success) {
        throw new AppError(
          400,
          'INVALID_QUERY',
          parsed.error.issues[0]?.message ?? 'Invalid place search parameters.',
        );
      }

      const result = await geoapify.searchPlaces({
        query: parsed.data.q,
        lat: parsed.data.lat,
        lng: parsed.data.lng,
        category: parsed.data.category,
        limit: parsed.data.limit,
      });

      res.status(200).json({
        ok: true,
        data: { places: result.data },
        meta: {
          provider: result.provider,
          cached: result.cached,
          isMock: false,
        },
      });
    } catch (err) {
      next(err);
    }
  });

  router.post('/routes/directions', async (req, res, next) => {
    try {
      const parsed = directionsBodySchema.safeParse(req.body);
      if (!parsed.success) {
        throw new AppError(
          400,
          'INVALID_BODY',
          parsed.error.issues[0]?.message ?? 'Invalid route waypoints.',
        );
      }

      const result = await geoapify.getRouteDirections(
        parsed.data.waypoints,
        parsed.data.mode,
      );

      res.status(200).json({
        ok: true,
        data: result.data,
        meta: {
          provider: result.provider,
          cached: result.cached,
          isMock: false,
        },
      });
    } catch (err) {
      next(err);
    }
  });

  router.get('/weather/forecast', async (req, res, next) => {
    try {
      const parsed = weatherQuerySchema.safeParse(req.query);
      if (!parsed.success) {
        throw new AppError(
          400,
          'INVALID_QUERY',
          parsed.error.issues[0]?.message ?? 'Invalid weather forecast query.',
        );
      }

      const result = await openMeteo.getForecast(parsed.data);

      res.status(200).json({
        ok: true,
        data: result.data,
        meta: {
          provider: result.provider,
          cached: result.cached,
          isMock: false,
        },
      });
    } catch (err) {
      if (err instanceof AppError) {
        next(err);
        return;
      }
      next(
        new AppError(
          503,
          'WEATHER_UNAVAILABLE',
          'Weather forecast is temporarily unavailable. Please retry shortly.',
          true,
        ),
      );
    }
  });

  return router;
}
