import crypto from 'node:crypto';
import request from 'supertest';
import { describe, expect, it, vi } from 'vitest';
import { createApp } from '../app.js';
import {
  Phase4AiToolsService,
  isSafePublicHttpUrl,
  type VisionJsonProvider,
} from '../services/ai/phase4Tools.js';
import type { AiTextProvider } from '../services/ai/schemas.js';
import { GeoapifyService } from '../services/geo/geoapify.js';
import { CloudinaryMediaService } from '../services/media/cloudinaryService.js';

const testTokenVerifier = async () => ({
  uid: 'phase4-user-1',
  email: 'maya@planora.app',
  name: 'Maya Lin',
});

describe('Phase 4 — Cloudinary Signed Uploads, Vision OCR/Translate, Parse Link & Itinerary Judge', () => {
  it('signs Cloudinary upload params with valid SHA-1 without leaking API secret', async () => {
    const mediaService = new CloudinaryMediaService(() => ({
      cloudName: 'demo-cloud',
      apiKey: 'demo-api-key',
      apiSecret: 'super-secret-value',
    }));
    const app = createApp({ tokenVerifier: testTokenVerifier, mediaService });

    const res = await request(app)
      .post('/api/v1/media/sign-upload')
      .set('Authorization', 'Bearer valid-token')
      .send({ folder: 'receipts' });

    expect(res.status).toBe(200);
    expect(res.body.ok).toBe(true);
    expect(res.body.data.cloudName).toBe('demo-cloud');
    expect(res.body.data.apiKey).toBe('demo-api-key');
    expect(res.body.data.folder).toBe('planora/receipts/phase4-user-1');
    expect(JSON.stringify(res.body)).not.toContain('super-secret-value');

    const expectedSig = crypto
      .createHash('sha1')
      .update(
        `folder=${res.body.data.folder}&public_id=${res.body.data.publicId}&timestamp=${res.body.data.timestamp}super-secret-value`,
      )
      .digest('hex');
    expect(res.body.data.signature).toBe(expectedSig);

    // Also supports plan cover photo folder
    const coverRes = await request(app)
      .post('/api/v1/media/sign-upload')
      .set('Authorization', 'Bearer valid-token')
      .send({ folder: 'covers' });
    expect(coverRes.status).toBe(200);
    expect(coverRes.body.data.folder).toBe('planora/covers/phase4-user-1');
  });

  it('scans a receipt image via Gemini Vision and normalizes category & integer minor units', async () => {
    const mockVision: VisionJsonProvider = {
      name: 'gemini-vision-test',
      generateJsonFromImage: vi.fn().mockResolvedValue(
        JSON.stringify({
          merchant: 'Bask Bear Coffee KL',
          amount: 28.5,
          currency: 'MYR',
          category: 'Coffee & Cafe',
          dateYmd: '2026-12-10',
          items: [{ name: 'Aren Palm Sugar Latte', amount: 14.5 }],
          confidence: 'high',
          notes: 'Includes 6% SST.',
        }),
      ),
    };

    const geoapify = new GeoapifyService(() => undefined);
    const phase4Tools = new Phase4AiToolsService({
      visionProvider: mockVision,
      geoapify,
    });
    const app = createApp({ tokenVerifier: testTokenVerifier, phase4Tools });

    const res = await request(app)
      .post('/api/v1/ai/scan-receipt')
      .set('Authorization', 'Bearer valid-token')
      .send({
        imageBase64: Buffer.from('fake-jpeg-bytes-for-test').toString('base64'),
        mimeType: 'image/jpeg',
        defaultCurrency: 'MYR',
      });

    expect(res.status).toBe(200);
    expect(res.body.data.merchant).toBe('Bask Bear Coffee KL');
    expect(res.body.data.amountMinor).toBe(2850);
    expect(res.body.data.currency).toBe('MYR');
    expect(res.body.data.category).toBe('Food');
  });

  it('analyzes multimodal vision-chat prompts (both translation and general travel photo analysis)', async () => {
    const mockVision: VisionJsonProvider = {
      name: 'gemini-vision-test',
      generateJsonFromImage: vi.fn().mockResolvedValue(
        JSON.stringify({
          reply: 'Detected language: Japanese.\n- Tonkotsu Ramen — ¥1,100\n- Gyoza (5 pcs) — ¥450',
          detectedLanguage: 'Japanese',
          isBlurryOrUnreadable: false,
          suggestions: ['Explain dietary allergens', 'Convert prices to MYR'],
        }),
      ),
    };

    const phase4Tools = new Phase4AiToolsService({
      visionProvider: mockVision,
      geoapify: new GeoapifyService(() => undefined),
    });
    const app = createApp({ tokenVerifier: testTokenVerifier, phase4Tools });

    const res = await request(app)
      .post('/api/v1/ai/vision-chat')
      .set('Authorization', 'Bearer valid-token')
      .send({
        imageBase64: Buffer.from('fake-menu-image-bytes').toString('base64'),
        mimeType: 'image/jpeg',
        prompt: 'Translate all visible text in this image into English.',
      });

    expect(res.status).toBe(200);
    expect(res.body.ok).toBe(true);
    expect(res.body.data.reply).toContain('Tonkotsu Ramen');
    expect(res.body.data.detectedLanguage).toBe('Japanese');
    expect(res.body.data.isBlurryOrUnreadable).toBe(false);

    // Non-English target language instruction (e.g. "Translate in Mandarin")
    const mandarinVision: VisionJsonProvider = {
      name: 'gemini-vision-test',
      generateJsonFromImage: vi.fn().mockResolvedValue(
        JSON.stringify({
          reply: 'BRT 服务已恢复正常运作。',
          detectedLanguage: 'Malay / English',
          isBlurryOrUnreadable: false,
          suggestions: ['Summarize key times'],
        }),
      ),
    };
    const mandarinTools = new Phase4AiToolsService({
      visionProvider: mandarinVision,
      geoapify: new GeoapifyService(() => undefined),
    });
    const mandarinApp = createApp({
      tokenVerifier: testTokenVerifier,
      phase4Tools: mandarinTools,
    });
    const mandarinRes = await request(mandarinApp)
      .post('/api/v1/ai/vision-chat')
      .set('Authorization', 'Bearer valid-token')
      .send({
        imageBase64: Buffer.from('fake-sign-image-bytes').toString('base64'),
        mimeType: 'image/jpeg',
        prompt: 'Translate in Mandarin',
      });

    expect(mandarinRes.status).toBe(200);
    expect(mandarinRes.body.data.reply).toContain('BRT');
    const visionCall = (mandarinVision.generateJsonFromImage as ReturnType<typeof vi.fn>).mock.calls[0]?.[0];
    expect(visionCall.userPrompt).toContain('Translate in Mandarin');
    expect(visionCall.systemPrompt).not.toContain('Always answer the user\'s actual request in English');
  });

  it('translates menu/sign photos into structured English items', async () => {
    const mockVision: VisionJsonProvider = {
      name: 'gemini-vision-test',
      generateJsonFromImage: vi.fn().mockResolvedValue(
        JSON.stringify({
          sourceLanguage: 'Japanese',
          summary: 'Ramen shop ticket machine options.',
          items: [
            {
              original: '味玉ラーメン',
              english: 'Ramen with Seasoned Soft-Boiled Egg',
              note: 'Contains pork broth and soy.',
              estimatedPrice: '¥1,100',
            },
          ],
          culturalTip: 'Insert cash first, then press the dish button.',
        }),
      ),
    };

    const phase4Tools = new Phase4AiToolsService({
      visionProvider: mockVision,
      geoapify: new GeoapifyService(() => undefined),
    });
    const app = createApp({ tokenVerifier: testTokenVerifier, phase4Tools });

    const res = await request(app)
      .post('/api/v1/ai/translate-photo')
      .set('Authorization', 'Bearer valid-token')
      .send({
        imageBase64: Buffer.from('fake-menu-image-bytes').toString('base64'),
        mimeType: 'image/png',
      });

    expect(res.status).toBe(200);
    expect(res.body.data.sourceLanguage).toBe('Japanese');
    expect(res.body.data.items).toHaveLength(1);
    expect(res.body.data.items[0].english).toContain('Soft-Boiled Egg');
  });

  it('blocks private SSRF URLs and parses travel notes with Geoapify coordinate grounding', async () => {
    expect(isSafePublicHttpUrl('http://127.0.0.1:4000/secret')).toBe(false);
    expect(isSafePublicHttpUrl('http://169.254.169.254/latest/meta-data')).toBe(false);
    expect(isSafePublicHttpUrl('https://travelblog.example.com/penang-3-days')).toBe(true);

    const mockText: AiTextProvider = {
      name: 'gemini-test',
      generateJson: vi.fn().mockResolvedValue(
        JSON.stringify({
          sourceTitle: 'Penang Heritage Eats',
          summary: 'Two iconic George Town stops.',
          detectedCity: 'Penang',
          places: [
            {
              title: 'Armenian Street',
              category: 'Heritage',
              dayIndex: 1,
              startTime: '10:00',
              endTime: '11:30',
              note: 'Famous street murals and shophouses.',
              address: 'George Town, Penang',
            },
          ],
        }),
      ),
    };

    const mockGeoFetch = vi.fn().mockResolvedValue({
      ok: true,
      json: async () => ({
        features: [
          {
            properties: {
              place_id: 'geo-armenian',
              name: 'Armenian Street',
              formatted: 'Lebuh Armenian, George Town, Penang, Malaysia',
              city: 'George Town',
              country: 'Malaysia',
              lat: 5.4149,
              lon: 100.3371,
            },
          },
        ],
      }),
    }) as unknown as typeof fetch;

    const geoapify = new GeoapifyService(() => 'test-geo-key', mockGeoFetch);
    const phase4Tools = new Phase4AiToolsService({
      primaryText: mockText,
      fallbackText: mockText,
      geoapify,
    });
    const app = createApp({ tokenVerifier: testTokenVerifier, phase4Tools });

    // SSRF attempt rejected with 400
    const ssrfRes = await request(app)
      .post('/api/v1/ai/parse-link')
      .set('Authorization', 'Bearer valid-token')
      .send({ url: 'http://127.0.0.1:8080/internal' });
    expect(ssrfRes.status).toBe(400);

    // Raw text parsed + Geoapify grounded
    const parseRes = await request(app)
      .post('/api/v1/ai/parse-link')
      .set('Authorization', 'Bearer valid-token')
      .send({
        rawText: 'Day 1 in Penang: Start at Armenian Street for murals and kopitiam breakfast.',
        destinationCity: 'Penang',
        destinationCountry: 'Malaysia',
        destinationLat: 5.4141,
        destinationLng: 100.3288,
      });

    expect(parseRes.status).toBe(200);
    expect(parseRes.body.data.places).toHaveLength(1);
    expect(parseRes.body.data.places[0].lat).toBeCloseTo(5.4149, 3);
    expect(parseRes.body.data.places[0].verifiedCoordinates).toBe(true);
  });

  it('evaluates itinerary pacing & distances via /api/v1/ai/judge-route', async () => {
    const mockText: AiTextProvider = {
      name: 'gemini-test',
      generateJson: vi.fn().mockResolvedValue(
        JSON.stringify({
          score: 86,
          verdict: 'Well-Balanced Route',
          summary: 'Strong neighborhood clustering with realistic walking distances.',
          strengths: ['Little India and Kampong Glam flow naturally together.'],
          issues: [
            {
              dayIndex: 1,
              severity: 'low',
              title: 'Tight midday window',
              detail: 'Only 20 minutes between stops 1 and 2.',
              fixSuggestion: 'Shift lunch 30 minutes later.',
            },
          ],
        }),
      ),
    };

    const phase4Tools = new Phase4AiToolsService({
      primaryText: mockText,
      fallbackText: mockText,
      geoapify: new GeoapifyService(() => undefined),
    });
    const app = createApp({ tokenVerifier: testTokenVerifier, phase4Tools });

    const res = await request(app)
      .post('/api/v1/ai/judge-route')
      .set('Authorization', 'Bearer valid-token')
      .send({
        tripTitle: 'Singapore Walk',
        destination: 'Singapore',
        totalDays: 2,
        stops: [
          {
            dayIndex: 1,
            title: 'Little India',
            category: 'District',
            startTime: '09:30',
            endTime: '10:30',
            lat: 1.3066,
            lng: 103.8518,
          },
          {
            dayIndex: 1,
            title: 'Haji Lane',
            category: 'Dining',
            startTime: '10:50',
            endTime: '12:30',
            lat: 1.3008,
            lng: 103.859,
          },
        ],
      });

    expect(res.status).toBe(200);
    expect(res.body.data.score).toBe(86);
    expect(res.body.data.metrics.totalStops).toBe(2);
    expect(res.body.data.metrics.estimatedTotalKm).toBeGreaterThan(0);
    expect(res.body.data.issues).toHaveLength(1);
  });
});
