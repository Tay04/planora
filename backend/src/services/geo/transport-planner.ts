import type {
  GeoapifyService,
  RouteDirectionsResult,
  RouteLeg,
} from './geoapify.js';
import type {
  AiRouteStop,
  TransportCostScope,
  TransportPricingStatus,
  TransportSegment,
  TravelTasteInput,
} from '../ai/schemas.js';

export interface PlanItineraryTransportParams {
  stops: AiRouteStop[];
  geoapify: GeoapifyService;
  effectiveTaste?: TravelTasteInput;
  additionalPreferences?: string[];
  weatherNotice?: string | null;
  groupSize?: number;
  dailyBudgetPerPersonUsd?: number | null;
}

export interface PlanItineraryTransportResult {
  stops: AiRouteStop[];
  segments: TransportSegment[];
}

function hasPreferenceMatch(
  items: readonly string[] | undefined,
  pattern: RegExp,
): boolean {
  if (!items || items.length === 0) return false;
  return items.some((item) => pattern.test(item));
}

function isRainyWeather(weatherNotice?: string | null): boolean {
  if (!weatherNotice) return false;
  return /\b(?:rain|drizzle|shower|storm|thunderstorm|downpour|wet)\b/i.test(
    weatherNotice,
  );
}

function formatDistanceLabel(distanceM: number): string {
  if (distanceM >= 1000) {
    return `${(distanceM / 1000).toFixed(1)} km`;
  }
  return `${Math.round(distanceM)} m`;
}

/**
 * Evaluates actual route options (walk, drive, and transit when supported by Geoapify)
 * for every adjacent stop pair within each day.
 *
 * Strictly ties every segment's mode, travel time, distance, reason, cost scope,
 * and pricing verification status to real routing outputs:
 * - Walking segments ALWAYS cost 0 (FREE).
 * - Non-walking segments NEVER invent unverified fares (explicitly UNAVAILABLE
 *   unless a verified/official fare is attached).
 * - Respects Avoid Heavy Walking, Wheelchair Accessible, Stroller Friendly,
 *   rain forecasts, group size, and cumulative daily walking limits.
 */
