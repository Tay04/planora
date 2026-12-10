import { HOUR_MS, TtlLruCache } from '../../utils/ttlCache.js';
import type { CachedServiceResult, FetchLike } from './geoapify.js';

export interface HourlyWeatherPoint {
  time: string; // HH:mm
  tempC: number;
  rainProbability: number;
  weatherCode: number;
  condition: string;
}

export interface RainAlert {
  hasRainRisk: boolean;
  peakProbability: number;
  windowStart: string;
  windowEnd: string;
  summary: string;
  suggestion: string;
}

export interface WeatherForecastResult {
  date: string;
  lat: number;
  lng: number;
  minTempC: number;
  maxTempC: number;
  condition: string;
  rainAlert: RainAlert;
  hourly: HourlyWeatherPoint[];
}

interface OpenMeteoResponse {
  hourly?: {
    time?: string[];
    temperature_2m?: number[];
    precipitation_probability?: number[];
    weather_code?: number[];
  };
}

/**
 * Open-Meteo hourly forecast & rain alert service.
 * Free (10,000 calls/day), no API key required, 3-hour LRU cache keyed by rounded grid cell.
 */
export class OpenMeteoService {
  private readonly cache = new TtlLruCache<WeatherForecastResult>(3 * HOUR_MS, 500);

  constructor(private readonly fetchFn: FetchLike = fetch) {}

  async getForecast(params: {
    lat: number;
    lng: number;
    date?: string;
  }): Promise<CachedServiceResult<WeatherForecastResult>> {
    const targetDate = params.date ?? new Date().toISOString().slice(0, 10);
    const cacheKey = `wx:${params.lat.toFixed(2)},${params.lng.toFixed(2)}:${targetDate}`;

    const cached = this.cache.get(cacheKey);
    if (cached) {
      return { data: cached, provider: 'open-meteo', cached: true };
    }

    const url = new URL('https://api.open-meteo.com/v1/forecast');
    url.searchParams.set('latitude', params.lat.toFixed(4));
    url.searchParams.set('longitude', params.lng.toFixed(4));
    url.searchParams.set(
      'hourly',
      'temperature_2m,precipitation_probability,weather_code',
    );
    url.searchParams.set('timezone', 'auto');
    url.searchParams.set('forecast_days', '7');

    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), 8000);
    try {
      const response = await this.fetchFn(url.toString(), {
        signal: controller.signal,
        headers: { Accept: 'application/json' },
      });
      if (!response.ok) {
        throw new Error(`Open-Meteo returned HTTP ${response.status}`);
      }
      const json = (await response.json()) as OpenMeteoResponse;
      const times = json.hourly?.time ?? [];
      const temps = json.hourly?.temperature_2m ?? [];
      const rainProbs = json.hourly?.precipitation_probability ?? [];
      const codes = json.hourly?.weather_code ?? [];

      const points: HourlyWeatherPoint[] = [];
      for (let i = 0; i < times.length; i++) {
        const iso = times[i];
        if (!iso) continue;
        // Prefer exact requested date; if date is outside 7-day forecast window, fall back to day 0.
        if (iso.startsWith(targetDate)) {
          points.push({
            time: iso.slice(11, 16),
            tempC: Math.round((temps[i] ?? 26) * 10) / 10,
            rainProbability: Math.round(rainProbs[i] ?? 0),
            weatherCode: codes[i] ?? 0,
            condition: describeWmoCode(codes[i] ?? 0),
          });
        }
      }

      // If trip date is beyond Open-Meteo's 7-day live window, use the nearest 24h outlook.
      const effectivePoints =
        points.length > 0
          ? points
          : times.slice(0, 24).map((iso, i) => ({
              time: iso.slice(11, 16),
              tempC: Math.round((temps[i] ?? 26) * 10) / 10,
              rainProbability: Math.round(rainProbs[i] ?? 0),
              weatherCode: codes[i] ?? 0,
              condition: describeWmoCode(codes[i] ?? 0),
            }));

      const daytimePoints = effectivePoints.filter((p) => {
        const hour = Number(p.time.slice(0, 2));
        return hour >= 8 && hour <= 21;
      });
      const inspectPoints = daytimePoints.length > 0 ? daytimePoints : effectivePoints;

      const minTempC =
        inspectPoints.length > 0
          ? Math.min(...inspectPoints.map((p) => p.tempC))
          : 25;
      const maxTempC =
        inspectPoints.length > 0
          ? Math.max(...inspectPoints.map((p) => p.tempC))
          : 31;

      const rainyHours = inspectPoints.filter((p) => p.rainProbability >= 45);
      const peakProbability =
        inspectPoints.length > 0
          ? Math.max(...inspectPoints.map((p) => p.rainProbability))
          : 0;

      const hasRainRisk = rainyHours.length > 0;
      const windowStart = rainyHours[0]?.time ?? '14:00';
      const windowEnd = rainyHours[rainyHours.length - 1]?.time ?? '16:00';

      const dominantCode =
        rainyHours[0]?.weatherCode ??
        inspectPoints[Math.floor(inspectPoints.length / 2)]?.weatherCode ??
        0;

      const result: WeatherForecastResult = {
        date: targetDate,
        lat: params.lat,
        lng: params.lng,
        minTempC,
        maxTempC,
        condition: describeWmoCode(dominantCode),
        rainAlert: {
          hasRainRisk,
          peakProbability,
          windowStart,
          windowEnd,
          summary: hasRainRisk
            ? `${peakProbability}% rain likelihood between ${windowStart} and ${windowEnd}.`
            : `Low rain risk (${peakProbability}% peak). Clear window for outdoor stops.`,
          suggestion: hasRainRisk
            ? 'Consider shifting outdoor heritage walks earlier or swapping into an indoor museum or cafe.'
            : 'Comfortable conditions for walking routes and open-air landmarks.',
        },
        hourly: inspectPoints.slice(0, 14),
      };

      this.cache.set(cacheKey, result);
      return { data: result, provider: 'open-meteo', cached: false };
    } finally {
      clearTimeout(timeout);
    }
  }

  clearCache(): void {
    this.cache.clear();
  }
}

export function describeWmoCode(code: number): string {
  if (code === 0) return 'Clear Sky';
  if (code <= 2) return 'Partly Cloudy';
  if (code === 3) return 'Overcast';
  if (code === 45 || code === 48) return 'Misty';
  if (code >= 51 && code <= 57) return 'Light Drizzle';
  if (code >= 61 && code <= 65) return 'Rain Showers';
  if (code >= 80 && code <= 82) return 'Passing Showers';
  if (code >= 95) return 'Thunderstorm';
  return 'Mild Conditions';
}
