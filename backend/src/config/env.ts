
import 'dotenv/config';
import { z } from 'zod';

/**
 * Validates backend environment variables at startup.
 * API credentials remain optional to support local
 * development, testing and phased implementation.
 */

const optionalSecret = z
  .string()
  .trim()
  .optional()
  .transform((value) => value || undefined);

const booleanFlag = (defaultValue: boolean) =>
  z
    .string()
    .trim()
    .optional()
    .transform((value) => {
      if (value === undefined || value === '') return defaultValue;
      return value.toLowerCase() === 'true' || value === '1';
    });

const optionalPositiveInt = (defaultValue: number, max = 1_000_000) =>
  z
    .string()
    .trim()
    .optional()
    .transform((value) => {
      if (value === undefined || value === '') return defaultValue;
      const num = Number(value);
      if (!Number.isInteger(num) || num < 1 || num > max) {
        return defaultValue;
      }
      return num;
    });

const optionalPositiveNumber = (defaultValue: number, max = 10_000) =>
  z
    .string()
    .trim()
    .optional()
    .transform((value) => {
      if (value === undefined || value === '') return defaultValue;
      const num = Number(value);
      if (!Number.isFinite(num) || num <= 0 || num > max) {
        return defaultValue;
      }
      return num;
    });

const envSchema = z.object({
  // Server configuration
  PORT: z.coerce.number().int().min(1).max(65535).default(4000),

  NODE_ENV: z
    .enum(['development', 'test', 'production'])
    .default('development'),

  CORS_ORIGIN: z
    .string()
    .default('http://localhost:8080,http://localhost:3000'),

  // Phase 1 — Firebase Admin SDK
  FIREBASE_PROJECT_ID: optionalSecret,
  FIREBASE_CLIENT_EMAIL: optionalSecret,

  FIREBASE_PRIVATE_KEY: optionalSecret.transform(
    (value) => value?.replace(/^["']|["']$/g, '').replace(/\\n/g, '\n')
  ),

  // Phase 2 — AI & Geo APIs
  GEMINI_API_KEY: optionalSecret,
  GROQ_API_KEY: optionalSecret,
  GEOAPIFY_API_KEY: optionalSecret,

  // Phase 3 — Currency Exchange
  EXCHANGERATE_API_KEY: optionalSecret,

  // Phase 4 — Cloudinary
  CLOUDINARY_CLOUD_NAME: optionalSecret,
  CLOUDINARY_API_KEY: optionalSecret,
  CLOUDINARY_API_SECRET: optionalSecret,

  // Phase 5 — DeepSeek Official Search & Fetch API + Place Pricing Cache
  DEEPSEEK_API_KEY: optionalSecret,
  DEEPSEEK_BASE_URL: z
    .string()
    .trim()
    .url()
    .default('https://api.deepseek.com'),
  DEEPSEEK_SEARCH_ENABLED: booleanFlag(true),
  PRICE_CACHE_ENABLED: booleanFlag(true),
  PRICE_CACHE_TTL_HOURS: optionalPositiveInt(24, 720),
  PRICE_FREE_CACHE_TTL_HOURS: optionalPositiveInt(168, 2160),
  SEARCH_MAX_RESULTS: optionalPositiveInt(5, 20),
  SEARCH_MAX_CONCURRENCY: optionalPositiveInt(5, 10),
  SEARCH_TIMEOUT_MS: optionalPositiveInt(10000, 60000),
  FETCH_TIMEOUT_MS: optionalPositiveInt(4500, 30000),
  SEARCH_DAILY_LIMIT: optionalPositiveInt(2000, 100000),
  FETCH_DAILY_LIMIT: optionalPositiveInt(400, 50000),
  SEARCH_MAX_COST_USD: optionalPositiveNumber(2.0, 1000),
});

const parsed = envSchema.safeParse(process.env);

if (!parsed.success) {
  console.error(
    'Invalid environment configuration:',
    parsed.error.flatten().fieldErrors
  );

  throw new Error('Environment validation failed.');
}

export const env = {
  ...parsed.data,

  corsOrigins: parsed.data.CORS_ORIGIN
    .split(',')
    .map((origin) => origin.trim())
    .filter(Boolean),
};

// Validate AI service availability
if (!env.GEMINI_API_KEY && !env.GROQ_API_KEY) {
  console.warn(
    '[AI] No Gemini or Groq API key configured.'
  );
}

// Safe configuration diagnostics
// Never print actual API keys or private keys.
console.log('[Environment Configuration]', {
  PORT: env.PORT,
  NODE_ENV: env.NODE_ENV,

  FIREBASE_PROJECT_ID: env.FIREBASE_PROJECT_ID,

  FIREBASE_CLIENT_EMAIL:
    Boolean(env.FIREBASE_CLIENT_EMAIL),

  FIREBASE_PRIVATE_KEY:
    Boolean(
      env.FIREBASE_PRIVATE_KEY?.startsWith(
        '-----BEGIN PRIVATE KEY-----'
      )
    ),

  GEMINI_API_KEY: Boolean(env.GEMINI_API_KEY),
  GROQ_API_KEY: Boolean(env.GROQ_API_KEY),
  GEOAPIFY_API_KEY: Boolean(env.GEOAPIFY_API_KEY),
  EXCHANGERATE_API_KEY: Boolean(env.EXCHANGERATE_API_KEY),

  CLOUDINARY_CLOUD_NAME:
    Boolean(env.CLOUDINARY_CLOUD_NAME),

  CLOUDINARY_API_KEY:
    Boolean(env.CLOUDINARY_API_KEY),

  CLOUDINARY_API_SECRET:
    Boolean(env.CLOUDINARY_API_SECRET),

  DEEPSEEK_API_KEY: Boolean(env.DEEPSEEK_API_KEY),
  DEEPSEEK_SEARCH_ENABLED: env.DEEPSEEK_SEARCH_ENABLED,
  PRICE_CACHE_ENABLED: env.PRICE_CACHE_ENABLED,
  PRICE_CACHE_TTL_HOURS: env.PRICE_CACHE_TTL_HOURS,
  PRICE_FREE_CACHE_TTL_HOURS: env.PRICE_FREE_CACHE_TTL_HOURS,
  SEARCH_MAX_RESULTS: env.SEARCH_MAX_RESULTS,
  SEARCH_MAX_CONCURRENCY: env.SEARCH_MAX_CONCURRENCY,
  SEARCH_TIMEOUT_MS: env.SEARCH_TIMEOUT_MS,
  FETCH_TIMEOUT_MS: env.FETCH_TIMEOUT_MS,
  SEARCH_DAILY_LIMIT: env.SEARCH_DAILY_LIMIT,
  FETCH_DAILY_LIMIT: env.FETCH_DAILY_LIMIT,
  SEARCH_MAX_COST_USD: env.SEARCH_MAX_COST_USD,
});
