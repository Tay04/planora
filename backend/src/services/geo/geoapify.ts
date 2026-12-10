import { env } from '../../config/env.js';
import { HOUR_MS, TtlLruCache } from '../../utils/ttlCache.js';

export type TravelMode = 'walk' | 'drive' | 'transit';

export interface PlaceSearchResult {
  placeId: string;
  title: string;
  address: string;
  city: string;
  country: string;
  category: string;
  lat: number;
  lng: number;
}

export interface RouteWaypoint {
  lat: number;
  lng: number;
  title?: string;
}

export interface RouteLeg {
  fromIndex: number;
  toIndex: number;
  mode: TravelMode;
  distanceM: number;
  durationMin: number;
}

export interface RouteDirectionsResult {
  mode: TravelMode;
  totalDistanceM: number;
  totalDurationMin: number;
  legs: RouteLeg[];
  /** Ordered [lat, lng] polyline vertices ready for flutter_map PolylineLayer. */
  polyline: Array<[number, number]>;
  provider: string;
  fallbackUsed: boolean;
}

export interface CachedServiceResult<T> {
  data: T;
  provider: string;
  cached: boolean;
}

/**
 * Pluggable RoutingProvider interface so OpenRouteService or another adapter
 * can be swapped in post-Capstone without touching Express routes or Flutter UI.
 */
export interface RoutingProvider {
  getRouteDirections(
    waypoints: RouteWaypoint[],
    mode: TravelMode,
  ): Promise<CachedServiceResult<RouteDirectionsResult>>;
}

export interface GeoSearchParams {
  query: string;
  lat?: number;
  lng?: number;
  category?: string;
  limit?: number;
}

export type FetchLike = typeof fetch;

const EARTH_RADIUS_M = 6371000;

/** Computes great-circle distance between two WGS-84 points in meters. */
export function haversineDistanceMeters(
  lat1: number,
  lng1: number,
  lat2: number,
  lng2: number,
): number {
  const toRad = (deg: number) => (deg * Math.PI) / 180;
  const dLat = toRad(lat2 - lat1);
  const dLng = toRad(lng2 - lng1);
  const a =
    Math.sin(dLat / 2) ** 2 +
    Math.cos(toRad(lat1)) * Math.cos(toRad(lat2)) * Math.sin(dLng / 2) ** 2;
  return Math.round(2 * EARTH_RADIUS_M * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a)));
}

/**
 * Builds a deterministic Haversine route estimate whenever Geoapify is
 * unconfigured, rate-limited, or temporarily unreachable.
 */
export function buildHaversineFallbackRoute(
  waypoints: RouteWaypoint[],
  mode: TravelMode,
): RouteDirectionsResult {
  // Average urban speed in meters per minute (with 1.25x street-grid detour factor)
  const speedMetersPerMin =
    mode === 'drive' ? 420 : mode === 'transit' ? 300 : 78;

  const legs: RouteLeg[] = [];
  let totalDistanceM = 0;
  let totalDurationMin = 0;

  for (let i = 0; i < waypoints.length - 1; i++) {
    const a = waypoints[i]!;
    const b = waypoints[i + 1]!;
    const straightM = haversineDistanceMeters(a.lat, a.lng, b.lat, b.lng);
    const streetM = Math.max(50, Math.round(straightM * 1.25));
    const durationMin = Math.max(1, Math.round(streetM / speedMetersPerMin));
    legs.push({
      fromIndex: i,
      toIndex: i + 1,
      mode,
      distanceM: streetM,
      durationMin,
    });
    totalDistanceM += streetM;
    totalDurationMin += durationMin;
  }

  return {
    mode,
    totalDistanceM,
    totalDurationMin,
    legs,
    polyline: waypoints.map((w) => [w.lat, w.lng]),
    provider: 'haversine-fallback',
    fallbackUsed: true,
  };
}

interface GeoapifyAutocompleteFeature {
  properties?: {
    place_id?: string;
    name?: string;
    formatted?: string;
    address_line1?: string;
    address_line2?: string;
    city?: string;
    country?: string;
    category?: string;
    lat?: number;
    lon?: number;
  };
  geometry?: {
    coordinates?: [number, number];
  };
}

interface GeoapifyRoutingResponse {
  features?: Array<{
    properties?: {
      distance?: number;
      time?: number;
      legs?: Array<{ distance?: number; time?: number }>;
    };
    geometry?: {
      type?: string;
      coordinates?: unknown;
    };
  }>;
}

/**
 * Geoapify all-in-one Geo service (Place Autocomplete, Geocoding & Multi-Stop Routing)
 * with 24-hour LRU caching and automatic Haversine routing resilience.
 */
