import { z } from 'zod';
import { placePricingSchema } from '../pricing/pricing-schema.js';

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

export const travelTasteSchema = z.object({
  companions: z.array(z.string().max(40)).max(10).default([]),
  interests: z.array(z.string().max(40)).max(15).default([]),
  surprises: z.array(z.string().max(40)).max(10).default([]),
  avoidances: z.array(z.string().max(40)).max(10).default([]),
  specialNeeds: z.array(z.string().max(40)).max(10).default([]),
});
export type TravelTasteInput = z.infer<typeof travelTasteSchema>;

/**
 * Structured Travel Planning State persisted per conversation and UID.
 * Drives missing-information detection, validation, and cross-provider continuity.
 */
export const travelPlanningStateSchema = z.object({
  conversationId: z.string().max(128).default(''),
  userId: z.string().max(128).default(''),
  destination: z.string().max(120).nullable().default(null),
  destinationCity: z.string().max(80).nullable().optional().default(null),
  destinationCountry: z.string().max(80).nullable().optional().default(null),
  destinationPlaceId: z.string().max(128).nullable().optional().default(null),
  destinationLevel: z.enum(['COUNTRY', 'CITY', 'ATTRACTION']).nullable().optional().default(null),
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
  adultsCount: z.number().int().min(0).max(50).nullable().optional().default(null),
  childrenCount: z.number().int().min(0).max(50).nullable().optional().default(null),
  budgetAmount: z.number().positive().max(1000000000).nullable().default(null),
  budgetCurrency: z.string().min(3).max(4).nullable().default(null),
  budgetCurrencySource: budgetCurrencySourceSchema.default('UNSET'),
  budgetType: budgetTypeSchema.nullable().default(null),
  budgetIncludesAccommodation: z.boolean().nullable().optional().default(null),
  budgetIncludesFlights: z.boolean().nullable().optional().default(null),
  destinationCurrency: z.string().min(3).max(4).nullable().default(null),
  budgetInUSD: z.number().nonnegative().nullable().default(null),
  travelInterests: z.array(travelInterestSchema).max(5).default([]),
  additionalPreferences: z.array(z.string().max(60)).max(12).default([]),
  /** Trip-scoped user-confirmed preference overrides (never overwrites Profile TravelTaste). */
  tripPreferences: travelTasteSchema.nullable().optional().default(null),
  /** True once user explicitly confirms preferences for this trip (prevents re-injecting unchecked Profile items). */
  tripPreferencesConfirmed: z.boolean().optional().default(false),
  /** Cities already recommended in this conversation so "Show More" never repeats them. */
  recommendedDestinations: z.array(z.string().max(120)).max(30).default([]),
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

export const aiIntentTypeSchema = z.enum([
  'GENERAL_TRAVEL_INQUIRY',
  'ATTRACTION_RECOMMENDATION',
  'DESTINATION_RECOMMENDATION',
  'PERSONALIZED_RECOMMENDATION',
  'ITINERARY_GENERATION',
  'ITINERARY_MODIFICATION',
  'PLACE_PRICE_INQUIRY',
  'IMAGE_UNDERSTANDING',
  'TRAVEL_LINK_PARSING',
  'GENERAL_CONVERSATION',
  'CLARIFICATION_REQUIRED',
]);

export const aiResponseTypeSchema = z.enum([
  'TEXT_REPLY',
  'ATTRACTION_LIST',
  'DESTINATION_RECOMMENDATIONS',
  'TRAVEL_PREFERENCES_SETUP',
  'CLARIFICATION',
  'ITINERARY',
  'PLACE_PRICING',
  'IMAGE_ANALYSIS',
]);
export type AiResponseType = z.infer<typeof aiResponseTypeSchema>;

export const travelPreferencesStatusSchema = z.enum([
  'NOT_SET',
  'PARTIALLY_COMPLETED',
  'COMPLETED',
  'UNAVAILABLE',
]);

export const aiSourceLinkSchema = z.object({
  title: z.string().trim().min(1).max(160),
  url: z.string().url(),
  siteName: z.string().trim().max(80).nullable().optional().default(null),
});
export type AiSourceLink = z.infer<typeof aiSourceLinkSchema>;

export const attractionItemSchema = z.object({
  name: z.string().trim().min(1).max(120),
  location: z.string().trim().min(1).max(120),
  description: z.string().trim().min(6).max(320),
  category: z.string().trim().min(1).max(40).default('Attraction'),
  sourceUrl: z.string().url().nullable().optional().default(null),
  sourceName: z.string().trim().max(80).nullable().optional().default(null),
  verified: z.boolean().default(false),
});
export type AttractionItem = z.infer<typeof attractionItemSchema>;

export const placePricingCardSchema = z.object({
  placeName: z.string().trim().min(1).max(140),
  city: z.string().trim().max(80).default(''),
  country: z.string().trim().max(80).default(''),
  pricing: placePricingSchema,
});
export type PlacePricingCard = z.infer<typeof placePricingCardSchema>;

export const llmAttractionListSchema = z.object({
  reply: z.string().trim().min(1).max(1200),
  attractions: z
    .array(
      z.object({
        name: z.string().trim().min(1).max(120),
        location: z.string().trim().min(1).max(120),
        description: z.string().trim().min(6).max(320),
        category: z.string().trim().max(40).optional().default('Attraction'),
        sourceUrl: z.string().trim().nullable().optional().default(null),
        sourceName: z.string().trim().max(80).nullable().optional().default(null),
      }),
    )
    .min(2)
    .max(10),
  suggestions: z.array(z.string().trim().max(120)).max(3).default([]),
});
export type LlmAttractionListOutput = z.infer<typeof llmAttractionListSchema>;

export const llmDirectReplySchema = z.object({
  reply: z.string().trim().min(1).max(2400),
  suggestions: z.array(z.string().trim().max(120)).max(3).default([]),
  sources: z
    .array(
      z.object({
        title: z.string().trim().min(1).max(160),
        url: z.string().trim(),
      }),
    )
    .max(6)
    .optional()
    .default([]),
});
export type LlmDirectReplyOutput = z.infer<typeof llmDirectReplySchema>;

export const uiPromptActionSchema = z.enum([
  'NONE',
  'DATE_MODE_SELECTOR',
  'SPECIFIC_DATE_RANGE_PICKER',
  'FLEXIBLE_DURATION_SELECTOR',
  'GROUP_SIZE_SELECTOR',
  'TRAVEL_INTERESTS_SELECTOR',
  'BUDGET_TYPE_SELECTOR',
  'CURRENCY_CONFIRM_SELECTOR',
  'DESTINATION_RECOMMENDATIONS',
  'REFINE_PREFERENCES_SELECTOR',
  'TRAVEL_PREFERENCES_SETUP',
]);
export type UiPromptAction = z.infer<typeof uiPromptActionSchema>;

/** AI pre-selected suggestion metadata derived from Profile Travel Preferences (requires explicit user Confirm). */
export const aiPrefillHintSchema = z.object({
  source: z.enum(['PROFILE', 'AI_CONTEXT', 'NONE']).default('NONE'),
  reason: z.string().max(260).default(''),
  suggestedGroupSize: z.number().int().min(1).max(50).nullable().optional(),
  suggestedCompanionLabel: z.string().max(60).nullable().optional(),
  suggestedCompanionLabels: z.array(z.string().max(60)).max(6).default([]),
  suggestedInterests: z.array(travelInterestSchema).max(5).default([]),
  suggestedSurprises: z.array(z.string().max(60)).max(10).default([]),
  suggestedAvoidances: z.array(z.string().max(60)).max(10).default([]),
  suggestedSpecialNeeds: z.array(z.string().max(60)).max(10).default([]),
});
export type AiPrefillHint = z.infer<typeof aiPrefillHintSchema>;

/** Grounded destination recommendation card returned when the user is undecided or asks for city suggestions. */
export const destinationRecommendationSchema = z.object({
  city: z.string().trim().min(1).max(80),
  country: z.string().trim().min(1).max(80),
  countryCode: z.string().trim().max(4).default(''),
  destinationCurrency: z.string().trim().min(3).max(4).default('USD'),
  lat: z.number().min(-90).max(90).default(0),
  lng: z.number().min(-180).max(180).default(0),
  imageUrl: z.string().url().nullable().default(null),
  interestTags: z.array(travelInterestSchema).min(1).max(5),
  highlights: z.array(z.string().trim().min(2).max(100)).min(2).max(4),
  whyRecommended: z.string().trim().min(8).max(280),
  popularAttractions: z.array(z.string().trim().min(2).max(80)).min(2).max(4),
  bestTimeToVisit: z.string().trim().min(2).max(100),
  estimatedBudgetRange: z.string().trim().max(100).nullable().default(null),
});
export type DestinationRecommendation = z.infer<typeof destinationRecommendationSchema>;

/** Raw JSON schema expected back from Gemini / Groq for personalized destination recommendations. */
export const llmDestinationRecommendationsSchema = z.object({
  reply: z.string().trim().min(1).max(1200),
  destinations: z
    .array(
      z.object({
        city: z.string().trim().min(1).max(80),
        country: z.string().trim().min(1).max(80),
        interestTags: z.array(travelInterestSchema).min(1).max(5),
        highlights: z.array(z.string().trim().min(2).max(100)).min(2).max(4),
        whyRecommended: z.string().trim().min(8).max(280),
        popularAttractions: z.array(z.string().trim().min(2).max(80)).min(2).max(4),
        bestTimeToVisit: z.string().trim().min(2).max(100),
        estimatedBudgetRange: z.string().trim().max(100).nullable().optional().default(null),
      }),
    )
    .min(3)
    .max(5),
});
export type LlmDestinationRecommendationsOutput = z.infer<
  typeof llmDestinationRecommendationsSchema
>;

export const selectedDestinationPayloadSchema = z.object({
  city: z.string().trim().min(1).max(80),
  country: z.string().trim().min(1).max(80),
  countryCode: z.string().trim().max(4).optional(),
  placeId: z.string().trim().max(128).optional(),
  lat: z.number().min(-90).max(90).optional(),
  lng: z.number().min(-180).max(180).optional(),
  destinationCurrency: z.string().trim().min(3).max(4).optional(),
});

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
  /** Optional explicit UI selector submission (Date Picker, Group Size, Interests, Destination Cards). */
  structuredSelection: z
    .object({
      travelDateMode: travelDateModeSchema.optional(),
      startDate: z.string().regex(ymdRegex).nullable().optional(),
      endDate: z.string().regex(ymdRegex).nullable().optional(),
      tripDuration: z.number().int().min(1).max(30).optional(),
      groupSize: z.number().int().min(1).max(50).optional(),
      adults: z.number().int().min(0).max(50).optional(),
      children: z.number().int().min(0).max(50).optional(),
      companionLabel: z.string().trim().max(60).optional(),
      travelInterests: z.array(travelInterestSchema).optional(),
      tripPreferences: travelTasteSchema.optional(),
      tripPreferencesConfirmed: z.boolean().optional(),
      budgetType: budgetTypeSchema.optional(),
      budgetCurrency: z.string().min(3).max(4).optional(),
      selectedDestination: selectedDestinationPayloadSchema.optional(),
      destinationAction: z
        .enum([
          'RECOMMEND',
          'SHOW_MORE',
          'REFINE_PREFERENCES',
          'CONTINUE_WITHOUT_PREFERENCES',
        ])
        .optional(),
      ignorePreferences: z.boolean().optional(),
      originalRequestPrompt: z.string().trim().max(1500).optional(),
      regionPreference: z.string().trim().max(80).optional(),
    })
    .optional(),
  /** Optional summary of the currently generated itinerary in this conversation for post-generation follow-ups. */
  currentRouteCard: z
    .object({
      title: z.string().max(160),
      city: z.string().max(80),
      country: z.string().max(80).default(''),
      days: z.number().int().min(1).max(30),
      currency: z.string().max(4).default('USD'),
      stops: z
        .array(
          z.object({
            dayIndex: z.number().int().min(0).max(30),
            title: z.string().max(140),
            category: z.string().max(40).default('Landmark'),
            startTime: z.string().max(20).default('09:30'),
            endTime: z.string().max(20).default('11:00'),
            note: z.string().max(600).default(''),
            estimatedCostUsd: z.number().min(0).max(50000).default(0),
          }),
        )
        .max(180)
        .default([]),
    })
    .nullable()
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

export const transportPricingStatusSchema = z.enum([
  'FREE',
  'VERIFIED',
  'ESTIMATED',
  'UNAVAILABLE',
]);
export type TransportPricingStatus = z.infer<typeof transportPricingStatusSchema>;

export const transportCostScopeSchema = z.enum([
  'FREE',
  'PER_PERSON',
  'PER_VEHICLE',
]);
export type TransportCostScope = z.infer<typeof transportCostScopeSchema>;

export const transportSegmentSchema = z.object({
  dayIndex: z.number().int().min(1).max(30),
  fromIndex: z.number().int().min(0).default(0),
  toIndex: z.number().int().min(0).default(1),
  fromTitle: z.string().trim().min(1).max(140),
  toTitle: z.string().trim().min(1).max(140),
  mode: z.enum(['walk', 'drive', 'transit']).default('walk'),
  modeLabel: z.string().trim().max(50).default('Walk'),
  distanceM: z.number().int().min(0),
  durationMin: z.number().int().min(1),
  estimatedCostMinUserMinor: z.number().int().min(0).nullable().optional().default(null),
  estimatedCostMaxUserMinor: z.number().int().min(0).nullable().optional().default(null),
  costScope: transportCostScopeSchema.optional().default('FREE'),
  pricingStatus: transportPricingStatusSchema.optional().default('FREE'),
  reason: z.string().trim().max(260).optional().default(''),
  sourceMethod: z.string().trim().max(180).optional().default(''),
  sourceUrl: z.string().url().nullable().optional().default(null),
  fxBasis: z.string().trim().max(120).nullable().optional().default(null),
});
export type TransportSegment = z.infer<typeof transportSegmentSchema>;

export const aiTransitSchema = z.object({
  mode: z.enum(['walk', 'drive', 'transit']).default('walk'),
  modeLabel: z.string().trim().max(50).optional(),
  distanceM: z.number().int().min(0),
  durationMin: z.number().int().min(1),
  reason: z.string().trim().max(260).optional(),
  pricingStatus: transportPricingStatusSchema.optional(),
  estimatedCostMinUserMinor: z.number().int().min(0).nullable().optional(),
  estimatedCostMaxUserMinor: z.number().int().min(0).nullable().optional(),
  costScope: transportCostScopeSchema.optional(),
  sourceMethod: z.string().trim().max(180).optional(),
  sourceUrl: z.string().url().nullable().optional(),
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
  /** Optional minimum & maximum preliminary USD estimate range when exact pricing is pending. */
  estimatedCostMinUsd: z.number().min(0).max(50000).nullable().optional().default(null),
  estimatedCostMaxUsd: z.number().min(0).max(50000).nullable().optional().default(null),
  /** Estimated local transit cost in USD to reach the next stop (0 for walking). */
  estimatedTransportCostUsd: z.number().min(0).max(5000).optional().default(0),
  /** Whether stop cost applies per traveller or once for the shared group (e.g., hotel room, private taxi). */
  costScope: z.enum(['PER_PERSON', 'SHARED_GROUP']).optional().default('PER_PERSON'),
  /** Estimated activity duration in minutes. */
  durationMin: z.number().int().min(10).max(720).nullable().optional().default(null),
  /** Brief opening-hours or closed-day caveat when relevant. */
  openingHoursNote: z.string().trim().max(180).nullable().optional().default(null),
  /** Deterministic server-converted minor units in destinationCurrency (e.g. 277500 for JPY 2775.00). */
  estimatedCostMinor: z.number().int().min(0).max(1000000000).default(0),
  requiresAdvanceBooking: z.boolean().default(false),
  /** Verified real photograph URL of this specific place (null when unavailable -> UI placeholder). */
  imageUrl: z.string().url().nullable().optional().default(null),
  /** Real-time DeepSeek Search/Fetch verified place pricing with source attribution. */
  pricing: placePricingSchema.nullable().optional().default(null),
  transitToNext: aiTransitSchema.optional(),
});
export type AiRouteStop = z.infer<typeof aiRouteStopSchema>;

export const budgetStatusSchema = z.enum([
  'WITHIN_BUDGET',
  'MAY_EXCEED_BUDGET',
  'OVER_BUDGET',
  'INCOMPLETE_ESTIMATE',
]);
export type BudgetStatus = z.infer<typeof budgetStatusSchema>;

export const budgetCategoryKeySchema = z.enum([
  'ATTRACTIONS',
  'FOOD',
  'TRANSPORTATION',
  'ACCOMMODATION',
  'OTHERS',
]);
export type BudgetCategoryKey = z.infer<typeof budgetCategoryKeySchema>;

export const budgetCategoryBreakdownSchema = z.object({
  key: budgetCategoryKeySchema,
  label: z.string().max(60),
  minUserCurrencyMinor: z.number().int().min(0),
  maxUserCurrencyMinor: z.number().int().min(0),
  itemCount: z.number().int().min(0).default(0),
  pricedItemCount: z.number().int().min(0).default(0),
  missingPriceCount: z.number().int().min(0).default(0),
  isSharedCost: z.boolean().default(false),
  note: z.string().max(200).nullable().optional().default(null),
});
export type BudgetCategoryBreakdown = z.infer<typeof budgetCategoryBreakdownSchema>;

export const budgetSummarySchema = z.object({
  userBudgetAmount: z.number().positive(),
  userBudgetCurrency: z.string().min(3).max(4),
  budgetType: budgetTypeSchema,
  groupSize: z.number().int().min(1),
  adultsCount: z.number().int().min(0).optional().default(1),
  childrenCount: z.number().int().min(0).optional().default(0),
  budgetInUSD: z.number().nonnegative(),
  destinationCurrency: z.string().min(3).max(4),
  estimatedTotalUsd: z.number().nonnegative(),
  estimatedTotalDestinationMinor: z.number().int().min(0),
  estimatedTotalUserCurrencyMinor: z.number().int().min(0),
  estimatedMinUserCurrencyMinor: z.number().int().min(0).optional().default(0),
  estimatedMaxUserCurrencyMinor: z.number().int().min(0).optional().default(0),
  remainingUserCurrencyMinor: z.number().int(),
  remainingMinUserCurrencyMinor: z.number().int().optional().default(0),
  remainingMaxUserCurrencyMinor: z.number().int().optional().default(0),
  budgetStatus: budgetStatusSchema.optional().default('INCOMPLETE_ESTIMATE'),
  budgetStatusReason: z.string().max(320).optional().default(''),
  isPartialEstimate: z.boolean().optional().default(false),
  missingPriceCount: z.number().int().min(0).optional().default(0),
  missingPriceItems: z.array(z.string().max(120)).max(30).optional().default([]),
  planningAssumptions: z.array(z.string().max(240)).max(8).optional().default([]),
  optimizationApplied: z.boolean().optional().default(false),
  optimizationNote: z.string().max(400).nullable().optional().default(null),
  categoryBreakdown: z.array(budgetCategoryBreakdownSchema).max(6).optional().default([]),
  transportSegments: z.array(transportSegmentSchema).max(180).optional().default([]),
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
  pacingNote: z.string().max(400).nullable().optional().default(null),
  highlights: z.array(z.string().trim().max(80)).max(6).default([]),
  travelInterests: z.array(z.string().trim().max(40)).max(8).optional().default([]),
  travelPreferencesSummary: z.array(z.string().trim().max(80)).max(16).optional().default([]),
  confirmedExperiences: z.array(z.string().trim().max(60)).max(12).optional().default([]),
  confirmedAvoidances: z.array(z.string().trim().max(60)).max(10).optional().default([]),
  confirmedSpecialNeeds: z.array(z.string().trim().max(60)).max(10).optional().default([]),
  confirmedSurprises: z.array(z.string().trim().max(60)).max(10).optional().default([]),
  adultsCount: z.number().int().min(0).max(50).nullable().optional().default(null),
  childrenCount: z.number().int().min(0).max(50).nullable().optional().default(null),
  pricingStatus: z.enum(['PENDING', 'COMPLETE']).optional().default('COMPLETE'),
  stops: z.array(aiRouteStopSchema).min(1).max(180),
});
export type AiRouteCard = z.infer<typeof aiRouteCardSchema>;

/** Raw JSON schema expected back from Gemini / Groq during itinerary generation. */
export const llmItineraryOutputSchema = z.object({
  reply: z.string().trim().min(1).max(2400),
  suggestions: z.array(z.string().trim().max(120)).max(4).default([]),
  routeCard: z.object({
    title: z.string().trim().min(2).max(140),
    highlights: z.array(z.string().trim().max(80)).max(6).default([]),
    pacingNote: z.string().trim().max(400).nullable().optional().default(null),
    stops: z
      .array(
        z.object({
          dayIndex: z.number().int().min(1).max(30),
          title: z.string().trim().min(1).max(120),
          category: z.string().trim().min(1).max(40).default('Landmark'),
          startTime: z.string().trim().min(3).max(20).default('09:30'),
          endTime: z.string().trim().min(3).max(20).default('11:00'),
          durationMin: z.number().int().min(10).max(720).nullable().optional().default(null),
          note: z.string().trim().max(600).default(''),
          address: z.string().trim().max(160).default(''),
          lat: z.number().min(-90).max(90).default(0),
          lng: z.number().min(-180).max(180).default(0),
          estimatedCostUsd: z.number().min(0).max(50000).default(0),
          estimatedCostMinUsd: z.number().min(0).max(50000).nullable().optional().default(null),
          estimatedCostMaxUsd: z.number().min(0).max(50000).nullable().optional().default(null),
          estimatedTransportCostUsd: z.number().min(0).max(5000).optional().default(0),
          costScope: z.enum(['PER_PERSON', 'SHARED_GROUP']).optional().default('PER_PERSON'),
          openingHoursNote: z.string().trim().max(180).nullable().optional().default(null),
          requiresAdvanceBooking: z.boolean().default(false),
        }),
      )
      .min(1)
      .max(180),
  }),
});
export type LlmItineraryOutput = z.infer<typeof llmItineraryOutputSchema>;

/** Raw JSON schema for post-itinerary follow-up questions or proposed itinerary updates. */
export const llmFollowUpOutputSchema = z.object({
  mode: z.enum(['ANSWER', 'PROPOSE_ITINERARY_UPDATE']).default('ANSWER'),
  reply: z.string().trim().min(1).max(2400),
  suggestions: z.array(z.string().trim().max(120)).max(4).default([]),
  routeCard: llmItineraryOutputSchema.shape.routeCard.nullable().optional().default(null),
});
export type LlmFollowUpOutput = z.infer<typeof llmFollowUpOutputSchema>;

export const aiChatResponseSchema = z.object({
  reply: z.string().trim().min(1).max(2400),
  suggestions: z.array(z.string().trim().max(120)).max(4).default([]),
  planningState: travelPlanningStateSchema,
  uiAction: uiPromptActionSchema.default('NONE'),
  currencyOptions: z.array(z.string()).max(6).default([]),
  prefillHint: aiPrefillHintSchema.nullable().optional().default(null),
  destinationRecommendations: z
    .array(destinationRecommendationSchema)
    .max(5)
    .default([]),
  routeCard: aiRouteCardSchema.nullable().optional(),
  intent: aiIntentTypeSchema.optional(),
  responseType: aiResponseTypeSchema.optional(),
  preferencesStatus: travelPreferencesStatusSchema.optional(),
  attractions: z.array(attractionItemSchema).max(10).optional(),
  pricingCards: z.array(placePricingCardSchema).max(5).optional(),
  sources: z.array(aiSourceLinkSchema).max(8).optional(),
  pendingRequestPrompt: z.string().max(1500).nullable().optional(),
});
export type AiChatResponse = z.infer<typeof aiChatResponseSchema>;

export interface AiProgressEvent {
  status: AiConversationStatus;
  message: string;
}

export interface AiCallTelemetry {
  provider: string;
  model: string;
  timeToFirstTokenMs: number;
  generationTimeMs: number;
}

export interface AiPerformanceTelemetry {
  aiProvider: string;
  model: string;
  timeToFirstTokenMs: number | null;
  aiGenerationTimeMs: number;
  searchTimeMs: number;
  fetchTimeMs: number;
  cacheHits: number;
  totalResponseTimeMs: number;
}

export interface AiTextProvider {
  readonly name: string;
  generateJson(
    systemPrompt: string,
    userPrompt: string,
    signal?: AbortSignal,
  ): Promise<string>;
  generateJsonWithTelemetry?(
    systemPrompt: string,
    userPrompt: string,
    signal?: AbortSignal,
  ): Promise<{ text: string; telemetry: AiCallTelemetry }>;
}
