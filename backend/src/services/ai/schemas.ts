import { z } from 'zod';

export const TRAVEL_INTEREST_CATEGORIES = [
  'Culture',
  'Food',
  'Adventure',
  'Nightlife',
  'Relaxation',
] as const;

export type TravelInterestCategory = (typeof TRAVEL_INTEREST_CATEGORIES)[number];

export const travelDateModeSchema = z.enum(['SPECIFIC_DATES', 'FLEXIBLE_DURATION']);
export type TravelDateMode = z.infer<typeof travelDateModeSchema>;

export const budgetTypeSchema = z.enum(['PER_PERSON', 'TOTAL_GROUP']);
export type BudgetType = z.infer<typeof budgetTypeSchema>;

export const budgetCurrencySourceSchema = z.enum([
  'USER_EXPLICIT',
  'DESTINATION_INFERRED',
  'AMBIGUOUS_PENDING',
  'UNSET',
]);
export type BudgetCurrencySource = z.infer<typeof budgetCurrencySourceSchema>;

export const aiConversationStatusSchema = z.enum([
  'IDLE',
  'COLLECTING_INFORMATION',
  'VALIDATING_INPUT',
  'WAITING_FOR_USER',
  'INVALID_INPUT',
  'CONVERTING_CURRENCY',
  'SEARCHING_PLACES',
  'GENERATING_ITINERARY',
  'VALIDATING_ITINERARY',
  'COMPLETED',
  'CANCELLED',
  'ERROR',
]);
export type AiConversationStatus = z.infer<typeof aiConversationStatusSchema>;

export const travelInterestSchema = z.enum(TRAVEL_INTEREST_CATEGORIES);

const ymdRegex = /^\d{4}-\d{2}-\d{2}$/;

/**
 * Discriminated Union enforcing conditional date validation:
 * - SPECIFIC_DATES requires startDate, endDate, and tripDuration (1..30)
 * - FLEXIBLE_DURATION requires startDate = null, endDate = null, and tripDuration (1..30)
 */
export const verifiedDateConfigSchema = z
  .discriminatedUnion('travelDateMode', [
    z.object({
      travelDateMode: z.literal('SPECIFIC_DATES'),
      startDate: z.string().regex(ymdRegex, 'Start date must be YYYY-MM-DD.'),
      endDate: z.string().regex(ymdRegex, 'End date must be YYYY-MM-DD.'),
      tripDuration: z.number().int().min(1).max(30),
    }),
    z.object({
      travelDateMode: z.literal('FLEXIBLE_DURATION'),
      startDate: z.null(),
      endDate: z.null(),
      tripDuration: z.number().int().min(1).max(30),
    }),
  ])
  .refine(
    (d) => d.travelDateMode !== 'SPECIFIC_DATES' || d.endDate >= d.startDate,
    {
      message: 'End date cannot be earlier than start date.',
      path: ['endDate'],
    },
  );
export type VerifiedDateConfig = z.infer<typeof verifiedDateConfigSchema>;

/**
 * Structured Travel Planning State persisted per conversation and UID.
 * Drives missing-information detection, validation, and cross-provider continuity.
 */
export const travelPlanningStateSchema = z.object({
  conversationId: z.string().max(128).default(''),
  userId: z.string().max(128).default(''),
  destination: z.string().max(120).nullable().default(null),
  pendingCountryOnly: z.string().max(80).nullable().default(null),
  countryCode: z.string().max(4).nullable().default(null),
  destinationLat: z.number().min(-90).max(90).nullable().default(null),
  destinationLng: z.number().min(-180).max(180).nullable().default(null),
  travelDateMode: travelDateModeSchema.nullable().default(null),
  startDate: z.string().regex(ymdRegex).nullable().default(null),
  endDate: z.string().regex(ymdRegex).nullable().default(null),
  tripDuration: z.number().int().min(1).max(30).nullable().default(null),
  preferredTravelPeriod: z.string().max(80).nullable().default(null),
  pendingDurationConfirmation: z.number().int().min(1).max(30).nullable().default(null),
  groupSize: z.number().int().min(1).max(50).nullable().default(null),
  budgetAmount: z.number().positive().max(1000000000).nullable().default(null),
  budgetCurrency: z.string().min(3).max(4).nullable().default(null),
  budgetCurrencySource: budgetCurrencySourceSchema.default('UNSET'),
  budgetType: budgetTypeSchema.nullable().default(null),
  destinationCurrency: z.string().min(3).max(4).nullable().default(null),
  budgetInUSD: z.number().nonnegative().nullable().default(null),
  travelInterests: z.array(travelInterestSchema).max(5).default([]),
  additionalPreferences: z.array(z.string().max(60)).max(12).default([]),
  missingFields: z.array(z.string().max(40)).max(12).default([]),
  currentQuestion: z.string().max(40).nullable().default(null),
  validationStatus: z.enum(['PENDING', 'VALID', 'INVALID']).default('PENDING'),
  generationStatus: aiConversationStatusSchema.default('IDLE'),
});