export class GeoapifyService implements RoutingProvider {
  private readonly placeCache = new TtlLruCache<PlaceSearchResult[]>(24 * HOUR_MS, 500);
  private readonly routeCache = new TtlLruCache<RouteDirectionsResult>(24 * HOUR_MS, 500);

  constructor(
    private readonly getApiKey: () => string | undefined = () => env.GEOAPIFY_API_KEY,
    private readonly fetchFn: FetchLike = fetch,
  ) {}

  async searchPlaces(
    params: GeoSearchParams,
  ): Promise<CachedServiceResult<PlaceSearchResult[]>> {
    const normalizedQuery = params.query.trim();
    const limit = Math.min(Math.max(params.limit ?? 6, 1), 15);
    const biasKey =
      params.lat !== undefined && params.lng !== undefined
        ? `${params.lat.toFixed(2)},${params.lng.toFixed(2)}`
        : 'global';
    const cacheKey = `places:${normalizedQuery.toLowerCase()}|${biasKey}|${params.category ?? ''}|${limit}`;

    const cached = this.placeCache.get(cacheKey);
    if (cached) {
      return { data: cached, provider: 'geoapify', cached: true };
    }

    const apiKey = this.getApiKey();
    if (!apiKey) {
      return { data: [], provider: 'geoapify-unconfigured', cached: false };
    }

    const url = new URL('https://api.geoapify.com/v1/geocode/autocomplete');
    url.searchParams.set('text', normalizedQuery);
    url.searchParams.set('limit', String(limit));
    url.searchParams.set('lang', 'en');
    url.searchParams.set('format', 'geojson');
    url.searchParams.set('apiKey', apiKey);
    if (params.lat !== undefined && params.lng !== undefined) {
      url.searchParams.set('bias', `proximity:${params.lng},${params.lat}`);
    }

    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), 8000);
    try {
      const response = await this.fetchFn(url.toString(), {
        signal: controller.signal,
        headers: { Accept: 'application/json' },
      });
      if (!response.ok) {
        throw new Error(`Geoapify autocomplete returned HTTP ${response.status}`);
      }
      const json = (await response.json()) as {
        features?: GeoapifyAutocompleteFeature[];
      };

      const results: PlaceSearchResult[] = (json.features ?? [])
        .map((feature, index): PlaceSearchResult | null => {
          const props = feature.properties ?? {};
          const coords = feature.geometry?.coordinates;
          const lat = props.lat ?? coords?.[1];
          const lng = props.lon ?? coords?.[0];
          if (typeof lat !== 'number' || typeof lng !== 'number') return null;

          const title =
            props.name?.trim() ||
            props.address_line1?.trim() ||
            props.formatted?.split(',')[0]?.trim() ||
            normalizedQuery;

          return {
            placeId: props.place_id ?? `geo-${index}-${lat.toFixed(4)}-${lng.toFixed(4)}`,
            title,
            address: props.formatted?.trim() || props.address_line2?.trim() || '',
            city: props.city?.trim() || '',
            country: props.country?.trim() || '',
            category: _humanizeGeoapifyCategory(props.category),
            lat,
            lng,
          };
        })
        .filter((item): item is PlaceSearchResult => item !== null);

      this.placeCache.set(cacheKey, results);
      return { data: results, provider: 'geoapify', cached: false };
    } finally {
      clearTimeout(timeout);
    }
  }

  async getRouteDirections(
    waypoints: RouteWaypoint[],
    mode: TravelMode,
  ): Promise<CachedServiceResult<RouteDirectionsResult>> {
    const coordKey = waypoints
      .map((w) => `${w.lat.toFixed(4)},${w.lng.toFixed(4)}`)
      .join('|');
    const cacheKey = `route:${mode}:${coordKey}`;

    const cached = this.routeCache.get(cacheKey);
    if (cached) {
      return { data: cached, provider: cached.provider, cached: true };
    }

    const apiKey = this.getApiKey();
    if (!apiKey) {
      const fallback = buildHaversineFallbackRoute(waypoints, mode);
      return { data: fallback, provider: fallback.provider, cached: false };
    }

    const geoMode = mode === 'drive' ? 'drive' : mode === 'transit' ? 'transit' : 'walk';
    const url = new URL('https://api.geoapify.com/v1/routing');
    url.searchParams.set(
      'waypoints',
      waypoints.map((w) => `${w.lat},${w.lng}`).join('|'),
    );
    url.searchParams.set('mode', geoMode);
    url.searchParams.set('apiKey', apiKey);

    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), 10000);
    try {
      const response = await this.fetchFn(url.toString(), {
        signal: controller.signal,
        headers: { Accept: 'application/json' },
      });
      if (!response.ok) {
        const fallback = buildHaversineFallbackRoute(waypoints, mode);
        return { data: fallback, provider: fallback.provider, cached: false };
      }

      const json = (await response.json()) as GeoapifyRoutingResponse;
      const feature = json.features?.[0];
      if (!feature) {
        const fallback = buildHaversineFallbackRoute(waypoints, mode);
        return { data: fallback, provider: fallback.provider, cached: false };
      }

      const rawLegs = feature.properties?.legs ?? [];
      const legs: RouteLeg[] =
        rawLegs.length > 0
          ? rawLegs.map((leg, i) => ({
              fromIndex: i,
              toIndex: i + 1,
              mode,
              distanceM: Math.round(leg.distance ?? 0),
              durationMin: Math.max(1, Math.round((leg.time ?? 60) / 60)),
            }))
          : buildHaversineFallbackRoute(waypoints, mode).legs;

      const polyline = _extractGeoJsonPolyline(feature.geometry, waypoints);
      const totalDistanceM = Math.round(
        feature.properties?.distance ??
          legs.reduce((sum, l) => sum + l.distanceM, 0),
      );
      const totalDurationMin = Math.max(
        1,
        Math.round(
          (feature.properties?.time ??
            legs.reduce((sum, l) => sum + l.durationMin * 60, 0)) / 60,
        ),
      );

      const result: RouteDirectionsResult = {
        mode,
        totalDistanceM,
        totalDurationMin,
        legs,
        polyline,
        provider: 'geoapify',
        fallbackUsed: false,
      };
      this.routeCache.set(cacheKey, result);
      return { data: result, provider: 'geoapify', cached: false };
    } catch {
      const fallback = buildHaversineFallbackRoute(waypoints, mode);
      return { data: fallback, provider: fallback.provider, cached: false };
    } finally {
      clearTimeout(timeout);
    }
  }

  clearCache(): void {
    this.placeCache.clear();
    this.routeCache.clear();
  }
}

