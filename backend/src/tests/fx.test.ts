import { describe, expect, it, vi } from 'vitest';
import { CurrencyExchangeService } from '../services/currency/fxService.js';
import type { FetchLike } from '../services/geo/geoapify.js';

describe('Smart Currency Exchange Service', () => {
  it('fetches rates, caches for 24h, and converts MYR -> USD -> JPY with one consistent snapshot', async () => {
    const fetchMock = vi.fn<FetchLike>().mockResolvedValue(
      new Response(
        JSON.stringify({
          rates: {
            USD: 1,
            MYR: 4.5,
            JPY: 150,
            SGD: 1.35,
            EUR: 0.92,
            GBP: 0.79,
          },
        }),
        { status: 200 },
      ),
    );

    const fx = new CurrencyExchangeService(fetchMock, () => undefined);
    const snap1 = await fx.createSnapshot({
      baseCurrency: 'MYR',
      destinationCurrency: 'JPY',
    });

    expect(snap1.cached).toBe(false);
    expect(snap1.usdToBaseRate).toBe(4.5);
    expect(snap1.usdToDestinationRate).toBe(150);

    // RM 4,500 -> US$1,000 -> JPY 150,000 (15,000,000 minor units)
    const usd = fx.convertToUsd(4500, snap1);
    expect(usd).toBe(1000);
    expect(fx.convertUsdToDestinationMinor(usd, snap1)).toBe(15000000);
    expect(fx.convertUsdToBaseMinor(usd, snap1)).toBe(450000);

    // Second call hits 24h cache without extra HTTP calls
    const snap2 = await fx.createSnapshot({
      baseCurrency: 'MYR',
      destinationCurrency: 'JPY',
    });
    expect(snap2.cached).toBe(true);
    expect(fetchMock).toHaveBeenCalledTimes(1);
  });

  it('automatically fails over to Frankfurter when ExchangeRate-API fails', async () => {
    const fetchMock = vi
      .fn<FetchLike>()
      .mockResolvedValueOnce(new Response('', { status: 503 }))
      .mockResolvedValueOnce(
        new Response(
          JSON.stringify({
            rates: { MYR: 4.4, JPY: 155, SGD: 1.34, EUR: 0.91, GBP: 0.78 },
          }),
          { status: 200 },
        ),
      );

    const fx = new CurrencyExchangeService(fetchMock, () => undefined);
    const snap = await fx.createSnapshot({
      baseCurrency: 'MYR',
      destinationCurrency: 'JPY',
    });
    expect(snap.provider).toBe('frankfurter');
    expect(snap.usdToDestinationRate).toBe(155);
  });

  it('pauses with HTTP 503 FX_UNAVAILABLE when all FX providers fail and no cache exists', async () => {
    const fetchMock = vi.fn<FetchLike>().mockRejectedValue(new Error('Network down'));
    const fx = new CurrencyExchangeService(fetchMock, () => undefined);

    await expect(
      fx.createSnapshot({ baseCurrency: 'MYR', destinationCurrency: 'JPY' }),
    ).rejects.toMatchObject({
      statusCode: 503,
      code: 'FX_UNAVAILABLE',
    });
  });
});
