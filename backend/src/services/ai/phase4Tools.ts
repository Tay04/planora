import { z } from 'zod';
import { env } from '../../config/env.js';
import { AppError } from '../../middleware/errorHandler.js';
import {
  haversineDistanceMeters,
  type GeoapifyService,
} from '../geo/geoapify.js';
import type { OpenMeteoService } from '../geo/openMeteo.js';
import { GeminiProvider, RequestCancelledError } from './gemini.js';
import { GroqProvider } from './groq.js';
import type { AiTextProvider } from './schemas.js';

// ============================================================================
// Phase 4 Zod Request & Response Schemas
// ============================================================================

const ALLOWED_IMAGE_MIMES = new Set([
  'image/jpeg',
  'image/jpg',
  'image/png',
  'image/webp',
  'image/heic',
]);

const PLANORA_EXPENSE_CATEGORIES = [
  'Food',
  'Transport',
  'Stay',
  'Shopping',
  'Tickets',
  'Activities',
  'Pre-Trip',
  'Other',
] as const;

export const scanReceiptRequestSchema = z.object({
  imageBase64: z.string().trim().min(16, 'Image payload is required.').max(7_000_000),
  mimeType: z
    .string()
    .trim()
    .toLowerCase()
    .refine((m) => ALLOWED_IMAGE_MIMES.has(m), {
      message: 'Unsupported image format. Please use JPEG, PNG, or WebP.',
    }),
  defaultCurrency: z.string().trim().toUpperCase().min(3).max(4).default('USD'),
  receiptUrl: z.string().trim().url().max(500).optional(),
});

export const receiptScanResultSchema = z.object({
  merchant: z.string().trim().min(1).max(120),
  amount: z.coerce.number().min(0).max(100_000_000),
  currency: z.string().trim().toUpperCase().min(3).max(4),
  category: z.string().trim().min(1).max(30),
  dateYmd: z.string().trim().nullable().optional(),
  items: z
    .array(
      z.object({
        name: z.string().trim().min(1).max(100),
        amount: z.coerce.number().min(0).optional(),
      }),
    )
    .max(25)
    .default([]),
  confidence: z.enum(['high', 'medium', 'low']).default('medium'),
  notes: z.string().trim().max(300).default(''),
});

export const translatePhotoRequestSchema = z.object({
  imageBase64: z.string().trim().min(16, 'Image payload is required.').max(7_000_000),
  mimeType: z
    .string()
    .trim()
    .toLowerCase()
    .refine((m) => ALLOWED_IMAGE_MIMES.has(m), {
      message: 'Unsupported image format. Please use JPEG, PNG, or WebP.',
    }),
  targetLanguage: z.string().trim().min(2).max(40).default('English'),
  contextHint: z.string().trim().max(160).optional(),
});

export const photoTranslationResultSchema = z.object({
  sourceLanguage: z.string().trim().min(1).max(60),
  summary: z.string().trim().min(1).max(400),
  items: z
    .array(
      z.object({
        original: z.string().trim().min(1).max(160),
        english: z.string().trim().min(1).max(200),
        note: z.string().trim().max(220).default(''),
        estimatedPrice: z.string().trim().max(40).optional(),
      }),
    )
    .max(30)
    .default([]),
  culturalTip: z.string().trim().max(300).default(''),
});

export const parseLinkRequestSchema = z
  .object({
    url: z.string().trim().url('Please provide a valid http(s) URL.').max(600).optional(),
    rawText: z.string().trim().max(15000).optional(),
    destinationCity: z.string().trim().max(80).optional(),
    destinationCountry: z.string().trim().max(80).optional(),
    destinationLat: z.coerce.number().min(-90).max(90).optional(),
    destinationLng: z.coerce.number().min(-180).max(180).optional(),
    maxDays: z.coerce.number().int().min(1).max(30).default(5),
  })
  .refine(
    (d) => Boolean(d.url?.trim()) || Boolean(d.rawText && d.rawText.trim().length >= 8),
    { message: 'Provide either a travel URL or at least 8 characters of itinerary text.' },
  );