function _humanizeGeoapifyCategory(raw?: string): string {
  if (!raw) return 'Landmark';
  const lower = raw.toLowerCase();
  if (lower.includes('catering') || lower.includes('restaurant') || lower.includes('cafe')) {
    return 'Dining';
  }
  if (lower.includes('museum') || lower.includes('heritage') || lower.includes('religion')) {
    return 'Heritage';
  }
  if (lower.includes('park') || lower.includes('natural') || lower.includes('garden')) {
    return 'Nature';
  }
  if (lower.includes('accommodation') || lower.includes('hotel')) {
    return 'Stay';
  }
  if (lower.includes('commercial') || lower.includes('shop') || lower.includes('mall')) {
    return 'Shopping';
  }
  return 'Landmark';
}

function _extractGeoJsonPolyline(
  geometry: { type?: string; coordinates?: unknown } | undefined,
  fallbackWaypoints: RouteWaypoint[],
): Array<[number, number]> {
  const vertices: Array<[number, number]> = [];
  if (!geometry || !Array.isArray(geometry.coordinates)) {
    return fallbackWaypoints.map((w) => [w.lat, w.lng]);
  }

  if (geometry.type === 'LineString') {
    for (const pair of geometry.coordinates) {
      if (Array.isArray(pair) && pair.length >= 2) {
        const lng = Number(pair[0]);
        const lat = Number(pair[1]);
        if (Number.isFinite(lat) && Number.isFinite(lng)) {
          vertices.push([lat, lng]);
        }
      }
    }
  } else if (geometry.type === 'MultiLineString') {
    for (const segment of geometry.coordinates) {
      if (!Array.isArray(segment)) continue;
      for (const pair of segment) {
        if (Array.isArray(pair) && pair.length >= 2) {
          const lng = Number(pair[0]);
          const lat = Number(pair[1]);
          if (Number.isFinite(lat) && Number.isFinite(lng)) {
            vertices.push([lat, lng]);
          }
        }
      }
    }
  }

  if (vertices.length < 2) {
    return fallbackWaypoints.map((w) => [w.lat, w.lng]);
  }

  // Downsample very dense polylines (> 180 pts) to keep mobile & web payloads light.
  if (vertices.length <= 180) return vertices;
  const step = Math.ceil(vertices.length / 180);
  const sampled: Array<[number, number]> = [];
  for (let i = 0; i < vertices.length; i += step) {
    sampled.push(vertices[i]!);
  }
  const last = vertices[vertices.length - 1]!;
  if (sampled[sampled.length - 1] !== last) {
    sampled.push(last);
  }
  return sampled;
}