export type TravelPlanningState = z.infer<typeof travelPlanningStateSchema>;

export function createEmptyPlanningState(
  conversationId = '',
  userId = '',
): TravelPlanningState {
  return travelPlanningStateSchema.parse({ conversationId, userId });
}

export const travelTasteSchema = z.object({
  companions: z.array(z.string().max(40)).max(10).default([]),
  interests: z.array(z.string().max(40)).max(15).default([]),
  surprises: z.array(z.string().max(40)).max(10).default([]),
  avoidances: z.array(z.string().max(40)).max(10).default([]),
  specialNeeds: z.array(z.string().max(40)).max(10).default([]),
});
export type TravelTasteInput = z.infer<typeof travelTasteSchema>;

export const uiPromptActionSchema = z.enum([
  'NONE',
  'DATE_MODE_SELECTOR',
  'SPECIFIC_DATE_RANGE_PICKER',
  'FLEXIBLE_DURATION_SELECTOR',
  'TRAVEL_INTERESTS_SELECTOR',
  'BUDGET_TYPE_SELECTOR',
  'CURRENCY_CONFIRM_SELECTOR',
]);
export type UiPromptAction = z.infer<typeof uiPromptActionSchema>;

export const aiChatRequestSchema = z.object({
  conversationId: z.string().trim().max(128).optional(),
  prompt: z.string().trim().min(1, 'Prompt cannot be empty.').max(1500),
  planningState: travelPlanningStateSchema.optional(),
  travelTaste: travelTasteSchema.optional(),
  history: z
    .array(
      z.object({
        role: z.enum(['user', 'assistant']),
        text: z.string().max(800),
      }),
    )
    .max(12)
    .default([]),
  /** Optional explicit UI selector submission (Date Range Picker, Duration Selector, Interest Chips). */
  structuredSelection: z
    .object({
      travelDateMode: travelDateModeSchema.optional(),
      startDate: z.string().regex(ymdRegex).nullable().optional(),
      endDate: z.string().regex(ymdRegex).nullable().optional(),
      tripDuration: z.number().int().min(1).max(30).optional(),
      travelInterests: z.array(travelInterestSchema).optional(),
      budgetType: budgetTypeSchema.optional(),
      budgetCurrency: z.string().min(3).max(4).optional(),
    })
    .optional(),
});
export type AiChatRequest = z.infer<typeof aiChatRequestSchema>;

export const aiGeneratePlanRequestSchema = z.object({
  conversationId: z.string().trim().max(128).optional(),
  planningState: travelPlanningStateSchema,
  travelTaste: travelTasteSchema.optional(),
  prompt: z.string().trim().max(800).optional(),
});
export type AiGeneratePlanRequest = z.infer<typeof aiGeneratePlanRequestSchema>;

export const aiTransitSchema = z.object({
  mode: z.enum(['walk', 'drive', 'transit']).default('walk'),
  distanceM: z.number().int().min(0),
  durationMin: z.number().int().min(1),
});

export const aiRouteStopSchema = z.object({
  dayIndex: z.number().int().min(1).max(30).default(1),
  title: z.string().trim().min(1).max(120),
  category: z.string().trim().min(1).max(40).default('Landmark'),
  startTime: z.string().trim().min(3).max(20).default('09:30'),
  endTime: z.string().trim().min(3).max(20).default('11:00'),
  note: z.string().trim().max(600).default(''),
  address: z.string().trim().max(160).default(''),
  lat: z.number().min(-90).max(90).default(0),
  lng: z.number().min(-180).max(180).default(0),
  /** Internal LLM estimate in USD (major units, e.g. 18.50) converted via FX service to local & user currencies. */
  estimatedCostUsd: z.number().min(0).max(50000).default(0),
  /** Deterministic server-converted minor units in destinationCurrency (e.g. 277500 for JPY 2775.00). */
  estimatedCostMinor: z.number().int().min(0).max(1000000000).default(0),
  requiresAdvanceBooking: z.boolean().default(false),
  transitToNext: aiTransitSchema.optional(),
});
export type AiRouteStop = z.infer<typeof aiRouteStopSchema>;

