import request from 'supertest';
import { describe, expect, it, vi } from 'vitest';
import { createApp } from '../app.js';
import { ProviderError } from '../services/ai/gemini.js';
import { AiOrchestrator, stripPii } from '../services/ai/orchestrator.js';
import type { AiTextProvider } from '../services/ai/schemas.js';
import { CurrencyExchangeService } from '../services/currency/fxService.js';
import { GeoapifyService, type FetchLike } from '../services/geo/geoapify.js';

const mockVerifier = async () => ({
  uid: 'user-ai-test',
  email: 'maya@planora.dev',
});

function createMockFx() {
  const fxFetch = vi.fn<FetchLike>().mockResolvedValue(
    new Response(
      JSON.stringify({
        rates: { USD: 1, MYR: 4.5, JPY: 150, SGD: 1.35, EUR: 0.92, GBP: 0.79 },
      }),
      { status: 200 },
    ),
  );
  return new CurrencyExchangeService(fxFetch, () => undefined);
}

const validLlmOutput = JSON.stringify({
  reply: 'Here is your personalized 2-day Tokyo food and culture itinerary.',
  suggestions: ['Swap dinner spot', 'Add shopping street'],
  routeCard: {
    title: 'Tokyo Food & Culture Plan',
    highlights: ['Local Food', 'Heritage'],
    stops: [
      {
        dayIndex: 1,
        title: 'Senso-ji Temple',
        category: 'Culture',
        startTime: '09:30',
        endTime: '11:00',
        note: 'Historic temple in Asakusa.',
        address: '',
        lat: 0,
        lng: 0,
        estimatedCostUsd: 10,
        requiresAdvanceBooking: false,
      },
      {
        dayIndex: 2,
        title: 'Tsukiji Outer Market',
        category: 'Food',
        startTime: '10:00',
        endTime: '12:00',
        note: 'Fresh street food and tea.',
        address: '4-16-2 Tsukiji, Tokyo',
        lat: 35.6655,
        lng: 139.7707,
        estimatedCostUsd: 30,
        requiresAdvanceBooking: false,
      },
    ],
  },
});

const completeFlexiblePrompt =
  'I want to spend 2 days in Tokyo with my boyfriend. My budget is RM3,000 per person, and I love food and culture.';

