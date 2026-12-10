import { Router } from 'express';
import { getFirestore } from 'firebase-admin/firestore';
import { z } from 'zod';
import { getFirebaseAdminApp } from '../config/firebaseAdmin.js';
import { AppError } from '../middleware/errorHandler.js';
import type { AuthenticatedRequest } from '../middleware/verifyFirebaseToken.js';
import {
  isSupportedCurrency,
  type CurrencyExchangeService,
} from '../services/currency/fxService.js';
import {
  computeMinimumCashFlow,
  type SettlementExpenseInput,
} from '../services/settlement/minCashFlow.js';

const currencyQuerySchema = z.object({
  base: z.string().trim().min(3).max(4).default('SGD'),
});

const settlementCalculateSchema = z.object({
  expenses: z
    .array(
      z.object({
        paidBy: z.string().min(1).max(128),
        baseAmountMinor: z.number().int().min(0),
        shares: z.record(z.string(), z.number().int().min(0)),
        visibility: z.enum(['group', 'private']).default('group'),
      }),
    )
    .max(500),
});

/**
 * Phase 3 Currency & Group Settlement routes:
 * - GET  /api/v1/currency/rates?base=SGD
 * - POST /api/v1/settlement/calculate
 * - GET  /api/v1/trips/:tripId/settlement
 */
export function createCurrencyAndSettlementRouter(fxService: CurrencyExchangeService) {
  const router = Router();

  router.get('/currency/rates', async (req, res, next) => {
    try {
      const parsed = currencyQuerySchema.safeParse(req.query);
      if (!parsed.success) {
        throw new AppError(400, 'INVALID_CURRENCY', 'Invalid base currency code.');
      }

      const base = parsed.data.base.toUpperCase();
      if (!isSupportedCurrency(base)) {
        throw new AppError(
          400,
          'UNSUPPORTED_CURRENCY',
          `Currency "${base}" is not supported.`,
        );
      }

      const { table, cached } = await fxService.getUsdRates();
      const usdToBase = base === 'USD' ? 1 : table.rates[base];
      if (!usdToBase || usdToBase <= 0) {
        throw new AppError(
          503,
          'FX_RATE_MISSING',
          `Exchange rate for ${base} is temporarily unavailable.`,
          true,
        );
      }

      const rebased: Record<string, number> = {};
      for (const [code, usdRate] of Object.entries(table.rates)) {
        rebased[code] = Math.round((usdRate / usdToBase) * 1000000) / 1000000;
      }
      rebased[base] = 1;

      res.status(200).json({
        ok: true,
        data: {
          base,
          rates: rebased,
          fetchedAt: table.fetchedAt,
        },
        meta: {
          provider: table.provider,
          cached,
          isMock: false,
        },
      });
    } catch (err) {
      next(err);
    }
  });

  router.post('/settlement/calculate', (req, res, next) => {
    try {
      const parsed = settlementCalculateSchema.safeParse(req.body);
      if (!parsed.success) {
        throw new AppError(
          400,
          'INVALID_EXPENSES',
          parsed.error.issues[0]?.message ?? 'Invalid expenses payload.',
        );
      }

      const summary = computeMinimumCashFlow(parsed.data.expenses);
      res.status(200).json({
        ok: true,
        data: summary,
        meta: {
          provider: 'min-cash-flow',
          cached: false,
          isMock: false,
        },
      });
    } catch (err) {
      next(err);
    }
  });

  router.get('/trips/:tripId/settlement', async (req: AuthenticatedRequest, res, next) => {
    try {
      const tripId = String(req.params.tripId ?? '').trim();
      const uid = req.user?.uid ?? '';
      if (!tripId) {
        throw new AppError(400, 'INVALID_TRIP_ID', 'Trip ID is required.');
      }

      const app = getFirebaseAdminApp();
      if (!app) {
        throw new AppError(
          503,
          'FIREBASE_ADMIN_UNCONFIGURED',
          'Firebase Admin SDK credentials are required to fetch cloud trip settlements.',
          true,
        );
      }

      const db = getFirestore(app);
      const tripSnap = await db.collection('trips').doc(tripId).get();
      if (!tripSnap.exists) {
        throw new AppError(404, 'TRIP_NOT_FOUND', 'Trip not found.');
      }

      const tripData = tripSnap.data() ?? {};
      const memberIds = Array.isArray(tripData.memberIds)
        ? (tripData.memberIds as string[])
        : [];
      if (uid && !memberIds.includes(uid)) {
        throw new AppError(403, 'TRIP_ACCESS_DENIED', 'You are not a member of this trip.');
      }

      const expSnap = await db
        .collection('trips')
        .doc(tripId)
        .collection('expenses')
        .where('visibility', '==', 'group')
        .get();

      const expenses: SettlementExpenseInput[] = expSnap.docs.map((doc) => {
        const d = doc.data();
        const rawShares = (d.shares as Record<string, unknown> | undefined) ?? {};
        const shares: Record<string, number> = {};
        for (const [k, v] of Object.entries(rawShares)) {
          shares[k] = typeof v === 'number' ? Math.round(v) : 0;
        }
        return {
          paidBy: String(d.paidBy ?? ''),
          baseAmountMinor: Math.round(Number(d.baseAmountMinor ?? 0)),
          shares,
          visibility: 'group',
        };
      });

      const summary = computeMinimumCashFlow(expenses);
      res.status(200).json({
        ok: true,
        data: {
          tripId,
          ...summary,
        },
        meta: {
          provider: 'min-cash-flow',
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