export const budgetSummarySchema = z.object({
  userBudgetAmount: z.number().positive(),
  userBudgetCurrency: z.string().min(3).max(4),
  budgetType: budgetTypeSchema,
  groupSize: z.number().int().min(1),
  budgetInUSD: z.number().nonnegative(),
  destinationCurrency: z.string().min(3).max(4),
  estimatedTotalUsd: z.number().nonnegative(),
  estimatedTotalDestinationMinor: z.number().int().min(0),
  estimatedTotalUserCurrencyMinor: z.number().int().min(0),
  remainingUserCurrencyMinor: z.number().int(),
  exchangeRateProvider: z.string(),
  exchangeRateFetchedAt: z.string(),
  usdToDestinationRate: z.number().positive(),
  baseToUsdRate: z.number().positive(),
  isEstimate: z.literal(true).default(true),
});
export type BudgetSummary = z.infer<typeof budgetSummarySchema>;

export const aiRouteCardSchema = z.object({
  title: z.string().trim().min(2).max(140),
  city: z.string().trim().min(1).max(80),
  country: z.string().trim().max(60).default(''),
  countryCode: z.string().trim().max(4).default(''),
  travelDateMode: travelDateModeSchema,
  startDate: z.string().regex(ymdRegex).nullable().default(null),
  endDate: z.string().regex(ymdRegex).nullable().default(null),
  tripDuration: z.number().int().min(1).max(30),
  preferredTravelPeriod: z.string().max(80).nullable().default(null),
  days: z.number().int().min(1).max(30),
  currency: z.string().trim().min(3).max(4),
  totalEstimatedBudgetMinor: z.number().int().min(0).default(0),
  budgetSummary: budgetSummarySchema.optional(),
  weatherNotice: z.string().max(320).nullable().default(null),
  dateFlexibilityNote: z.string().max(320).nullable().default(null),
  highlights: z.array(z.string().trim().max(80)).max(6).default([]),
  stops: z.array(aiRouteStopSchema).min(1).max(90),
});
export type AiRouteCard = z.infer<typeof aiRouteCardSchema>;

/** Raw JSON schema expected back from Gemini / Groq during itinerary generation. */
export const llmItineraryOutputSchema = z.object({
  reply: z.string().trim().min(1).max(2400),
  suggestions: z.array(z.string().trim().max(120)).max(4).default([]),
  routeCard: z.object({
    title: z.string().trim().min(2).max(140),
    highlights: z.array(z.string().trim().max(80)).max(6).default([]),
    stops: z
      .array(
        z.object({
          dayIndex: z.number().int().min(1).max(30),
          title: z.string().trim().min(1).max(120),
          category: z.string().trim().min(1).max(40).default('Landmark'),
          startTime: z.string().trim().min(3).max(20).default('09:30'),
          endTime: z.string().trim().min(3).max(20).default('11:00'),
          note: z.string().trim().max(600).default(''),
          address: z.string().trim().max(160).default(''),
          lat: z.number().min(-90).max(90).default(0),
          lng: z.number().min(-180).max(180).default(0),
          estimatedCostUsd: z.number().min(0).max(50000).default(0),
          requiresAdvanceBooking: z.boolean().default(false),
        }),
      )
      .min(1)
      .max(90),
  }),
});
export type LlmItineraryOutput = z.infer<typeof llmItineraryOutputSchema>;

export const aiChatResponseSchema = z.object({
  reply: z.string().trim().min(1).max(2400),
  suggestions: z.array(z.string().trim().max(120)).max(4).default([]),
  planningState: travelPlanningStateSchema,
  uiAction: uiPromptActionSchema.default('NONE'),
  currencyOptions: z.array(z.string()).max(6).default([]),
  routeCard: aiRouteCardSchema.nullable().optional(),
});
export type AiChatResponse = z.infer<typeof aiChatResponseSchema>;

export interface AiProgressEvent {
  status: AiConversationStatus;
  message: string;
}

export interface AiTextProvider {
  readonly name: string;
  generateJson(
    systemPrompt: string,
    userPrompt: string,
    signal?: AbortSignal,
  ): Promise<string>;
}