export async function planItineraryTransport(
  params: PlanItineraryTransportParams,
): Promise<PlanItineraryTransportResult> {
  const updatedStops: AiRouteStop[] = params.stops.map((s) => ({
    ...s,
    transitToNext: undefined,
  }));

  const avoidHeavyWalking =
    hasPreferenceMatch(params.effectiveTaste?.avoidances, /heavy\s*walk|15k|walking/i) ||
    hasPreferenceMatch(params.additionalPreferences, /avoid.*walk|light\s*walk|minimal\s*walk/i);

  const wheelchairAccessible =
    hasPreferenceMatch(params.effectiveTaste?.specialNeeds, /wheelchair|step-?free/i) ||
    hasPreferenceMatch(params.additionalPreferences, /wheelchair/i);

  const strollerFriendly =
    hasPreferenceMatch(params.effectiveTaste?.specialNeeds, /stroller|pram/i) ||
    hasPreferenceMatch(params.additionalPreferences, /stroller/i);

  const mobilitySensitive = wheelchairAccessible || strollerFriendly;
  const rainy = isRainyWeather(params.weatherNotice);
  const groupSize = Math.max(1, params.groupSize ?? 1);
  const tightBudget =
    typeof params.dailyBudgetPerPersonUsd === 'number' &&
    params.dailyBudgetPerPersonUsd > 0 &&
    params.dailyBudgetPerPersonUsd < 35;

  // Group stop indices by dayIndex in itinerary order
  const byDay = new Map<number, number[]>();
  updatedStops.forEach((s, idx) => {
    const list = byDay.get(s.dayIndex) ?? [];
    list.push(idx);
    byDay.set(s.dayIndex, list);
  });

  const dayEntries = Array.from(byDay.entries()).sort((a, b) => a[0] - b[0]);

  const perDaySegments = await Promise.all(
    dayEntries.map(async ([dayIndex, indices]): Promise<TransportSegment[]> => {
      if (indices.length < 2) return [];
      const dayStops = indices.map((i) => updatedStops[i]!);
      const validCoords = dayStops.every((s) => s.lat !== 0 || s.lng !== 0);
      if (!validCoords) return [];

      const waypoints = dayStops.map((s) => ({
        lat: s.lat,
        lng: s.lng,
        title: s.title,
      }));

      // Step 1: Fetch real Geoapify walking route for the day
      const walkRes = await params.geoapify.getRouteDirections(waypoints, 'walk');
      const walkLegs = walkRes.data.legs;

      // Determine whether any leg on this day warrants evaluating motorized / transit options
      const walkMaxMin =
        avoidHeavyWalking || mobilitySensitive
          ? rainy
            ? 5
            : 8
          : rainy
            ? 7
            : 15;
      const walkMaxM =
        avoidHeavyWalking || mobilitySensitive
          ? rainy
            ? 400
            : 650
          : rainy
            ? 550
            : 1200;

      const needsMotorizedComparison = walkLegs.some(
        (leg) => leg.durationMin > walkMaxMin || leg.distanceM > walkMaxM,
      );

      let driveRes: RouteDirectionsResult | null = null;
      let transitRes: RouteDirectionsResult | null = null;

      if (needsMotorizedComparison) {
        const [d, t] = await Promise.all([
          params.geoapify
            .getRouteDirections(waypoints, 'drive')
            .then((r) => r.data)
            .catch(() => null),
          params.geoapify
            .getRouteDirections(waypoints, 'transit')
            .then((r) => r.data)
            .catch(() => null),
        ]);
        driveRes = d;
        // Only treat transit as real when Geoapify actually returned a non-fallback transit route
        transitRes = t && !t.fallbackUsed ? t : null;
      }

      let cumulativeWalkMin = 0;
      const segments: TransportSegment[] = [];

      for (let legIdx = 0; legIdx < walkLegs.length; legIdx++) {
        const fromStopIdx = indices[legIdx]!;
        const toStopIdx = indices[legIdx + 1]!;
        const fromStop = updatedStops[fromStopIdx]!;
        const toStop = updatedStops[toStopIdx]!;
        const walkLeg: RouteLeg = walkLegs[legIdx]!;
        const driveLeg: RouteLeg | undefined = driveRes?.legs[legIdx];
        const transitLeg: RouteLeg | undefined = transitRes?.legs[legIdx];

        const exceedsDailyWalkCap =
          (avoidHeavyWalking || mobilitySensitive) &&
          cumulativeWalkMin + walkLeg.durationMin > 30 &&
          walkLeg.durationMin > 4;

        const shouldWalk =
          walkLeg.durationMin <= walkMaxMin &&
          walkLeg.distanceM <= walkMaxM &&
          !exceedsDailyWalkCap;

        let chosenMode: 'walk' | 'drive' | 'transit' = 'walk';
        let modeLabel = 'Walk';
        let chosenLeg: RouteLeg = walkLeg;
        let pricingStatus: TransportPricingStatus = 'FREE';
        let costScope: TransportCostScope = 'FREE';
        let estimatedCostMinUserMinor: number | null = 0;
        let estimatedCostMaxUserMinor: number | null = 0;
        let reason = '';
        let sourceMethod = walkRes.data.fallbackUsed
          ? 'Distance estimate (walk)'
          : 'Geoapify Routing (walk)';

        if (shouldWalk) {
          cumulativeWalkMin += walkLeg.durationMin;
          const distLabel = formatDistanceLabel(walkLeg.distanceM);
          reason = `Short ${distLabel} walk (${walkLeg.durationMin} min) between nearby stops.`;
        } else {
          // Compare real public transit (only if Geoapify returned verified transit) vs ride-hailing/drive
          const canUseTransit =
            transitLeg !== undefined &&
            !mobilitySensitive &&
            !(rainy && transitLeg.durationMin > (driveLeg?.durationMin ?? 999) * 1.6) &&
            (groupSize <= 2 || tightBudget) &&
            (!driveLeg || transitLeg.durationMin <= driveLeg.durationMin * 1.9 + 6);

          if (canUseTransit && transitLeg) {
            chosenMode = 'transit';
            modeLabel = 'Public Transit';
            chosenLeg = transitLeg;
            pricingStatus = 'UNAVAILABLE';
            costScope = 'PER_PERSON';
            estimatedCostMinUserMinor = null;
            estimatedCostMaxUserMinor = null;
            sourceMethod = 'Geoapify Routing (transit) · Live fare not verified';
            const reasons: string[] = [
              `${formatDistanceLabel(walkLeg.distanceM)} (${walkLeg.durationMin} min on foot)`,
            ];
            if (avoidHeavyWalking) reasons.push('avoids heavy walking');
            if (rainy) reasons.push('rain expected');
            if (tightBudget) reasons.push('budget-friendly transit');
            reason = `Public transit (${transitLeg.durationMin} min) recommended instead of ${walkLeg.durationMin} min walk — ${reasons.join(', ')}.`;
          } else {
            chosenMode = 'drive';
            modeLabel = 'Ride-hailing / Taxi';
            chosenLeg = driveLeg ?? {
              ...walkLeg,
              mode: 'drive',
              durationMin: Math.max(3, Math.round(walkLeg.durationMin / 3.5)),
            };
            pricingStatus = 'UNAVAILABLE';
            costScope = 'PER_VEHICLE';
            estimatedCostMinUserMinor = null;
            estimatedCostMaxUserMinor = null;
            sourceMethod =
              driveRes && !driveRes.fallbackUsed
                ? 'Geoapify Routing (drive) · Live fare not verified'
                : 'Distance estimate (drive) · Live fare not verified';

            const factors: string[] = [];
            if (rainy) factors.push('rain expected');
            if (avoidHeavyWalking) factors.push('respects Avoid Heavy Walking');
            if (wheelchairAccessible) factors.push('step-free door-to-door access');
            if (strollerFriendly) factors.push('stroller-friendly transfer');
            if (groupSize >= 3) factors.push(`shared ride for ${groupSize} travellers`);
            if (factors.length === 0) {
              factors.push(
                `${formatDistanceLabel(walkLeg.distanceM)} is too far for a comfortable walk`,
              );
            }
            reason = `Ride-hailing/taxi (${chosenLeg.durationMin} min vs ${walkLeg.durationMin} min walk) — ${factors.join(', ')}.`;
          }
        }

        const segment: TransportSegment = {
          dayIndex,
          fromIndex: fromStopIdx,
          toIndex: toStopIdx,
          fromTitle: fromStop.title,
          toTitle: toStop.title,
          mode: chosenMode,
          modeLabel,
          distanceM: chosenLeg.distanceM,
          durationMin: chosenLeg.durationMin,
          estimatedCostMinUserMinor,
          estimatedCostMaxUserMinor,
          costScope,
          pricingStatus,
          reason,
          sourceMethod,
          sourceUrl: null,
          fxBasis: null,
        };
        segments.push(segment);

        updatedStops[fromStopIdx] = {
          ...fromStop,
          // Never preserve fabricated LLM transit guesses when real routing segments govern costs
          estimatedTransportCostUsd: 0,
          transitToNext: {
            mode: chosenMode,
            modeLabel,
            distanceM: chosenLeg.distanceM,
            durationMin: chosenLeg.durationMin,
            reason,
            pricingStatus,
            estimatedCostMinUserMinor,
            estimatedCostMaxUserMinor,
            costScope,
            sourceMethod,
            sourceUrl: null,
          },
        };
      }

      // Final stop of the day has no onward segment -> ensure zero fabricated onward transport cost
      const lastIdx = indices[indices.length - 1]!;
      if (updatedStops[lastIdx]) {
        updatedStops[lastIdx] = {
          ...updatedStops[lastIdx]!,
          estimatedTransportCostUsd: 0,
          transitToNext: undefined,
        };
      }

      return segments;
    }),
  );

  // Any single-stop day has no onward segment either -> zero fabricated transport cost
  for (const [, indices] of dayEntries) {
    if (indices.length === 1) {
      const idx = indices[0]!;
      updatedStops[idx] = {
        ...updatedStops[idx]!,
        estimatedTransportCostUsd: 0,
        transitToNext: undefined,
      };
    }
  }

  return {
    stops: updatedStops,
    segments: perDaySegments.flat(),
  };
}
