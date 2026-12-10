import request from 'supertest';
import { describe, expect, it, vi } from 'vitest';
import { createApp } from '../app.js';
import { CurrencyExchangeService } from '../services/currency/fxService.js';
import type { FetchLike } from '../services/geo/geoapify.js';
import {
  computeEqualSplitShares,
  computeMinimumCashFlow,
} from '../services/settlement/minCashFlow.js';

const mockVerifier = async () => ({
  uid: 'uid-maya',
  email: 'maya@planora.dev',
  name: 'Maya Lin',
});

describe('Phase 3 Minimum-Cash-Flow Settlement & Currency Rates API', () => {
  it('splits indivisible integer cents deterministically so sum(shares) === amountMinor', () => {
    const shares = computeEqualSplitShares(1000, ['uid-a', 'uid-b', 'uid-c']);
    expect(shares).toEqual({
      'uid-a': 334,
      'uid-b': 333,
      'uid-c': 333,
    });
    const sum = Object.values(shares).reduce((a, b) => a + b, 0);
    expect(sum).toBe(1000);
  });

  it('minimizes group transfers and strictly ignores private expenses', () => {
    // Maya pays 9000 split 3 ways (3000 each); Leo pays 3000 split 3 ways (1000 each)
    // Net: Maya +5000, Leo -1000, Sara -4000 -> Only 2 transfers needed: Sara->Maya 4000, Leo->Maya 1000
    // Private expense of 50000 by Sara MUST be excluded!
    const result = computeMinimumCashFlow([
      {
        paidBy: 'uid-maya',
        baseAmountMinor: 9000,
        shares: { 'uid-maya': 3000, 'uid-leo': 3000, 'uid-sara': 3000 },
        visibility: 'group',
      },
      {
        paidBy: 'uid-leo',
        baseAmountMinor: 3000,
        shares: { 'uid-maya': 1000, 'uid-leo': 1000, 'uid-sara': 1000 },
        visibility: 'group',
      },
      {
        paidBy: 'uid-sara',
        baseAmountMinor: 50000,
        shares: { 'uid-sara': 50000 },
        visibility: 'private',
      },
    ]);

    expect(result.totalGroupSpentMinor).toBe(12000);
    expect(result.transfers).toEqual([
      { fromUid: 'uid-sara', toUid: 'uid-maya', amountMinor: 4000 },
      { fromUid: 'uid-leo', toUid: 'uid-maya', amountMinor: 1000 },
    ]);
  });

  it('GET /api/v1/currency/rates rebases 24h cached rates cleanly to SGD', async () => {
    const fxFetch = vi.fn<FetchLike>().mockResolvedValue(
      new Response(
        JSON.stringify({
          rates: { USD: 1, SGD: 1.35, MYR: 4.5, JPY: 150, EUR: 0.9, GBP: 0.78 },
        }),
        { status: 200 },
      ),
    );
    const fxService = new CurrencyExchangeService(fxFetch, () => undefined);
    const app = createApp({ tokenVerifier: mockVerifier, fxService });

    const res = await request(app)
      .get('/api/v1/currency/rates?base=SGD')
      .set('Authorization', 'Bearer valid-jwt');

    expect(res.status).toBe(200);
    expect(res.body.data.base).toBe('SGD');
    expect(res.body.data.rates.SGD).toBe(1);
    // 1 SGD -> 4.5 / 1.35 = 3.333333 MYR
    expect(res.body.data.rates.MYR).toBeCloseTo(3.333333, 4);
  });

  it('POST /api/v1/settlement/calculate returns verified minimum-cash-flow transfers', async () => {
    const app = createApp({ tokenVerifier: mockVerifier });
    const res = await request(app)
      .post('/api/v1/settlement/calculate')
      .set('Authorization', 'Bearer valid-jwt')
      .send({
        expenses: [
          {
            paidBy: 'uid-maya',
            baseAmountMinor: 4200,
            shares: { 'uid-maya': 2100, 'uid-leo': 2100 },
            visibility: 'group',
          },
        ],
      });

    expect(res.status).toBe(200);
    expect(res.body.data.transfers).toEqual([
      { fromUid: 'uid-leo', toUid: 'uid-maya', amountMinor: 2100 },
    ]);
  });
});