describe('Phase 2 AI Orchestrator, State Gate, FX Conversion & Groq Failover', () => {
  it('strips email addresses and phone numbers before sending prompts to LLMs', () => {
    const cleaned = stripPii('Email me at maya.lin@example.com or call +60 12-345 6789');
    expect(cleaned).not.toContain('maya.lin@example.com');
    expect(cleaned).not.toContain('345 6789');
    expect(cleaned).toContain('[redacted-email]');
    expect(cleaned).toContain('[redacted-phone]');
  });

  it('NEVER generates an itinerary when required planning fields are missing', async () => {
    const primary: AiTextProvider = {
      name: 'gemini-2.5-flash',
      generateJson: vi.fn(),
    };
    const orchestrator = new AiOrchestrator({
      primary,
      geoapify: new GeoapifyService(() => undefined),
      fxService: createMockFx(),
      isMockMode: () => false,
    });
    const app = createApp({ tokenVerifier: mockVerifier, aiOrchestrator: orchestrator });

    const res = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({ prompt: 'I want to visit Tokyo' });

    expect(res.status).toBe(200);
    expect(res.body.data.routeCard).toBeNull();
    expect(res.body.data.uiAction).toBe('DATE_MODE_SELECTOR');
    expect(res.body.data.planningState.generationStatus).toBe('WAITING_FOR_USER');
    expect(primary.generateJson).not.toHaveBeenCalled();
  });

  it('generates grounded Flexible Duration itinerary with FX snapshot and zero fake dates', async () => {
    const geoFetch = vi.fn<FetchLike>().mockImplementation(async (input) => {
      const url = String(input);
      if (url.includes('autocomplete')) {
        return new Response(
          JSON.stringify({
            features: [
              {
                properties: {
                  place_id: 'sensoji-1',
                  name: 'Senso-ji Temple',
                  formatted: '2-3-1 Asakusa, Tokyo',
                  lat: 35.7148,
                  lon: 139.7967,
                },
              },
            ],
          }),
          { status: 200 },
        );
      }
      return new Response('', { status: 429 });
    });

    const primary: AiTextProvider = {
      name: 'gemini-2.5-flash',
      generateJson: vi.fn().mockResolvedValue(validLlmOutput),
    };
    const fallback: AiTextProvider = {
      name: 'groq-llama-3.3-70b',
      generateJson: vi.fn(),
    };

    const orchestrator = new AiOrchestrator({
      primary,
      fallback,
      geoapify: new GeoapifyService(() => 'test-geo-key', geoFetch),
      fxService: createMockFx(),
      isMockMode: () => false,
    });

    const app = createApp({ tokenVerifier: mockVerifier, aiOrchestrator: orchestrator });

    const res = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({ prompt: completeFlexiblePrompt });

    expect(res.status).toBe(200);
    expect(res.body.meta.provider).toBe('gemini-2.5-flash');
    expect(res.body.data.routeCard.travelDateMode).toBe('FLEXIBLE_DURATION');
    expect(res.body.data.routeCard.startDate).toBeNull();
    expect(res.body.data.routeCard.endDate).toBeNull();
    expect(res.body.data.routeCard.weatherNotice).toBeNull();
    expect(res.body.data.routeCard.dateFlexibilityNote).toContain('Flexible itinerary');
    // Grounded lat/lng from Geoapify
    expect(res.body.data.routeCard.stops[0].lat).toBe(35.7148);
    // Consistent FX conversion: $10 + $30 = $40 USD -> JPY 6,000 (600,000 minor) & MYR 180 (18,000 minor)
    expect(res.body.data.routeCard.budgetSummary.userBudgetCurrency).toBe('MYR');
    expect(res.body.data.routeCard.budgetSummary.destinationCurrency).toBe('JPY');
    expect(res.body.data.routeCard.budgetSummary.estimatedTotalUsd).toBe(40);
    expect(res.body.data.routeCard.budgetSummary.estimatedTotalDestinationMinor).toBe(600000);
    expect(res.body.data.routeCard.budgetSummary.estimatedTotalUserCurrencyMinor).toBe(18000);
    expect(res.body.data.routeCard.budgetSummary.isEstimate).toBe(true);
  });

  it('automatically fails over from Gemini 429 to Groq Llama 3.3 70B without losing state', async () => {
    const primary: AiTextProvider = {
      name: 'gemini-2.5-flash',
      generateJson: vi
        .fn()
        .mockRejectedValue(new ProviderError('gemini-2.5-flash', 429, 'Quota exceeded')),
    };
    const fallback: AiTextProvider = {
      name: 'groq-llama-3.3-70b',
      generateJson: vi.fn().mockResolvedValue(validLlmOutput),
    };

    const orchestrator = new AiOrchestrator({
      primary,
      fallback,
      geoapify: new GeoapifyService(() => undefined),
      fxService: createMockFx(),
      isMockMode: () => false,
    });

    const app = createApp({ tokenVerifier: mockVerifier, aiOrchestrator: orchestrator });

    const res = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({ prompt: completeFlexiblePrompt });

    expect(res.status).toBe(200);
    expect(res.body.meta.provider).toBe('groq-llama-3.3-70b');
    expect(res.body.meta.fallbackUsed).toBe(true);
    expect(res.body.data.planningState.destination).toBe('Tokyo, Japan');
    expect(fallback.generateJson).toHaveBeenCalledTimes(1);
  });

  it('streams real backend status events and final result via POST /api/v1/ai/chat/stream', async () => {
    const orchestrator = new AiOrchestrator({
      geoapify: new GeoapifyService(() => undefined),
      fxService: createMockFx(),
      isMockMode: () => true,
    });
    const app = createApp({ tokenVerifier: mockVerifier, aiOrchestrator: orchestrator });

    const res = await request(app)
      .post('/api/v1/ai/chat/stream')
      .set('Authorization', 'Bearer valid-jwt')
      .send({ prompt: completeFlexiblePrompt });

    expect(res.status).toBe(200);
    const lines = res.text
      .trim()
      .split('\n')
      .map((l) => JSON.parse(l) as { type: string; status?: string; ok?: boolean });

    const statuses = lines.filter((l) => l.type === 'status').map((l) => l.status);
    expect(statuses).toContain('VALIDATING_INPUT');
    expect(statuses).toContain('CONVERTING_CURRENCY');
    expect(statuses).toContain('GENERATING_ITINERARY');
    expect(statuses).toContain('COMPLETED');
    expect(lines[lines.length - 1]).toMatchObject({ type: 'result', ok: true });
  });

  it('returns HTTP 503 retryable error when FX service fails during itinerary generation', async () => {
    const failingFx = new CurrencyExchangeService(
      vi.fn<FetchLike>().mockRejectedValue(new Error('FX offline')),
      () => undefined,
    );
    const orchestrator = new AiOrchestrator({
      geoapify: new GeoapifyService(() => undefined),
      fxService: failingFx,
      isMockMode: () => true,
    });
    const app = createApp({ tokenVerifier: mockVerifier, aiOrchestrator: orchestrator });

    const res = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({ prompt: completeFlexiblePrompt });

    expect(res.status).toBe(503);
    expect(res.body.error.code).toBe('FX_UNAVAILABLE');
  });

  it('returns HTTP 503 when both Gemini and Groq fail', async () => {
    const primary: AiTextProvider = {
      name: 'gemini-2.5-flash',
      generateJson: vi
        .fn()
        .mockRejectedValue(new ProviderError('gemini-2.5-flash', 429, 'Rate limited')),
    };
    const fallback: AiTextProvider = {
      name: 'groq-llama-3.3-70b',
      generateJson: vi
        .fn()
        .mockRejectedValue(new ProviderError('groq-llama-3.3-70b', 503, 'Down')),
    };

    const orchestrator = new AiOrchestrator({
      primary,
      fallback,
      geoapify: new GeoapifyService(() => undefined),
      fxService: createMockFx(),
      isMockMode: () => false,
    });

    const app = createApp({ tokenVerifier: mockVerifier, aiOrchestrator: orchestrator });

    const res = await request(app)
      .post('/api/v1/ai/chat')
      .set('Authorization', 'Bearer valid-jwt')
      .send({ prompt: completeFlexiblePrompt });

    expect(res.status).toBe(503);
    expect(res.body.error.code).toBe('AI_PROVIDERS_UNAVAILABLE');
    expect(res.body.error.retryable).toBe(true);
  });
});
