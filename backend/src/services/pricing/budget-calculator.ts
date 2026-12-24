import type {
  CurrencyExchangeService,
  ExchangeRateSnapshot,
} from '../currency/fxService.js';
import type {
  AiRouteStop,
  BudgetCategoryBreakdown,
  BudgetCategoryKey,
  BudgetStatus,
  BudgetSummary,
  BudgetType,
  TransportSegment,
} from '../ai/schemas.js';

export interface CalculateItineraryBudgetParams {
  stops: AiRouteStop[];
  transportSegments?: TransportSegment[];
  userBudgetAmount: number;
  budgetType: BudgetType;
  groupSize: number;
  adultsCount?: number | null;
  childrenCount?: number | null;
  budgetIncludesAccommodation?: boolean | null;
  budgetIncludesFlights?: boolean | null;
  pricingStatus: 'PENDING' | 'COMPLETE';
  snapshot: ExchangeRateSnapshot;
  fxService: CurrencyExchangeService;
  optimizationApplied?: boolean;
  optimizationNote?: string | null;
}

const SHARED_UNIT_REGEX =
  /\b(room|night|suite|villa|car|taxi|cab|van|vehicle|group|table|family\s+pass|bundle|boat|charter)\b/i;

const FREE_CHILD_REGEX = /\b(?:free|0|complimentary|no\s+charge)\b/i;

/**
 * Classifies an itinerary stop into one of the canonical Budget Breakdown categories.
 */
export function classifyStopBudgetCategory(category: string, title = ''): BudgetCategoryKey {
  const low = `${category} ${title}`.toLowerCase();
  if (
    /\b(hotel|hostel|ryokan|resort|stay|accommodation|airbnb|inn|lodging|check-?in)\b/.test(
      low,
    )
  ) {
    return 'ACCOMMODATION';
  }
  if (
    /\b(food|dining|restaurant|cafe|coffee|ramen|sushi|izakaya|hawker|street\s*food|breakfast|lunch|dinner|brunch|bakery|dessert|teahouse|bistro|eatery|noodle|bar|pub|food\s*court)\b/.test(
      low,
    )
  ) {
    return 'FOOD';
  }
  if (
    /\b(transport|transit|train|subway|metro|shinkansen|bus|ferry|airport|transfer|taxi|cable\s*car|funicular|tram)\b/.test(
      low,
    )
  ) {
    return 'TRANSPORTATION';
  }
  if (
    /\b(culture|landmark|attraction|museum|temple|shrine|palace|tower|park|garden|zoo|aquarium|castle|gallery|heritage|observatory|theme\s*park|adventure|sightseeing|monument|district|street\s*art|island|beach|relaxation|spa|onsen)\b/.test(
      low,
    )
  ) {
    return 'ATTRACTIONS';
  }
  return 'OTHERS';
}

/**
 * Computes activity duration in minutes from `HH:MM` startTime/endTime when not explicitly provided.
 */
export function computeStopDurationMin(
  startTime?: string | null,
  endTime?: string | null,
  explicitDurationMin?: number | null,
): number | null {
  if (
    typeof explicitDurationMin === 'number' &&
    Number.isFinite(explicitDurationMin) &&
    explicitDurationMin >= 10
  ) {
    return Math.round(explicitDurationMin);
  }
  if (!startTime || !endTime) return null;
  const s = /^(\d{1,2}):(\d{2})/.exec(startTime.trim());
  const e = /^(\d{1,2}):(\d{2})/.exec(endTime.trim());
  if (!s || !e) return null;
  const startMin = Number(s[1]) * 60 + Number(s[2]);
  let endMin = Number(e[1]) * 60 + Number(e[2]);
  if (endMin <= startMin) endMin += 24 * 60;
  const diff = endMin - startMin;
  if (diff < 10 || diff > 720) return null;
  return diff;
}

/**
 * Parses an explicit verified child price from `pricing.childPriceText` (e.g. "Child: From SGD 59",
 * "Children under 12: FREE", "Child: JPY 800-1200"). Returns null when no verified rate is present.
 */