const parsedPlacesLlmSchema = z.object({
  sourceTitle: z.string().trim().min(1).max(140),
  summary: z.string().trim().min(1).max(400),
  detectedCity: z.string().trim().max(80).default(''),
  places: z
    .array(
      z.object({
        title: z.string().trim().min(1).max(120),
        category: z.string().trim().min(1).max(40).default('Landmark'),
        dayIndex: z.coerce.number().int().min(1).max(30).default(1),
        startTime: z.string().trim().max(20).default('10:00'),
        endTime: z.string().trim().max(20).default('11:30'),
        note: z.string().trim().max(400).default(''),
        address: z.string().trim().max(200).default(''),
      }),
    )
    .min(1)
    .max(20),
});

export const judgeRouteRequestSchema = z.object({
  tripTitle: z.string().trim().min(1).max(140),
  destination: z.string().trim().min(1).max(140),
  destinationLat: z.coerce.number().min(-90).max(90).optional(),
  destinationLng: z.coerce.number().min(-180).max(180).optional(),
  travelDateMode: z.enum(['SPECIFIC_DATES', 'FLEXIBLE_DURATION']).default('FLEXIBLE_DURATION'),
  startDate: z.string().trim().nullable().optional(),
  endDate: z.string().trim().nullable().optional(),
  totalDays: z.coerce.number().int().min(1).max(30).default(1),
  stops: z
    .array(
      z.object({
        dayIndex: z.coerce.number().int().min(0).max(30),
        title: z.string().trim().min(1).max(120),
        category: z.string().trim().max(40).default('Landmark'),
        startTime: z.string().trim().max(20).default('09:00'),
        endTime: z.string().trim().max(20).default('10:00'),
        lat: z.coerce.number().default(0),
        lng: z.coerce.number().default(0),
        note: z.string().trim().max(400).default(''),
      }),
    )
    .max(120),
});

const judgeRouteLlmSchema = z.object({
  score: z.coerce.number().int().min(0).max(100),
  verdict: z.string().trim().min(1).max(80),
  summary: z.string().trim().min(1).max(450),
  strengths: z.array(z.string().trim().min(1).max(200)).max(6).default([]),
  issues: z
    .array(
      z.object({
        dayIndex: z.coerce.number().int().min(0).max(30),
        severity: z.enum(['high', 'medium', 'low']).default('medium'),
        title: z.string().trim().min(1).max(120),
        detail: z.string().trim().min(1).max(300),
        fixSuggestion: z.string().trim().min(1).max(260),
      }),
    )
    .max(8)
    .default([]),
});

export interface VisionJsonProvider {
  readonly name: string;
  generateJsonFromImage(params: {
    systemPrompt: string;
    userPrompt: string;
    imageBase64: string;
    mimeType: string;
    signal?: AbortSignal;
  }): Promise<string>;
}

export interface Phase4ToolsOptions {
  visionProvider?: VisionJsonProvider;
  primaryText?: AiTextProvider;
  fallbackText?: AiTextProvider;
  geoapify: GeoapifyService;
  openMeteo?: OpenMeteoService;
  fetchFn?: typeof fetch;
  isMockMode?: () => boolean;
}

function normalizeExpenseCategory(raw: string): string {
  const lower = raw.toLowerCase();
  for (const cat of PLANORA_EXPENSE_CATEGORIES) {
    if (cat.toLowerCase() === lower) return cat;
  }
  if (/food|restaurant|cafe|coffee|meal|dining|ramen|bakery|bar/.test(lower)) return 'Food';
  if (/taxi|grab|uber|train|mrt|metro|bus|flight|transport|fuel/.test(lower)) return 'Transport';
  if (/hotel|hostel|airbnb|resort|stay|lodging/.test(lower)) return 'Stay';
  if (/shop|mall|retail|souvenir|clothing|mart|store/.test(lower)) return 'Shopping';
  if (/ticket|museum|entry|pass|admission|park/.test(lower)) return 'Tickets';
  if (/tour|spa|activity|entertainment|concert/.test(lower)) return 'Activities';
  if (/visa|insurance|sim|esim|luggage/.test(lower)) return 'Pre-Trip';
  return 'Other';
}

function stripDataUriPrefix(raw: string): string {
  const idx = raw.indexOf('base64,');
  return idx !== -1 ? raw.slice(idx + 'base64,'.length).trim() : raw.trim();
}

