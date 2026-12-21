import { z } from 'zod';

/**
 * Unified Place-Based Pricing schema shared across DeepSeek Search/Fetch extraction,
 * Firestore Place Pricing Cache, Ask AI route cards, Trip Planning stops, and
 * Expense Module Planned Costs.
 */
export const placePricingTypeSchema = z.enum([
  'FREE',
  'FIXED',
  'FROM',
  'RANGE',
  'OPTIONAL',
  'UNKNOWN',
]);
export type PlacePricingType = z.infer<typeof placePricingTypeSchema>;

export const pricingVerificationStatusSchema = z.enum([
  'VERIFIED',
  'DATE_DEPENDENT_ESTIMATE',
  'UNAVAILABLE',
  'TEMPORARILY_UNAVAILABLE',
]);
export type PricingVerificationStatus = z.infer<
  typeof pricingVerificationStatusSchema
>;

export const pricingSourceTypeSchema = z.enum([
  'OFFICIAL',
  'TOURISM_BOARD',
  'BOOKING_PLATFORM',
  'TRAVEL_GUIDE',
  'UNKNOWN',
]);
export type PricingSourceType = z.infer<typeof pricingSourceTypeSchema>;

export const placePricingSchema = z.object({
  type: placePricingTypeSchema,
  minAmount: z.number().nonnegative().nullable().default(null),
  maxAmount: z.number().nonnegative().nullable().default(null),
  currency: z.string().trim().min(3).max(4).nullable().default(null),
  unit: z.string().trim().max(40).nullable().default(null),
  description: z.string().trim().min(1).max(240),
  childPriceText: z.string().trim().max(120).nullable().optional().default(null),
  sourceName: z.string().trim().max(100).nullable().default(null),
  sourceUrl: z.string().url().max(1500).nullable().default(null),
  sourceType: pricingSourceTypeSchema.optional().default('UNKNOWN'),
  checkedAt: z.string().trim().min(10).max(40),
  applicableDate: z
    .string()
    .regex(/^\d{4}-\d{2}-\d{2}$/)
    .nullable()
    .default(null),
  dateDependent: z.boolean().default(false),
  verificationStatus: pricingVerificationStatusSchema,
  evidenceText: z.string().trim().max(500).nullable().default(null),
});
export type PlacePricing = z.infer<typeof placePricingSchema>;

export const placePriceResearchItemSchema = z.object({
  placeId: z.string().trim().max(120).optional(),
  placeName: z.string().trim().min(1).max(160),
  city: z.string().trim().min(1).max(80),
  country: z.string().trim().max(80).default(''),
  category: z.string().trim().max(40).default('Landmark'),
  travelDate: z
    .string()
    .regex(/^\d{4}-\d{2}-\d{2}$/)
    .nullable()
    .optional(),
  ticketType: z.string().trim().max(40).optional().default('adult'),
  hasChildren: z.boolean().optional().default(false),
});
export type PlacePriceResearchItem = z.infer<
  typeof placePriceResearchItemSchema
>;

export const researchPricingRequestSchema = z.object({
  places: z.array(placePriceResearchItemSchema).min(1).max(40),
});
export type ResearchPricingRequest = z.infer<
  typeof researchPricingRequestSchema
>;

export function createUnavailablePricing(
  reason: 'UNAVAILABLE' | 'TEMPORARILY_UNAVAILABLE',
  checkedAt = new Date().toISOString(),
  applicableDate: string | null = null,
): PlacePricing {
  return {
    type: 'UNKNOWN',
    minAmount: null,
    maxAmount: null,
    currency: null,
    unit: null,
    description:
      reason === 'TEMPORARILY_UNAVAILABLE'
        ? 'Price temporarily unavailable'
        : 'Price unavailable',
    childPriceText: null,
    sourceName: null,
    sourceUrl: null,
    sourceType: 'UNKNOWN',
    checkedAt,
    applicableDate,
    dateDependent: false,
    verificationStatus: reason,
    evidenceText: null,
  };
}
