import { env } from '../../config/env.js';
import { getAdminFirestore } from '../../config/firebaseAdmin.js';
import type { TravelTasteInput } from './schemas.js';

export type TravelPreferencesStatus =
  | 'NOT_SET'
  | 'PARTIALLY_COMPLETED'
  | 'COMPLETED'
  | 'UNAVAILABLE';

export interface ResolvedUserPreferences {
  status: TravelPreferencesStatus;
  source: 'FIRESTORE' | 'CLIENT_FALLBACK' | 'NONE';
  travelTaste: TravelTasteInput;
  completedDimensions: string[];
  missingDimensions: string[];
  errorMessage?: string;
}

/**
 * Injectable loader for reading a user's raw `travelTaste` map from Firestore
 * (`users/{uid}.travelTaste`). Returning `null` means the user doc or field
 * does not exist yet; throwing indicates a transient Firestore read failure.
 */
export type UserPreferencesLoader = (
  userId: string,
) => Promise<Partial<TravelTasteInput> | null>;

const EMPTY_TASTE: TravelTasteInput = {
  companions: [],
  interests: [],
  surprises: [],
  avoidances: [],
  specialNeeds: [],
};

function sanitizeStringList(raw: unknown): string[] {
  if (!Array.isArray(raw)) return [];
  const seen = new Set<string>();
  const out: string[] = [];
  for (const item of raw) {
    if (typeof item !== 'string') continue;
    const trimmed = item.trim();
    if (!trimmed) continue;
    // Reject obvious placeholder tokens so empty defaults are never treated as real preferences
    const lower = trimmed.toLowerCase();
    if (
      lower === 'none' ||
      lower === 'n/a' ||
      lower === 'unset' ||
      lower === 'default' ||
      lower === 'null'
    ) {
      continue;
    }
    if (!seen.has(lower)) {
      seen.add(lower);
      out.push(trimmed);
    }
  }
  return out;
}

export function normalizeTravelTaste(
  raw?: Partial<TravelTasteInput> | Record<string, unknown> | null,
): TravelTasteInput {
  if (!raw || typeof raw !== 'object') {
    return {
      companions: [],
      interests: [],
      surprises: [],
      avoidances: [],
      specialNeeds: [],
    };
  }
  const obj = raw as Record<string, unknown>;
  return {
    companions: sanitizeStringList(obj.companions),
    interests: sanitizeStringList(obj.interests),
    surprises: sanitizeStringList(obj.surprises),
    avoidances: sanitizeStringList(obj.avoidances),
    specialNeeds: sanitizeStringList(obj.specialNeeds),
  };
}

/**
 * Strictly classifies a normalized TravelTaste object into NOT_SET,
 * PARTIALLY_COMPLETED, or COMPLETED without ever treating empty arrays or
 * empty objects as configured preferences.
 */
export function evaluateTravelTasteCompleteness(taste: TravelTasteInput): {
  status: Exclude<TravelPreferencesStatus, 'UNAVAILABLE'>;
  completedDimensions: string[];
  missingDimensions: string[];
} {
  const dimensions: Array<[string, string[]]> = [
    ['companions', taste.companions],
    ['interests', taste.interests],
    ['surprises', taste.surprises],
    ['avoidances', taste.avoidances],
    ['specialNeeds', taste.specialNeeds],
  ];

  const completedDimensions = dimensions
    .filter(([, list]) => list.length > 0)
    .map(([name]) => name);
  const missingDimensions = dimensions
    .filter(([, list]) => list.length === 0)
    .map(([name]) => name);

  if (completedDimensions.length === 0) {
    return {
      status: 'NOT_SET',
      completedDimensions,
      missingDimensions,
    };
  }

  // Core profile preferences are completed when the user has chosen both
  // travel companions and interests, or has filled at least 2 preference dimensions.
  const hasCore =
    taste.companions.length > 0 && taste.interests.length > 0;
  if (hasCore || completedDimensions.length >= 2) {
    return {
      status: 'COMPLETED',
      completedDimensions,
      missingDimensions,
    };
  }

  return {
    status: 'PARTIALLY_COMPLETED',
    completedDimensions,
    missingDimensions,
  };
}