export function parseVerifiedChildPrice(
  childPriceText: string | null | undefined,
  defaultCurrency: string | null | undefined,
): { min: number; max: number; currency: string | null } | null {
  if (!childPriceText || !childPriceText.trim()) return null;
  const text = childPriceText.trim();

  if (FREE_CHILD_REGEX.test(text) && !/\d+(?:[.,]\d+)?/.test(text.replace(/under\s+\d+|aged?\s+\d+(?:\s*[-–]\s*\d+)?/gi, ''))) {
    return { min: 0, max: 0, currency: defaultCurrency ?? null };
  }

  // Strip age phrases like "ages 4-12" or "under 6" so age numbers are never mistaken for prices
  const cleaned = text.replace(
    /\b(?:ages?|aged|under|below|years?\s*old)\s*\d+(?:\s*[-–to]+\s*\d+)?\b/gi,
    '',
  );

  const curMatch = /\b(USD|MYR|SGD|JPY|KRW|THB|EUR|GBP|AUD|NZD|CAD|CHF|CNY|HKD|TWD|IDR|VND|PHP|INR|AED|TRY)\b/i.exec(
    cleaned,
  );
  const currency = curMatch?.[1]?.toUpperCase() ?? defaultCurrency?.toUpperCase() ?? null;

  const rangeMatch = /(\d[\d,]*(?:\.\d{1,2})?)\s*[-–~]\s*(\d[\d,]*(?:\.\d{1,2})?)/.exec(
    cleaned,
  );
  if (rangeMatch) {
    const a = Number(rangeMatch[1]!.replace(/,/g, ''));
    const b = Number(rangeMatch[2]!.replace(/,/g, ''));
    if (Number.isFinite(a) && Number.isFinite(b) && a >= 0 && b >= a) {
      return { min: a, max: b, currency };
    }
  }

  const singleMatch = /(\d[\d,]*(?:\.\d{1,2})?)/.exec(cleaned);
  if (singleMatch) {
    const val = Number(singleMatch[1]!.replace(/,/g, ''));
    if (Number.isFinite(val) && val >= 0) {
      return { min: val, max: val, currency };
    }
  }

  return null;
}

/**
 * Converts an amount from any supported currency into `snapshot.baseCurrency` minor units
 * using the live ExchangeRateSnapshot + CurrencyExchangeService rates table (zero hardcoded FX).
 */
async function convertMajorToUserCurrencyMinor(params: {
  amountMajor: number;
  fromCurrency: string;
  snapshot: ExchangeRateSnapshot;
  fxService: CurrencyExchangeService;
  usdRatesCache: { rates: Record<string, number> | null };
}): Promise<number | null> {
  const { amountMajor, snapshot, fxService, usdRatesCache } = params;
  if (!Number.isFinite(amountMajor) || amountMajor < 0) return null;
  if (amountMajor === 0) return 0;

  const from = params.fromCurrency.trim().toUpperCase();
  const base = snapshot.baseCurrency.trim().toUpperCase();
  const dest = snapshot.destinationCurrency.trim().toUpperCase();

  if (from === base) {
    return Math.round(amountMajor * 100);
  }
  if (from === 'USD') {
    return fxService.convertUsdToBaseMinor(amountMajor, snapshot);
  }
  if (from === dest) {
    const usd = amountMajor / snapshot.usdToDestinationRate;
    return fxService.convertUsdToBaseMinor(usd, snapshot);
  }

  // Multi-currency conversion via live USD rates table
  if (!usdRatesCache.rates) {
    try {
      const { table } = await fxService.getUsdRates();
      usdRatesCache.rates = table.rates;
    } catch {
      usdRatesCache.rates = {};
    }
  }
  const usdToFrom = usdRatesCache.rates[from];
  if (typeof usdToFrom === 'number' && usdToFrom > 0) {
    const usd = amountMajor / usdToFrom;
    return fxService.convertUsdToBaseMinor(usd, snapshot);
  }

  return null;
}

/**
 * Deterministic backend itinerary expenditure & budget status calculator.
 *
 * Guarantees:
 * - Never uses the user's budget or hardcoded values as Estimated Expenditure.
 * - Supports min–max ranges (e.g. JPY 1,000–2,000) across the entire trip.
 * - Never treats unavailable/unverified prices as zero; flags `isPartialEstimate` and lists missing items.
 * - Accurately handles Per-Person vs. Shared-Group costs and Adult vs. Child travellers.
 * - Uses CurrencyExchangeService for all multi-currency conversions.
 */