function parseLooseJson<T extends z.ZodTypeAny>(raw: string, schema: T): z.output<T> {
  const cleaned = raw
    .trim()
    .replace(/^```(?:json)?\s*/i, '')
    .replace(/\s*```$/i, '')
    .trim();
  let parsed: unknown;
  try {
    parsed = JSON.parse(cleaned);
  } catch {
    const start = cleaned.indexOf('{');
    const end = cleaned.lastIndexOf('}');
    if (start === -1 || end <= start) {
      throw new AppError(502, 'AI_INVALID_JSON', 'AI returned malformed JSON.', true);
    }
    parsed = JSON.parse(cleaned.slice(start, end + 1));
  }
  const validated = schema.safeParse(parsed);
  if (!validated.success) {
    throw new AppError(
      502,
      'AI_SCHEMA_MISMATCH',
      validated.error.issues[0]?.message ?? 'AI output did not match expected schema.',
      true,
    );
  }
  return validated.data;
}

/**
 * SSRF protection for `/api/v1/ai/parse-link`: rejects private/loopback hosts
 * and non-http(s) protocols before issuing any outbound fetch.
 */
export function isSafePublicHttpUrl(rawUrl: string): boolean {
  let parsed: URL;
  try {
    parsed = new URL(rawUrl);
  } catch {
    return false;
  }
  if (parsed.protocol !== 'http:' && parsed.protocol !== 'https:') return false;
  const host = parsed.hostname.toLowerCase();
  if (
    host === 'localhost' ||
    host === '0.0.0.0' ||
    host === '::1' ||
    host === '[::1]' ||
    host.endsWith('.local') ||
    host.endsWith('.internal') ||
    /^127\./.test(host) ||
    /^10\./.test(host) ||
    /^192\.168\./.test(host) ||
    /^169\.254\./.test(host) ||
    /^172\.(1[6-9]|2\d|3[0-1])\./.test(host)
  ) {
    return false;
  }
  return true;
}

function stripHtmlToText(html: string): string {
  return html
    .replace(/<script[\s\S]*?<\/script>/gi, ' ')
    .replace(/<style[\s\S]*?<\/style>/gi, ' ')
    .replace(/<noscript[\s\S]*?<\/noscript>/gi, ' ')
    .replace(/<\/?(p|div|li|br|h[1-6]|tr|section|article)[^>]*>/gi, '\n')
    .replace(/<[^>]+>/g, ' ')
    .replace(/&nbsp;/gi, ' ')
    .replace(/&amp;/gi, '&')
    .replace(/&lt;/gi, '<')
    .replace(/&gt;/gi, '>')
    .replace(/&quot;/gi, '"')
    .replace(/[ \t]+/g, ' ')
    .replace(/\n{3,}/g, '\n\n')
    .trim()
    .slice(0, 12000);
}

/**
 * Phase 4 Advanced AI & Vision Tools Service:
 * - Multimodal Receipt OCR (`AI Log`)
 * - Multimodal Menu / Sign Photo Translator (`Photo Translate`)
 * - Travel Link / Text Parser with Geoapify Coordinate Grounding (`Parse Link`)
 * - Deterministic + AI Route Pacing & Backtracking Evaluator (`Itinerary Judge`)
 */
export class Phase4AiToolsService {
  private readonly visionProvider: VisionJsonProvider;
  private readonly primaryText: AiTextProvider;
  private readonly fallbackText: AiTextProvider;
  private readonly geoapify: GeoapifyService;
  private readonly openMeteo?: OpenMeteoService;
  private readonly fetchFn: typeof fetch;
  private readonly isMockMode: () => boolean;

  constructor(options: Phase4ToolsOptions) {
    const gemini = new GeminiProvider();
    this.visionProvider = options.visionProvider ?? gemini;
    this.primaryText = options.primaryText ?? gemini;
    this.fallbackText = options.fallbackText ?? new GroqProvider();
    this.geoapify = options.geoapify;
    this.openMeteo = options.openMeteo;
    this.fetchFn = options.fetchFn ?? fetch;
    this.isMockMode = options.isMockMode ?? (() => Boolean(env.AI_MOCK_MODE));
  }