export function hasAnyTravelTaste(taste?: TravelTasteInput | null): boolean {
  if (!taste) return false;
  return (
    taste.companions.length > 0 ||
    taste.interests.length > 0 ||
    taste.surprises.length > 0 ||
    taste.avoidances.length > 0 ||
    taste.specialNeeds.length > 0
  );
}

/**
 * Reads and validates a user's actual Travel Preferences from Firebase Firestore
 * (`users/{uid}.travelTaste`) with strict distinction between NOT_SET,
 * PARTIALLY_COMPLETED, COMPLETED, and UNAVAILABLE.
 */
export class UserPreferencesService {
  private readonly loader?: UserPreferencesLoader;

  constructor(options: { loader?: UserPreferencesLoader } = {}) {
    this.loader = options.loader;
  }

  async resolveForUser(params: {
    userId?: string;
    clientTravelTaste?: Partial<TravelTasteInput> | null;
  }): Promise<ResolvedUserPreferences> {
    const uid = params.userId?.trim() ?? '';

    // 1. Injected loader (tests / custom adapters) always runs authoritatively.
    if (this.loader && uid) {
      try {
        const raw = await this.loader(uid);
        const normalized = normalizeTravelTaste(raw);
        const evalResult = evaluateTravelTasteCompleteness(normalized);
        return {
          status: evalResult.status,
          source: 'FIRESTORE',
          travelTaste: normalized,
          completedDimensions: evalResult.completedDimensions,
          missingDimensions: evalResult.missingDimensions,
        };
      } catch (err) {
        return {
          status: 'UNAVAILABLE',
          source: 'FIRESTORE',
          travelTaste: { ...EMPTY_TASTE },
          completedDimensions: [],
          missingDimensions: [
            'companions',
            'interests',
            'surprises',
            'avoidances',
            'specialNeeds',
          ],
          errorMessage:
            err instanceof Error
              ? err.message
              : 'Could not read travel preferences from Firestore.',
        };
      }
    }

    // 2. Live Firebase Admin Firestore lookup (`users/{uid}.travelTaste`).
    // Skipped in `NODE_ENV === 'test'` unless an explicit loader is injected,
    // so unit tests never leak network calls to production Firestore.
    const adminDb =
      uid && env.NODE_ENV !== 'test' ? getAdminFirestore() : null;
    if (adminDb && uid) {
      try {
        const snap = await adminDb.collection('users').doc(uid).get();
        const docData = snap.exists
          ? (snap.data() as Record<string, unknown> | undefined)
          : undefined;
        const rawTaste = docData?.travelTaste as
          | Record<string, unknown>
          | undefined;
        const normalized = normalizeTravelTaste(rawTaste);
        const evalResult = evaluateTravelTasteCompleteness(normalized);
        return {
          status: evalResult.status,
          source: 'FIRESTORE',
          travelTaste: normalized,
          completedDimensions: evalResult.completedDimensions,
          missingDimensions: evalResult.missingDimensions,
        };
      } catch (err) {
        console.error(
          `[Planora Preferences] Failed to read users/${uid} from Firestore:`,
          err instanceof Error ? err.message : String(err),
        );
        return {
          status: 'UNAVAILABLE',
          source: 'FIRESTORE',
          travelTaste: { ...EMPTY_TASTE },
          completedDimensions: [],
          missingDimensions: [
            'companions',
            'interests',
            'surprises',
            'avoidances',
            'specialNeeds',
          ],
          errorMessage:
            err instanceof Error
              ? err.message
              : 'Could not load your saved travel preferences right now.',
        };
      }
    }

    // 3. When Firestore Admin SDK is not initialized (e.g. local dev / unit tests
    // without a Firestore mock), validate the client-provided travelTaste using
    // the exact same strict non-empty completeness rules (never default-filling).
    const normalizedClient = normalizeTravelTaste(params.clientTravelTaste);
    const evalResult = evaluateTravelTasteCompleteness(normalizedClient);
    return {
      status: evalResult.status,
      source: params.clientTravelTaste ? 'CLIENT_FALLBACK' : 'NONE',
      travelTaste: normalizedClient,
      completedDimensions: evalResult.completedDimensions,
      missingDimensions: evalResult.missingDimensions,
    };
  }
}

export const TRAVEL_PREFERENCES_SETUP_PROMPT_MESSAGE =
  "I noticed you haven't set your travel preferences yet. Let's personalize your recommendations based on what you enjoy!";