export async function calculateItineraryBudget(
  params: CalculateItineraryBudgetParams,
): Promise<BudgetSummary> {
  const {
    stops,
    userBudgetAmount,
    budgetType,
    snapshot,
    fxService,
    pricingStatus,
  } = params;

  const safeGroupSize = Math.max(1, Math.round(params.groupSize || 1));
  const rawChildren = Math.max(0, Math.round(params.childrenCount ?? 0));
  const childrenCount = Math.min(rawChildren, Math.max(0, safeGroupSize - 1));
  const adultsCount =
    params.adultsCount !== null && params.adultsCount !== undefined
      ? Math.max(1, Math.min(safeGroupSize, Math.round(params.adultsCount)))
      : Math.max(1, safeGroupSize - childrenCount);

  const userBudgetMinor = Math.max(0, Math.round(userBudgetAmount * 100));
  const totalBudgetInBase =
    budgetType === 'PER_PERSON'
      ? userBudgetAmount * safeGroupSize
      : userBudgetAmount;
  const budgetInUSD = fxService.convertToUsd(totalBudgetInBase, snapshot);

  const usdRatesCache: { rates: Record<string, number> | null } = { rates: null };

  type BucketAcc = {
    key: BudgetCategoryKey;
    label: string;
    minMinor: number;
    maxMinor: number;
    itemCount: number;
    pricedItemCount: number;
    missingPriceCount: number;
    hasShared: boolean;
    notes: Set<string>;
  };

  const buckets: Record<BudgetCategoryKey, BucketAcc> = {
    ATTRACTIONS: {
      key: 'ATTRACTIONS',
      label: 'Attractions',
      minMinor: 0,
      maxMinor: 0,
      itemCount: 0,
      pricedItemCount: 0,
      missingPriceCount: 0,
      hasShared: false,
      notes: new Set(),
    },
    FOOD: {
      key: 'FOOD',
      label: 'Food & Beverages',
      minMinor: 0,
      maxMinor: 0,
      itemCount: 0,
      pricedItemCount: 0,
      missingPriceCount: 0,
      hasShared: false,
      notes: new Set(),
    },
    TRANSPORTATION: {
      key: 'TRANSPORTATION',
      label: 'Transportation',
      minMinor: 0,
      maxMinor: 0,
      itemCount: 0,
      pricedItemCount: 0,
      missingPriceCount: 0,
      hasShared: false,
      notes: new Set(),
    },
    ACCOMMODATION: {
      key: 'ACCOMMODATION',
      label: 'Accommodation',
      minMinor: 0,
      maxMinor: 0,
      itemCount: 0,
      pricedItemCount: 0,
      missingPriceCount: 0,
      hasShared: true,
      notes: new Set(),
    },
    OTHERS: {
      key: 'OTHERS',
      label: 'Others',
      minMinor: 0,
      maxMinor: 0,
      itemCount: 0,
      pricedItemCount: 0,
      missingPriceCount: 0,
      hasShared: false,
      notes: new Set(),
    },
  };

  const missingPriceItems: string[] = [];
  let hasPreliminaryEstimates = false;
  let usedConservativeAdultRateForChildren = false;

  /**
   * Scales a single-unit cost into the user's budget basis (PER_PERSON vs TOTAL_GROUP),
   * respecting SHARED_GROUP costs (never double-counting hotel rooms/shared taxis)
   * and Adult vs. Child rates.
   */
  const applyTravellerScaling = (
    adultMinMinor: number,
    adultMaxMinor: number,
    isSharedGroup: boolean,
    childMinMinor?: number | null,
    childMaxMinor?: number | null,
  ): { minMinor: number; maxMinor: number } => {
    if (isSharedGroup) {
      if (budgetType === 'PER_PERSON') {
        return {
          minMinor: Math.round(adultMinMinor / safeGroupSize),
          maxMinor: Math.round(adultMaxMinor / safeGroupSize),
        };
      }
      return { minMinor: adultMinMinor, maxMinor: adultMaxMinor };
    }

    // Per-person item
    if (budgetType === 'PER_PERSON') {
      return { minMinor: adultMinMinor, maxMinor: adultMaxMinor };
    }

    // TOTAL_GROUP budget: sum adults + children accurately
    if (childrenCount > 0) {
      if (
        childMinMinor !== null &&
        childMinMinor !== undefined &&
        childMaxMinor !== null &&
        childMaxMinor !== undefined
      ) {
        return {
          minMinor: adultMinMinor * adultsCount + childMinMinor * childrenCount,
          maxMinor: adultMaxMinor * adultsCount + childMaxMinor * childrenCount,
        };
      }
      if (adultMaxMinor > 0) {
        usedConservativeAdultRateForChildren = true;
      }
    }

    return {
      minMinor: adultMinMinor * safeGroupSize,
      maxMinor: adultMaxMinor * safeGroupSize,
    };
  };

  for (const stop of stops) {
    const catKey = classifyStopBudgetCategory(stop.category, stop.title);
    const bucket = buckets[catKey];
    bucket.itemCount++;

    const isSharedStop =
      catKey === 'ACCOMMODATION' ||
      stop.costScope === 'SHARED_GROUP' ||
      Boolean(stop.pricing?.unit && SHARED_UNIT_REGEX.test(stop.pricing.unit));
    if (isSharedStop) bucket.hasShared = true;

    const p = stop.pricing ?? null;

    // Case 1: Verified FREE admission -> deterministically 0 cost
    if (p && p.type === 'FREE' && p.verificationStatus === 'VERIFIED') {
      bucket.pricedItemCount++;
    } else if (
      p &&
      (p.type === 'FIXED' || p.type === 'FROM' || p.type === 'RANGE') &&
      (p.verificationStatus === 'VERIFIED' ||
        p.verificationStatus === 'DATE_DEPENDENT_ESTIMATE') &&
      p.minAmount !== null &&
      p.minAmount >= 0 &&
      p.currency
    ) {
      // Case 2: Verified or Date-Dependent real source pricing (single amount or range)
      const minMajor = p.minAmount;
      const maxMajor =
        p.maxAmount !== null && p.maxAmount >= minMajor ? p.maxAmount : minMajor;
      const minMinorRaw = await convertMajorToUserCurrencyMinor({
        amountMajor: minMajor,
        fromCurrency: p.currency,
        snapshot,
        fxService,
        usdRatesCache,
      });
      const maxMinorRaw = await convertMajorToUserCurrencyMinor({
        amountMajor: maxMajor,
        fromCurrency: p.currency,
        snapshot,
        fxService,
        usdRatesCache,
      });

      if (minMinorRaw !== null && maxMinorRaw !== null) {
        let childMinMinor: number | null = null;
        let childMaxMinor: number | null = null;
        if (childrenCount > 0 && p.childPriceText) {
          const parsedChild = parseVerifiedChildPrice(p.childPriceText, p.currency);
          if (parsedChild) {
            const childCur = parsedChild.currency ?? p.currency;
            childMinMinor = await convertMajorToUserCurrencyMinor({
              amountMajor: parsedChild.min,
              fromCurrency: childCur,
              snapshot,
              fxService,
              usdRatesCache,
            });
            childMaxMinor = await convertMajorToUserCurrencyMinor({
              amountMajor: parsedChild.max,
              fromCurrency: childCur,
              snapshot,
              fxService,
              usdRatesCache,
            });
          }
        }

        const scaled = applyTravellerScaling(
          minMinorRaw,
          maxMinorRaw,
          isSharedStop,
          childMinMinor,
          childMaxMinor,
        );
        bucket.minMinor += scaled.minMinor;
        bucket.maxMinor += scaled.maxMinor;
        bucket.pricedItemCount++;
      } else {
        bucket.missingPriceCount++;
        missingPriceItems.push(stop.title);
      }
    } else if (p && p.type === 'OPTIONAL') {
      // Case 3: Optional spending (e.g., open street market / shopping district with free entry)
      bucket.pricedItemCount++;
      bucket.notes.add('Includes free-entry venues with optional on-site spending.');
    } else if (
      p &&
      (p.type === 'UNKNOWN' ||
        p.verificationStatus === 'UNAVAILABLE' ||
        p.verificationStatus === 'TEMPORARILY_UNAVAILABLE')
    ) {
      // Case 4: Price unavailable — NEVER treat as zero cost!
      bucket.missingPriceCount++;
      missingPriceItems.push(stop.title);
    } else {
      // Case 5: Live pricing pending (`p == null`): use preliminary USD range ONLY if > 0
      // while explicitly marking the estimate as partial/pending live verification.
      const prelimMinUsd =
        stop.estimatedCostMinUsd !== null && stop.estimatedCostMinUsd !== undefined
          ? Math.max(0, stop.estimatedCostMinUsd)
          : Math.max(0, stop.estimatedCostUsd);
      const prelimMaxUsd =
        stop.estimatedCostMaxUsd !== null && stop.estimatedCostMaxUsd !== undefined
          ? Math.max(prelimMinUsd, stop.estimatedCostMaxUsd)
          : Math.max(prelimMinUsd, stop.estimatedCostUsd);

      if (prelimMaxUsd > 0) {
        hasPreliminaryEstimates = true;
        const minMinorRaw = fxService.convertUsdToBaseMinor(prelimMinUsd, snapshot);
        const maxMinorRaw = fxService.convertUsdToBaseMinor(prelimMaxUsd, snapshot);
        const scaled = applyTravellerScaling(
          minMinorRaw,
          maxMinorRaw,
          isSharedStop,
          null,
          null,
        );
        bucket.minMinor += scaled.minMinor;
        bucket.maxMinor += scaled.maxMinor;
        bucket.pricedItemCount++;
      } else if (pricingStatus === 'PENDING') {
        hasPreliminaryEstimates = true;
        bucket.missingPriceCount++;
        missingPriceItems.push(stop.title);
      } else {
        // pricingStatus COMPLETE with no verified pricing & $0 -> do not assume free!
        bucket.missingPriceCount++;
        missingPriceItems.push(stop.title);
      }
    }

    // Intra-city transportation is accounted strictly from actual route segments below
    // (never from unverified LLM `estimatedTransportCostUsd` guesses on walking legs).
  }

  // Build authoritative Transport Segments from explicit `params.transportSegments` or
  // consecutive per-day stops that have `transitToNext`.
  const inputSegments: TransportSegment[] =
    params.transportSegments && params.transportSegments.length > 0
      ? params.transportSegments
      : _deriveSegmentsFromStops(stops);

  const resolvedTransportSegments: TransportSegment[] = [];
  let allSegmentsAreWalk = inputSegments.length > 0;

  for (const seg of inputSegments) {
    const isWalk = seg.mode === 'walk' || seg.pricingStatus === 'FREE';
    if (!isWalk) {
      allSegmentsAreWalk = false;
    }

    buckets.TRANSPORTATION.itemCount++;

    if (isWalk) {
      buckets.TRANSPORTATION.pricedItemCount++;
      resolvedTransportSegments.push({
        ...seg,
        mode: 'walk',
        modeLabel: seg.modeLabel || 'Walk',
        estimatedCostMinUserMinor: 0,
        estimatedCostMaxUserMinor: 0,
        costScope: 'FREE',
        pricingStatus: 'FREE',
      });
      continue;
    }

    const hasValidFare =
      (seg.pricingStatus === 'VERIFIED' || seg.pricingStatus === 'ESTIMATED') &&
      typeof seg.estimatedCostMinUserMinor === 'number' &&
      Number.isFinite(seg.estimatedCostMinUserMinor) &&
      seg.estimatedCostMinUserMinor >= 0;

    if (hasValidFare) {
      const rawMin = Math.round(seg.estimatedCostMinUserMinor!);
      const rawMax =
        typeof seg.estimatedCostMaxUserMinor === 'number' &&
        Number.isFinite(seg.estimatedCostMaxUserMinor) &&
        seg.estimatedCostMaxUserMinor >= rawMin
          ? Math.round(seg.estimatedCostMaxUserMinor)
          : rawMin;

      const isSharedVehicle = seg.costScope === 'PER_VEHICLE' || seg.mode === 'drive';
      const scaled = applyTravellerScaling(
        rawMin,
        rawMax,
        isSharedVehicle,
        null,
        null,
      );

      buckets.TRANSPORTATION.pricedItemCount++;
      buckets.TRANSPORTATION.minMinor += scaled.minMinor;
      buckets.TRANSPORTATION.maxMinor += scaled.maxMinor;
      if (isSharedVehicle) {
        buckets.TRANSPORTATION.hasShared = true;
      }

      resolvedTransportSegments.push({
        ...seg,
        estimatedCostMinUserMinor: scaled.minMinor,
        estimatedCostMaxUserMinor: scaled.maxMinor,
        costScope: isSharedVehicle ? 'PER_VEHICLE' : 'PER_PERSON',
      });
    } else {
      // Paid transport mode without a verified fare -> NEVER fabricate or treat as free!
      buckets.TRANSPORTATION.missingPriceCount++;
      missingPriceItems.push(
        `${seg.fromTitle} → ${seg.toTitle} (${seg.modeLabel || seg.mode})`,
      );
      resolvedTransportSegments.push({
        ...seg,
        estimatedCostMinUserMinor: null,
        estimatedCostMaxUserMinor: null,
        costScope: seg.mode === 'drive' ? 'PER_VEHICLE' : 'PER_PERSON',
        pricingStatus: 'UNAVAILABLE',
      });
    }
  }

  // Assemble clean Category Breakdown (always include Attractions, Food, Transportation;
  // include Accommodation and Others only when applicable!)
  const orderedKeys: BudgetCategoryKey[] = [
    'ATTRACTIONS',
    'FOOD',
    'TRANSPORTATION',
    'ACCOMMODATION',
    'OTHERS',
  ];
  const categoryBreakdown: BudgetCategoryBreakdown[] = [];
  let totalMinUserMinor = 0;
  let totalMaxUserMinor = 0;

  for (const key of orderedKeys) {
    const b = buckets[key];
    const isCore =
      key === 'ATTRACTIONS' || key === 'FOOD' || key === 'TRANSPORTATION';
    const isApplicable =
      isCore ||
      b.itemCount > 0 ||
      b.maxMinor > 0 ||
      (key === 'ACCOMMODATION' && params.budgetIncludesAccommodation === true);
    if (!isApplicable) continue;

    totalMinUserMinor += b.minMinor;
    totalMaxUserMinor += b.maxMinor;

    const noteParts = Array.from(b.notes);
    if (key === 'TRANSPORTATION') {
      if (allSegmentsAreWalk && b.maxMinor === 0 && b.missingPriceCount === 0) {
        noteParts.push('All intra-city segments are walking (Free).');
      } else if (b.itemCount === 0 && b.maxMinor === 0) {
        noteParts.push('No intra-city transport segments required.');
      }
    }
    if (key === 'ACCOMMODATION' && b.itemCount === 0) {
      noteParts.push('Hotel rate not yet linked to a specific stay stop.');
    }
    if (b.missingPriceCount > 0) {
      noteParts.push(
        `${b.missingPriceCount} ${b.missingPriceCount === 1 ? 'item lacks' : 'items lack'} verified pricing.`,
      );
    }

    categoryBreakdown.push({
      key: b.key,
      label: b.label,
      minUserCurrencyMinor: b.minMinor,
      maxUserCurrencyMinor: b.maxMinor,
      itemCount: b.itemCount,
      pricedItemCount: b.pricedItemCount,
      missingPriceCount: b.missingPriceCount,
      isSharedCost: b.hasShared,
      note: noteParts.length > 0 ? noteParts.join(' ') : null,
    });
  }

  const missingPriceCount = missingPriceItems.length;
  const isPartialEstimate =
    pricingStatus === 'PENDING' ||
    missingPriceCount > 0 ||
    hasPreliminaryEstimates;

  // Remaining Budget = Total Budget - Estimated Expenditure
  // Conservative remaining uses max expenditure; optimistic remaining uses min expenditure.
  const remainingMinUserMinor = userBudgetMinor - totalMaxUserMinor;
  const remainingMaxUserMinor = userBudgetMinor - totalMinUserMinor;

  // Point estimate (used for legacy scalar fields) = midpoint of min & max
  const pointEstimatedUserMinor = Math.round(
    (totalMinUserMinor + totalMaxUserMinor) / 2,
  );
  const pointEstimatedUsd =
    Math.round((pointEstimatedUserMinor / 100) * snapshot.baseToUsdRate * 100) /
    100;
  const estimatedTotalDestMinor = fxService.convertUsdToDestinationMinor(
    pointEstimatedUsd,
    snapshot,
  );

  // Deterministic Budget Status classification
  let budgetStatus: BudgetStatus;
  let budgetStatusReason: string;

  if (userBudgetMinor > 0 && totalMinUserMinor > userBudgetMinor) {
    budgetStatus = 'OVER_BUDGET';
    budgetStatusReason =
      missingPriceCount > 0
        ? `Even the minimum priced items exceed your budget, and ${missingPriceCount} additional ${missingPriceCount === 1 ? 'activity lacks' : 'activities lack'} verified pricing.`
        : 'Estimated minimum expenditure exceeds your stated budget.';
  } else if (
    userBudgetMinor > 0 &&
    (totalMaxUserMinor > userBudgetMinor ||
      (isPartialEstimate && totalMaxUserMinor >= Math.round(userBudgetMinor * 0.9)))
  ) {
    budgetStatus = 'MAY_EXCEED_BUDGET';
    budgetStatusReason =
      totalMaxUserMinor > userBudgetMinor
        ? 'The lower range fits your budget, but higher ticket or dining options may exceed it.'
        : `Priced items already use over 90% of your budget and ${missingPriceCount} ${missingPriceCount === 1 ? 'activity is' : 'activities are'} still unpriced.`;
  } else if (isPartialEstimate) {
    budgetStatus = 'INCOMPLETE_ESTIMATE';
    budgetStatusReason =
      pricingStatus === 'PENDING'
        ? 'Live place prices are being verified; estimated totals will update automatically.'
        : `Partial estimate: ${missingPriceCount} ${missingPriceCount === 1 ? 'activity lacks' : 'activities lack'} verified pricing and ${missingPriceCount === 1 ? 'is' : 'are'} excluded from the total.`;
  } else {
    budgetStatus = 'WITHIN_BUDGET';
    budgetStatusReason =
      'All itinerary activities are accounted for and stay comfortably within your budget.';
  }

  // Clear, transparent Planning Assumptions
  const planningAssumptions: string[] = [];
  if (params.budgetIncludesAccommodation === true) {
    planningAssumptions.push(
      'Scope includes itinerary attractions, food, local transport, and accommodation.',
    );
  } else {
    planningAssumptions.push(
      'Estimated expenditure covers planned attractions, dining, and intra-city transport; accommodation, flights, and airport transfers are not included.',
    );
  }
  if (params.budgetIncludesFlights === false) {
    planningAssumptions.push('Flights are excluded as requested.');
  }
  if (budgetType === 'TOTAL_GROUP' && safeGroupSize > 1) {
    const comp =
      childrenCount > 0
        ? `${adultsCount} ${adultsCount === 1 ? 'adult' : 'adults'} + ${childrenCount} ${childrenCount === 1 ? 'child' : 'children'}`
        : `${safeGroupSize} travellers`;
    planningAssumptions.push(
      `Totals reflect the combined group (${comp}); shared group costs are counted once.`,
    );
  } else if (budgetType === 'PER_PERSON' && safeGroupSize > 1) {
    planningAssumptions.push(
      `Totals reflect per-person expenditure across ${safeGroupSize} travellers (shared costs divided per person).`,
    );
  }
  if (usedConservativeAdultRateForChildren) {
    planningAssumptions.push(
      'Where official child ticket discounts were not published, adult rates were applied conservatively.',
    );
  }
  if (pricingStatus === 'PENDING') {
    planningAssumptions.push(
      'Preliminary estimates shown while live DeepSeek price verification completes.',
    );
  } else if (missingPriceCount > 0) {
    planningAssumptions.push(
      `Partial estimate: excludes ${missingPriceCount} unpriced ${missingPriceCount === 1 ? 'stop' : 'stops'} (never counted as free).`,
    );
  }

  return {
    userBudgetAmount,
    userBudgetCurrency: snapshot.baseCurrency,
    budgetType,
    groupSize: safeGroupSize,
    adultsCount,
    childrenCount,
    budgetInUSD,
    destinationCurrency: snapshot.destinationCurrency,
    estimatedTotalUsd: pointEstimatedUsd,
    estimatedTotalDestinationMinor: estimatedTotalDestMinor,
    estimatedTotalUserCurrencyMinor: pointEstimatedUserMinor,
    estimatedMinUserCurrencyMinor: totalMinUserMinor,
    estimatedMaxUserCurrencyMinor: totalMaxUserMinor,
    remainingUserCurrencyMinor: userBudgetMinor - pointEstimatedUserMinor,
    remainingMinUserCurrencyMinor: remainingMinUserMinor,
    remainingMaxUserCurrencyMinor: remainingMaxUserMinor,
    budgetStatus,
    budgetStatusReason,
    isPartialEstimate,
    missingPriceCount,
    missingPriceItems: missingPriceItems.slice(0, 30),
    planningAssumptions: planningAssumptions.slice(0, 8),
    optimizationApplied: Boolean(params.optimizationApplied),
    optimizationNote: params.optimizationNote ?? null,
    categoryBreakdown,
    transportSegments: resolvedTransportSegments,
    exchangeRateProvider: snapshot.provider,
    exchangeRateFetchedAt: snapshot.fetchedAt,
    usdToDestinationRate: snapshot.usdToDestinationRate,
    baseToUsdRate: snapshot.baseToUsdRate,
    isEstimate: true,
  };
}