  async scanReceipt(
    input: z.infer<typeof scanReceiptRequestSchema>,
    signal?: AbortSignal,
  ) {
    if (this.isMockMode()) {
      return {
        data: {
          merchant: 'Ichiran Ramen Shibuya',
          amountMinor: 248000,
          currency: input.defaultCurrency === 'JPY' ? 'JPY' : 'JPY',
          category: 'Food',
          dateYmd: new Date().toISOString().slice(0, 10),
          items: [
            { name: 'Tonkotsu Ramen Bowl', amount: 1180 },
            { name: 'Extra Chashu & Soft Egg', amount: 520 },
            { name: 'Matcha Almond Pudding', amount: 780 },
          ],
          confidence: 'high' as const,
          notes: 'Mock receipt OCR sample for local/demo verification.',
          receiptUrl: input.receiptUrl ?? null,
        },
        meta: { provider: 'mock-vision', cached: false, isMock: true },
      };
    }

    const cleanBase64 = stripDataUriPrefix(input.imageBase64);
    const systemPrompt = `You are Planora Receipt OCR. Read the receipt image accurately and return ONLY valid JSON matching:
{
  "merchant": "Store or restaurant name in English/Latin characters",
  "amount": 42.50,
  "currency": "ISO 4217 code such as MYR, SGD, JPY, USD",
  "category": "One of: Food, Transport, Stay, Shopping, Tickets, Activities, Pre-Trip, Other",
  "dateYmd": "YYYY-MM-DD or null if unreadable",
  "items": [{"name": "Item name", "amount": 12.50}],
  "confidence": "high | medium | low",
  "notes": "Brief English summary of subtotal/tax/service charge if shown"
}
Rules:
- Never fabricate amounts not visible on the receipt. If total is unclear, set confidence to "low".
- Use ${input.defaultCurrency} only if the currency symbol/code is not printed on the receipt.`;

    try {
      const raw = await this.visionProvider.generateJsonFromImage({
        systemPrompt,
        userPrompt: `Extract the total paid amount, currency, merchant name, category, and line items from this receipt. Default trip currency if unprinted: ${input.defaultCurrency}.`,
        imageBase64: cleanBase64,
        mimeType: input.mimeType === 'image/jpg' ? 'image/jpeg' : input.mimeType,
        signal,
      });

      const parsed = parseLooseJson(raw, receiptScanResultSchema);
      const amountMinor = Math.max(0, Math.round(parsed.amount * 100));

      return {
        data: {
          merchant: parsed.merchant,
          amountMinor,
          currency: parsed.currency,
          category: normalizeExpenseCategory(parsed.category),
          dateYmd: parsed.dateYmd ?? null,
          items: parsed.items,
          confidence: parsed.confidence,
          notes: parsed.notes,
          receiptUrl: input.receiptUrl ?? null,
        },
        meta: { provider: this.visionProvider.name, cached: false, isMock: false },
      };
    } catch (err) {
      if (err instanceof RequestCancelledError || err instanceof AppError) throw err;
      throw new AppError(
        503,
        'VISION_PROVIDER_UNAVAILABLE',
        'Receipt scanner is temporarily unavailable. You can still log the expense manually.',
        true,
      );
    }
  }

  async translatePhoto(
    input: z.infer<typeof translatePhotoRequestSchema>,
    signal?: AbortSignal,
  ) {
    if (this.isMockMode()) {
      return {
        data: {
          sourceLanguage: 'Japanese',
          summary: 'Traditional Kyoto izakaya dinner menu with grilled skewers, noodle bowls, and seasonal drinks.',
          items: [
            {
              original: '鶏もも塩焼き (Tori Momo Shioyaki)',
              english: 'Charcoal-Grilled Chicken Thigh with Sea Salt',
              note: 'Savory, lightly salted; gluten-free option.',
              estimatedPrice: '¥680',
            },
            {
              original: '抹茶わらび餅 (Matcha Warabimochi)',
              english: 'Uji Matcha Bracken-Starch Mochi',
              note: 'Served chilled with roasted soybean flour (kinako).',
              estimatedPrice: '¥550',
            },
          ],
          culturalTip: 'Many Kyoto izakayas include a small table appetizer (otoshi) for ¥300–¥500 per guest.',
        },
        meta: { provider: 'mock-vision', cached: false, isMock: true },
      };
    }

    const cleanBase64 = stripDataUriPrefix(input.imageBase64);
    const systemPrompt = `You are Planora Photo Translator for travelers. Translate the text in this travel photo (menu, street sign, transit board, or ticket) into clear ${input.targetLanguage}. Return ONLY valid JSON:
{
  "sourceLanguage": "Detected language name in English",
  "summary": "1-2 sentence overview of what the menu/sign says",
  "items": [
    {
      "original": "Original phrase or dish name",
      "english": "Clear English translation",
      "note": "Helpful dietary/allergen or practical travel explanation",
      "estimatedPrice": "Visible price string if shown, else omit"
    }
  ],
  "culturalTip": "One practical local ordering or etiquette tip"
}`;

    try {
      const raw = await this.visionProvider.generateJsonFromImage({
        systemPrompt,
        userPrompt: input.contextHint
          ? `Translate this photo into ${input.targetLanguage}. Context: ${input.contextHint}`
          : `Translate all visible menu items, signs, and important instructions in this photo into ${input.targetLanguage}.`,
        imageBase64: cleanBase64,
        mimeType: input.mimeType === 'image/jpg' ? 'image/jpeg' : input.mimeType,
        signal,
      });

      const parsed = parseLooseJson(raw, photoTranslationResultSchema);
      return {
        data: parsed,
        meta: { provider: this.visionProvider.name, cached: false, isMock: false },
      };
    } catch (err) {
      if (err instanceof RequestCancelledError || err instanceof AppError) throw err;
      throw new AppError(
        503,
        'VISION_PROVIDER_UNAVAILABLE',
        'Photo translation is temporarily unavailable. Please try again shortly.',
        true,
      );
    }
  }