function _deriveSegmentsFromStops(stops: AiRouteStop[]): TransportSegment[] {
  const segments: TransportSegment[] = [];
  const byDay = new Map<number, number[]>();
  stops.forEach((s, idx) => {
    const list = byDay.get(s.dayIndex) ?? [];
    list.push(idx);
    byDay.set(s.dayIndex, list);
  });

  const sortedDays = Array.from(byDay.entries()).sort((a, b) => a[0] - b[0]);
  for (const [dayIndex, indices] of sortedDays) {
    for (let i = 0; i < indices.length - 1; i++) {
      const fromIdx = indices[i]!;
      const toIdx = indices[i + 1]!;
      const fromStop = stops[fromIdx]!;
      const toStop = stops[toIdx]!;
      const leg = fromStop.transitToNext;
      if (!leg) continue;

      const isWalk = leg.mode === 'walk';
      const defaultModeLabel =
        leg.mode === 'drive'
          ? 'Ride-hailing / Taxi'
          : leg.mode === 'transit'
            ? 'Public Transit'
            : 'Walk';
      const pricingStatus =
        leg.pricingStatus ?? (isWalk ? 'FREE' : 'UNAVAILABLE');
      const costScope =
        leg.costScope ??
        (isWalk ? 'FREE' : leg.mode === 'drive' ? 'PER_VEHICLE' : 'PER_PERSON');

      segments.push({
        dayIndex,
        fromIndex: fromIdx,
        toIndex: toIdx,
        fromTitle: fromStop.title,
        toTitle: toStop.title,
        mode: leg.mode,
        modeLabel: leg.modeLabel || defaultModeLabel,
        distanceM: leg.distanceM,
        durationMin: leg.durationMin,
        estimatedCostMinUserMinor: isWalk
          ? 0
          : (leg.estimatedCostMinUserMinor ?? null),
        estimatedCostMaxUserMinor: isWalk
          ? 0
          : (leg.estimatedCostMaxUserMinor ?? null),
        costScope,
        pricingStatus,
        reason: leg.reason ?? '',
        sourceMethod:
          leg.sourceMethod ??
          (isWalk
            ? 'Geoapify Routing (walk)'
            : `Geoapify Routing (${leg.mode}) · Live fare not verified`),
        sourceUrl: leg.sourceUrl ?? null,
        fxBasis: null,
      });
    }
  }
  return segments;
}