  async parseLink(
    input: z.infer<typeof parseLinkRequestSchema>,
    signal?: AbortSignal,
  ) {
    let sourceText = (input.rawText ?? '').trim();
    let fetchedFromUrl = false;

    if (input.url) {
      if (!isSafePublicHttpUrl(input.url)) {
        throw new AppError(
          400,
          'INVALID_URL',
          'Only public http:// or https:// travel links can be parsed.',
        );
      }

      if (!sourceText) {
        const controller = new AbortController();
        const timer = setTimeout(() => controller.abort(), 7000);
        try {
          const response = await this.fetchFn(input.url, {
            signal: controller.signal,
            headers: {
              'User-Agent': 'PlanoraTravelParser/1.0 (+https://planora-456d0.web.app)',
              Accept: 'text/html,text/plain;q=0.9,*/*;q=0.1',
            },
          });
          if (!response.ok) {
            throw new AppError(
              422,
              'LINK_FETCH_FAILED',
              `Could not read that URL (HTTP ${response.status}). Try pasting the itinerary text directly instead.`,
              true,
            );
          }
          const html = (await response.text()).slice(0, 250_000);
          sourceText = stripHtmlToText(html);
          fetchedFromUrl = true;
        } catch (err) {
          if (err instanceof AppError) throw err;
          throw new AppError(
            422,
            'LINK_FETCH_FAILED',
            'Unable to reach that link. Some travel blogs block bots — paste the itinerary text directly to parse it.',
            true,
          );
        } finally {
          clearTimeout(timer);
        }
      }
    }

    if (sourceText.length < 8) {
      throw new AppError(
        400,
        'EMPTY_SOURCE_CONTENT',
        'Could not extract readable itinerary text from this link. Try pasting the itinerary text directly.',
      );
    }

    const cityHint = input.destinationCity?.trim() || '';
    const countryHint = input.destinationCountry?.trim() || '';

    let extracted: z.infer<typeof parsedPlacesLlmSchema>;
    let providerName = 'mock-ai';
    let fallbackUsed = false;

    if (this.isMockMode()) {
      extracted = {
        sourceTitle: cityHint ? `Curated ${cityHint} Picks` : 'Parsed Travel Guide',
        summary: `Extracted 3 real stops from your ${fetchedFromUrl ? 'link' : 'notes'} ready to add to your itinerary.`,
        detectedCity: cityHint || 'Singapore',
        places: [
          {
            title: cityHint ? `${cityHint} Central Heritage Market` : 'Tiong Bahru Market',
            category: 'Dining',
            dayIndex: 1,
            startTime: '09:30',
            endTime: '11:00',
            note: 'Popular morning hawker & local pastry stop extracted from your guide.',
            address: cityHint || '30 Seng Poh Rd, Singapore',
          },
          {
            title: cityHint ? `${cityHint} Old Town Walk` : 'National Gallery Singapore',
            category: 'Heritage',
            dayIndex: 1,
            startTime: '13:30',
            endTime: '15:30',
            note: 'Iconic cultural landmark extracted from your itinerary notes.',
            address: cityHint || '1 St Andrew\'s Rd, Singapore',
          },
          {
            title: cityHint ? `${cityHint} Waterfront Promenade` : 'Marina Barrage Sunset Lawn',
            category: 'Nature',
            dayIndex: Math.min(2, input.maxDays),
            startTime: '17:30',
            endTime: '19:00',
            note: 'Relaxed sunset viewpoint extracted from your guide.',
            address: cityHint || '8 Marina Gardens Dr, Singapore',
          },
        ],
      };
    } else {
      const systemPrompt = `You are Planora Link & Itinerary Parser. Extract real, concrete travel places (attractions, restaurants, cafes, neighborhoods, viewpoints) from the supplied travel guide text. Return ONLY valid JSON:
{
  "sourceTitle": "Short English title for this guide",
  "summary": "1-2 sentence summary of the extracted stops",
  "detectedCity": "Primary city name",
  "places": [
    {
      "title": "Exact place name",
      "category": "One of: Landmark, Dining, Cafe, Heritage, Museum, Nature, District, Shopping",
      "dayIndex": 1,
      "startTime": "10:00",
      "endTime": "11:30",
      "note": "Practical 1-sentence reason to visit from the source",
      "address": "Neighborhood or street if mentioned"
    }
  ]
}
Rules:
- Extract 1 to 12 real places actually mentioned in the text; never invent places not in the source.
- Clamp dayIndex between 1 and ${input.maxDays}.`;

      const userPrompt = [
        cityHint ? `Trip Destination Context: ${cityHint}${countryHint ? `, ${countryHint}` : ''}` : null,
        input.url ? `Source URL: ${input.url}` : null,
        `Source Content:\n${sourceText}`,
      ]
        .filter(Boolean)
        .join('\n\n');

      const generated = await this._runTextWithFallback(systemPrompt, userPrompt, signal);
      extracted = parseLooseJson(generated.raw, parsedPlacesLlmSchema);
      providerName = generated.provider;
      fallbackUsed = generated.fallbackUsed;
    }

    // Ground every extracted place via proximity-biased Geoapify so navigation works immediately
    const effectiveCity = cityHint || extracted.detectedCity;
    const hasBias =
      typeof input.destinationLat === 'number' &&
      typeof input.destinationLng === 'number' &&
      (input.destinationLat !== 0 || input.destinationLng !== 0);

    const groundedPlaces = await Promise.all(
      extracted.places.map(async (place) => {
        let lat = 0;
        let lng = 0;
        let address = place.address;

        try {
          const query = effectiveCity
            ? `${place.title}, ${effectiveCity}${countryHint ? `, ${countryHint}` : ''}`
            : place.title;
          const lookup = await this.geoapify.searchPlaces({
            query,
            lat: hasBias ? input.destinationLat : undefined,
            lng: hasBias ? input.destinationLng : undefined,
            limit: 3,
          });
          const best = lookup.data.find((candidate) => {
            if (!hasBias) return true;
            return (
              haversineDistanceMeters(
                candidate.lat,
                candidate.lng,
                input.destinationLat!,
                input.destinationLng!,
              ) <= 150_000
            );
          });
          if (best) {
            lat = best.lat;
            lng = best.lng;
            address = best.address || address;
          }
        } catch {
          // Non-fatal: stop still imports cleanly with destination-qualified fallback navigation
        }

        return {
          ...place,
          dayIndex: Math.min(Math.max(place.dayIndex, 1), input.maxDays),
          address,
          lat,
          lng,
          verifiedCoordinates: lat !== 0 || lng !== 0,
        };
      }),
    );

    return {
      data: {
        sourceTitle: extracted.sourceTitle,
        summary: extracted.summary,
        detectedCity: effectiveCity,
        fetchedFromUrl,
        places: groundedPlaces,
      },
      meta: {
        provider: providerName,
        fallbackUsed,
        isMock: this.isMockMode(),
      },
    };
  }

  async judgeRoute(
    input: z.infer<typeof judgeRouteRequestSchema>,
    signal?: AbortSignal,
  ) {
    // 1. Compute deterministic pacing & geographic distance metrics per day
    const scheduledStops = input.stops.filter((s) => s.dayIndex >= 1);
    const byDay = new Map<number, typeof scheduledStops>();
    for (const stop of scheduledStops) {
      const list = byDay.get(stop.dayIndex) ?? [];
      list.push(stop);
      byDay.set(stop.dayIndex, list);
    }

    let busiestDay = 1;
    let busiestCount = 0;
    let totalMeters = 0;
    const daySummaries: string[] = [];

    for (let day = 1; day <= input.totalDays; day++) {
      const stops = byDay.get(day) ?? [];
      if (stops.length > busiestCount) {
        busiestCount = stops.length;
        busiestDay = day;
      }
      let dayMeters = 0;
      const withCoords = stops.filter((s) => s.lat !== 0 || s.lng !== 0);
      for (let i = 0; i < withCoords.length - 1; i++) {
        dayMeters += haversineDistanceMeters(
          withCoords[i]!.lat,
          withCoords[i]!.lng,
          withCoords[i + 1]!.lat,
          withCoords[i + 1]!.lng,
        );
      }
      totalMeters += dayMeters;
      const stopLine =
        stops.length === 0
          ? 'No stops scheduled'
          : stops
              .map((s) => `${s.startTime} ${s.title} (${s.category})`)
              .join(' -> ');
      daySummaries.push(
        `Day ${day} (${stops.length} stops, ~${(dayMeters / 1000).toFixed(1)} km between pinned stops): ${stopLine}`,
      );
    }

    const avgStopsPerDay =
      input.totalDays > 0
        ? Number((scheduledStops.length / input.totalDays).toFixed(1))
        : 0;
    const estimatedTotalKm = Number((totalMeters / 1000).toFixed(1));

    // Optional live weather risk check when trip has specific dates within 7 days
    let weatherWarning: string | null = null;
    if (
      input.travelDateMode === 'SPECIFIC_DATES' &&
      input.startDate &&
      this.openMeteo &&
      typeof input.destinationLat === 'number' &&
      typeof input.destinationLng === 'number' &&
      (input.destinationLat !== 0 || input.destinationLng !== 0)
    ) {
      const startMs = Date.parse(`${input.startDate}T00:00:00Z`);
      const diffDays = Math.floor((startMs - Date.now()) / 86_400_000);
      if (diffDays >= 0 && diffDays <= 7) {
        try {
          const wx = await this.openMeteo.getForecast({
            lat: input.destinationLat,
            lng: input.destinationLng,
            date: input.startDate,
          });
          if (wx.data.rainAlert.hasRainRisk) {
            weatherWarning = `Rain risk on ${input.startDate} (${wx.data.rainAlert.peakProbability}% peak between ${wx.data.rainAlert.windowStart}-${wx.data.rainAlert.windowEnd}). Keep an indoor backup ready.`;
          }
        } catch {
          // Non-fatal
        }
      }
    }

    if (scheduledStops.length === 0) {
      return {
        data: {
          score: 35,
          verdict: 'Needs More Stops',
          summary: `Your ${input.totalDays}-day ${input.destination} itinerary currently has no scheduled stops yet. Add landmarks or use Ask AI to draft a balanced route.`,
          metrics: {
            totalStops: 0,
            busiestDay: 1,
            avgStopsPerDay: 0,
            estimatedTotalKm: 0,
          },
          strengths: ['Clean slate ready for customized pacing and neighborhood grouping.'],
          issues: [
            {
              dayIndex: 1,
              severity: 'high' as const,
              title: 'Empty Day 1 schedule',
              detail: 'No stops are assigned to Day 1 yet.',
              fixSuggestion: 'Tap Ask AI or Add Stop to anchor your morning, lunch, and evening.',
            },
          ],
          weatherWarning,
        },
        meta: { provider: 'deterministic-judge', fallbackUsed: false, isMock: this.isMockMode() },
      };
    }

    if (this.isMockMode()) {
      const overloaded = busiestCount >= 6;
      const score = overloaded ? 72 : 88;
      return {
        data: {
          score,
          verdict: overloaded ? 'Slightly Packed — Good Flow' : 'Well-Balanced Route',
          summary: `Your ${input.totalDays}-day ${input.destination} plan averages ${avgStopsPerDay} stops/day across ~${estimatedTotalKm} km with realistic neighborhood flow.`,
          metrics: {
            totalStops: scheduledStops.length,
            busiestDay,
            avgStopsPerDay,
            estimatedTotalKm,
          },
          strengths: [
            'Nearby cultural landmarks and food stops are clustered logically within the same district.',
            'Daily start times avoid exhausting dawn departures while preserving peak sightseeing hours.',
          ],
          issues: overloaded
            ? [
                {
                  dayIndex: busiestDay,
                  severity: 'medium' as const,
                  title: `Day ${busiestDay} has ${busiestCount} stops`,
                  detail: 'Packing 6+ stops into one day leaves little buffer for meals, queues, or transit.',
                  fixSuggestion: `Move 1–2 lower-priority stops from Day ${busiestDay} to a lighter day or Unscheduled.`,
                },
              ]
            : [
                {
                  dayIndex: busiestDay,
                  severity: 'low' as const,
                  title: 'Add a mid-afternoon cafe or rest break',
                  detail: `Day ${busiestDay} chains back-to-back stops without a dedicated 45-minute recharge window.`,
                  fixSuggestion: 'Insert a nearby cafe stop around 15:00 to keep energy high for evening activities.',
                },
              ],
          weatherWarning,
        },
        meta: { provider: 'mock-ai', fallbackUsed: false, isMock: true },
      };
    }

    const systemPrompt = `You are Planora Itinerary Judge, an expert travel route analyst. Evaluate the user's itinerary for realistic pacing, geographic backtracking, transit fatigue, meal gaps, and weather readiness. Return ONLY valid JSON:
{
  "score": 84,
  "verdict": "Short 2-4 word rating (e.g., Well-Balanced Route, Slightly Packed, High Backtracking)",
  "summary": "2-sentence constructive English assessment",
  "strengths": ["Concrete strength 1", "Concrete strength 2"],
  "issues": [
    {
      "dayIndex": 1,
      "severity": "high | medium | low",
      "title": "Short issue title",
      "detail": "Why this affects the traveler's day",
      "fixSuggestion": "Concrete actionable fix"
    }
  ]
}
Rules:
- Base your judgment strictly on the provided stops and distances. Do not invent stops or weather forecasts.`;

    const userPrompt = [
      `Trip: ${input.tripTitle} (${input.destination}, ${input.totalDays} days, mode: ${input.travelDateMode})`,
      `Computed Metrics: ${scheduledStops.length} total stops, avg ${avgStopsPerDay}/day, busiest Day ${busiestDay} (${busiestCount} stops), ~${estimatedTotalKm} km total point-to-point distance.`,
      weatherWarning ? `Weather Warning: ${weatherWarning}` : null,
      `Day-by-Day Schedule:\n${daySummaries.join('\n')}`,
    ]
      .filter(Boolean)
      .join('\n\n');

    const generated = await this._runTextWithFallback(systemPrompt, userPrompt, signal);
    const parsed = parseLooseJson(generated.raw, judgeRouteLlmSchema);

    return {
      data: {
        ...parsed,
        metrics: {
          totalStops: scheduledStops.length,
          busiestDay,
          avgStopsPerDay,
          estimatedTotalKm,
        },
        weatherWarning,
      },
      meta: {
        provider: generated.provider,
        fallbackUsed: generated.fallbackUsed,
        isMock: false,
      },
    };
  }

  private async _runTextWithFallback(
    systemPrompt: string,
    userPrompt: string,
    signal?: AbortSignal,
  ): Promise<{ raw: string; provider: string; fallbackUsed: boolean }> {
    try {
      const raw = await this.primaryText.generateJson(systemPrompt, userPrompt, signal);
      return { raw, provider: this.primaryText.name, fallbackUsed: false };
    } catch (primaryErr) {
      if (primaryErr instanceof RequestCancelledError) throw primaryErr;
      try {
        const raw = await this.fallbackText.generateJson(systemPrompt, userPrompt, signal);
        return { raw, provider: this.fallbackText.name, fallbackUsed: true };
      } catch (fallbackErr) {
        if (fallbackErr instanceof RequestCancelledError) throw fallbackErr;
        throw new AppError(
          503,
          'AI_PROVIDERS_UNAVAILABLE',
          'AI analysis providers are temporarily unavailable. Please try again in a moment.',
          true,
        );
      }
    }
  }
}
