import { env } from '../../config/env.js';
import { AppError } from '../../middleware/errorHandler.js';
import { HOUR_MS, TtlLruCache } from '../../utils/ttlCache.js';
import type { FetchLike } from '../geo/geoapify.js';

export interface CurrencyMetadata {
  code: string;
  name: string;
  symbol: string;
  zeroDecimal?: boolean;
}

export interface ExchangeRateSnapshot {
  baseCurrency: string;
  destinationCurrency: string;
  /** How many USD equal 1 unit of baseCurrency (e.g. 1 MYR -> 0.225 USD). */
  baseToUsdRate: number;
  /** How many destinationCurrency units equal 1 USD (e.g. 1 USD -> 150.0 JPY). */
  usdToDestinationRate: number;
  /** How many baseCurrency units equal 1 USD (e.g. 1 USD -> 4.44 MYR). */
  usdToBaseRate: number;
  provider: string;
  cached: boolean;
  fetchedAt: string;
}

export interface DestinationLookup {
  city: string;
  country: string;
  countryCode: string;
  currency: string;
  currencyName: string;
}

export const SUPPORTED_CURRENCIES: Record<string, CurrencyMetadata> = {
  USD: { code: 'USD', name: 'US Dollar', symbol: 'US$' },
  MYR: { code: 'MYR', name: 'Malaysian Ringgit', symbol: 'RM' },
  SGD: { code: 'SGD', name: 'Singapore Dollar', symbol: 'S$' },
  JPY: { code: 'JPY', name: 'Japanese Yen', symbol: '¥', zeroDecimal: true },
  KRW: { code: 'KRW', name: 'South Korean Won', symbol: '₩', zeroDecimal: true },
  THB: { code: 'THB', name: 'Thai Baht', symbol: '฿' },
  EUR: { code: 'EUR', name: 'Euro', symbol: '€' },
  GBP: { code: 'GBP', name: 'British Pound', symbol: '£' },
  AUD: { code: 'AUD', name: 'Australian Dollar', symbol: 'A$' },
  NZD: { code: 'NZD', name: 'New Zealand Dollar', symbol: 'NZ$' },
  CAD: { code: 'CAD', name: 'Canadian Dollar', symbol: 'C$' },
  CHF: { code: 'CHF', name: 'Swiss Franc', symbol: 'CHF ' },
  CNY: { code: 'CNY', name: 'Chinese Yuan', symbol: 'CN¥' },
  HKD: { code: 'HKD', name: 'Hong Kong Dollar', symbol: 'HK$' },
  TWD: { code: 'TWD', name: 'New Taiwan Dollar', symbol: 'NT$' },
  IDR: { code: 'IDR', name: 'Indonesian Rupiah', symbol: 'Rp', zeroDecimal: true },
  VND: { code: 'VND', name: 'Vietnamese Dong', symbol: '₫', zeroDecimal: true },
  PHP: { code: 'PHP', name: 'Philippine Peso', symbol: '₱' },
  INR: { code: 'INR', name: 'Indian Rupee', symbol: '₹' },
  AED: { code: 'AED', name: 'UAE Dirham', symbol: 'AED ' },
  TRY: { code: 'TRY', name: 'Turkish Lira', symbol: '₺' },
};

const COUNTRY_CODE_TO_CURRENCY: Record<string, string> = {
  JP: 'JPY',
  KR: 'KRW',
  TH: 'THB',
  MY: 'MYR',
  SG: 'SGD',
  FR: 'EUR',
  DE: 'EUR',
  IT: 'EUR',
  ES: 'EUR',
  NL: 'EUR',
  PT: 'EUR',
  AT: 'EUR',
  GR: 'EUR',
  IE: 'EUR',
  FI: 'EUR',
  BE: 'EUR',
  GB: 'GBP',
  UK: 'GBP',
  US: 'USD',
  AU: 'AUD',
  NZ: 'NZD',
  CA: 'CAD',
  CH: 'CHF',
  CN: 'CNY',
  HK: 'HKD',
  TW: 'TWD',
  ID: 'IDR',
  VN: 'VND',
  PH: 'PHP',
  IN: 'INR',
  AE: 'AED',
  TR: 'TRY',
};

const COUNTRY_NAME_TO_CODE: Record<string, string> = {
  japan: 'JP',
  'south korea': 'KR',
  korea: 'KR',
  thailand: 'TH',
  malaysia: 'MY',
  singapore: 'SG',
  france: 'FR',
  germany: 'DE',
  italy: 'IT',
  spain: 'ES',
  netherlands: 'NL',
  portugal: 'PT',
  austria: 'AT',
  greece: 'GR',
  'united kingdom': 'GB',
  uk: 'GB',
  england: 'GB',
  scotland: 'GB',
  'united states': 'US',
  usa: 'US',
  america: 'US',
  australia: 'AU',
  'new zealand': 'NZ',
  canada: 'CA',
  switzerland: 'CH',
  china: 'CN',
  'hong kong': 'HK',
  taiwan: 'TW',
  indonesia: 'ID',
  vietnam: 'VN',
  philippines: 'PH',
  india: 'IN',
  uae: 'AE',
  'united arab emirates': 'AE',
  turkey: 'TR',
  turkiye: 'TR',
};

/** Well-known travel cities for fast local resolution (Geoapify handles everything else). */
export const KNOWN_CITIES: Record<string, DestinationLookup> = {
  tokyo: { city: 'Tokyo', country: 'Japan', countryCode: 'JP', currency: 'JPY', currencyName: 'Japanese Yen' },
  kyoto: { city: 'Kyoto', country: 'Japan', countryCode: 'JP', currency: 'JPY', currencyName: 'Japanese Yen' },
  osaka: { city: 'Osaka', country: 'Japan', countryCode: 'JP', currency: 'JPY', currencyName: 'Japanese Yen' },
  nara: { city: 'Nara', country: 'Japan', countryCode: 'JP', currency: 'JPY', currencyName: 'Japanese Yen' },
  hiroshima: { city: 'Hiroshima', country: 'Japan', countryCode: 'JP', currency: 'JPY', currencyName: 'Japanese Yen' },
  yokohama: { city: 'Yokohama', country: 'Japan', countryCode: 'JP', currency: 'JPY', currencyName: 'Japanese Yen' },
  kanazawa: { city: 'Kanazawa', country: 'Japan', countryCode: 'JP', currency: 'JPY', currencyName: 'Japanese Yen' },
  nagoya: { city: 'Nagoya', country: 'Japan', countryCode: 'JP', currency: 'JPY', currencyName: 'Japanese Yen' },
  sapporo: { city: 'Sapporo', country: 'Japan', countryCode: 'JP', currency: 'JPY', currencyName: 'Japanese Yen' },
  fukuoka: { city: 'Fukuoka', country: 'Japan', countryCode: 'JP', currency: 'JPY', currencyName: 'Japanese Yen' },
  seoul: { city: 'Seoul', country: 'South Korea', countryCode: 'KR', currency: 'KRW', currencyName: 'South Korean Won' },
  busan: { city: 'Busan', country: 'South Korea', countryCode: 'KR', currency: 'KRW', currencyName: 'South Korean Won' },
  jeju: { city: 'Jeju', country: 'South Korea', countryCode: 'KR', currency: 'KRW', currencyName: 'South Korean Won' },
  bangkok: { city: 'Bangkok', country: 'Thailand', countryCode: 'TH', currency: 'THB', currencyName: 'Thai Baht' },
  'chiang mai': { city: 'Chiang Mai', country: 'Thailand', countryCode: 'TH', currency: 'THB', currencyName: 'Thai Baht' },
  'chiang rai': { city: 'Chiang Rai', country: 'Thailand', countryCode: 'TH', currency: 'THB', currencyName: 'Thai Baht' },
  phuket: { city: 'Phuket', country: 'Thailand', countryCode: 'TH', currency: 'THB', currencyName: 'Thai Baht' },
  krabi: { city: 'Krabi', country: 'Thailand', countryCode: 'TH', currency: 'THB', currencyName: 'Thai Baht' },
  pattaya: { city: 'Pattaya', country: 'Thailand', countryCode: 'TH', currency: 'THB', currencyName: 'Thai Baht' },
  'kuala lumpur': { city: 'Kuala Lumpur', country: 'Malaysia', countryCode: 'MY', currency: 'MYR', currencyName: 'Malaysian Ringgit' },
  ipoh: { city: 'Ipoh', country: 'Malaysia', countryCode: 'MY', currency: 'MYR', currencyName: 'Malaysian Ringgit' },
  penang: { city: 'George Town, Penang', country: 'Malaysia', countryCode: 'MY', currency: 'MYR', currencyName: 'Malaysian Ringgit' },
  'george town': { city: 'George Town', country: 'Malaysia', countryCode: 'MY', currency: 'MYR', currencyName: 'Malaysian Ringgit' },
  melaka: { city: 'Melaka', country: 'Malaysia', countryCode: 'MY', currency: 'MYR', currencyName: 'Malaysian Ringgit' },
  malacca: { city: 'Melaka', country: 'Malaysia', countryCode: 'MY', currency: 'MYR', currencyName: 'Malaysian Ringgit' },
  klang: { city: 'Klang', country: 'Malaysia', countryCode: 'MY', currency: 'MYR', currencyName: 'Malaysian Ringgit' },
  langkawi: { city: 'Langkawi', country: 'Malaysia', countryCode: 'MY', currency: 'MYR', currencyName: 'Malaysian Ringgit' },
  'kota kinabalu': { city: 'Kota Kinabalu', country: 'Malaysia', countryCode: 'MY', currency: 'MYR', currencyName: 'Malaysian Ringgit' },
  'johor bahru': { city: 'Johor Bahru', country: 'Malaysia', countryCode: 'MY', currency: 'MYR', currencyName: 'Malaysian Ringgit' },
  kuching: { city: 'Kuching', country: 'Malaysia', countryCode: 'MY', currency: 'MYR', currencyName: 'Malaysian Ringgit' },
  'cameron highlands': { city: 'Cameron Highlands', country: 'Malaysia', countryCode: 'MY', currency: 'MYR', currencyName: 'Malaysian Ringgit' },
  'genting highlands': { city: 'Genting Highlands', country: 'Malaysia', countryCode: 'MY', currency: 'MYR', currencyName: 'Malaysian Ringgit' },
  taiping: { city: 'Taiping', country: 'Malaysia', countryCode: 'MY', currency: 'MYR', currencyName: 'Malaysian Ringgit' },
  putrajaya: { city: 'Putrajaya', country: 'Malaysia', countryCode: 'MY', currency: 'MYR', currencyName: 'Malaysian Ringgit' },
  'shah alam': { city: 'Shah Alam', country: 'Malaysia', countryCode: 'MY', currency: 'MYR', currencyName: 'Malaysian Ringgit' },
  singapore: { city: 'Singapore', country: 'Singapore', countryCode: 'SG', currency: 'SGD', currencyName: 'Singapore Dollar' },
  paris: { city: 'Paris', country: 'France', countryCode: 'FR', currency: 'EUR', currencyName: 'Euro' },
  rome: { city: 'Rome', country: 'Italy', countryCode: 'IT', currency: 'EUR', currencyName: 'Euro' },
  barcelona: { city: 'Barcelona', country: 'Spain', countryCode: 'ES', currency: 'EUR', currencyName: 'Euro' },
  amsterdam: { city: 'Amsterdam', country: 'Netherlands', countryCode: 'NL', currency: 'EUR', currencyName: 'Euro' },
  berlin: { city: 'Berlin', country: 'Germany', countryCode: 'DE', currency: 'EUR', currencyName: 'Euro' },
  london: { city: 'London', country: 'United Kingdom', countryCode: 'GB', currency: 'GBP', currencyName: 'British Pound' },
  edinburgh: { city: 'Edinburgh', country: 'United Kingdom', countryCode: 'GB', currency: 'GBP', currencyName: 'British Pound' },
  'new york': { city: 'New York', country: 'United States', countryCode: 'US', currency: 'USD', currencyName: 'US Dollar' },
  'los angeles': { city: 'Los Angeles', country: 'United States', countryCode: 'US', currency: 'USD', currencyName: 'US Dollar' },
  'san francisco': { city: 'San Francisco', country: 'United States', countryCode: 'US', currency: 'USD', currencyName: 'US Dollar' },
  sydney: { city: 'Sydney', country: 'Australia', countryCode: 'AU', currency: 'AUD', currencyName: 'Australian Dollar' },
  melbourne: { city: 'Melbourne', country: 'Australia', countryCode: 'AU', currency: 'AUD', currencyName: 'Australian Dollar' },
  bali: { city: 'Bali', country: 'Indonesia', countryCode: 'ID', currency: 'IDR', currencyName: 'Indonesian Rupiah' },
  ubud: { city: 'Ubud', country: 'Indonesia', countryCode: 'ID', currency: 'IDR', currencyName: 'Indonesian Rupiah' },
  yogyakarta: { city: 'Yogyakarta', country: 'Indonesia', countryCode: 'ID', currency: 'IDR', currencyName: 'Indonesian Rupiah' },
  bandung: { city: 'Bandung', country: 'Indonesia', countryCode: 'ID', currency: 'IDR', currencyName: 'Indonesian Rupiah' },
  jakarta: { city: 'Jakarta', country: 'Indonesia', countryCode: 'ID', currency: 'IDR', currencyName: 'Indonesian Rupiah' },
  taipei: { city: 'Taipei', country: 'Taiwan', countryCode: 'TW', currency: 'TWD', currencyName: 'New Taiwan Dollar' },
  'hong kong': { city: 'Hong Kong', country: 'Hong Kong', countryCode: 'HK', currency: 'HKD', currencyName: 'Hong Kong Dollar' },
  hanoi: { city: 'Hanoi', country: 'Vietnam', countryCode: 'VN', currency: 'VND', currencyName: 'Vietnamese Dong' },
  'ho chi minh': { city: 'Ho Chi Minh City', country: 'Vietnam', countryCode: 'VN', currency: 'VND', currencyName: 'Vietnamese Dong' },
  'da nang': { city: 'Da Nang', country: 'Vietnam', countryCode: 'VN', currency: 'VND', currencyName: 'Vietnamese Dong' },
  'da lat': { city: 'Da Lat', country: 'Vietnam', countryCode: 'VN', currency: 'VND', currencyName: 'Vietnamese Dong' },
  'hoi an': { city: 'Hoi An', country: 'Vietnam', countryCode: 'VN', currency: 'VND', currencyName: 'Vietnamese Dong' },
  cebu: { city: 'Cebu', country: 'Philippines', countryCode: 'PH', currency: 'PHP', currencyName: 'Philippine Peso' },
  boracay: { city: 'Boracay', country: 'Philippines', countryCode: 'PH', currency: 'PHP', currencyName: 'Philippine Peso' },
  dubai: { city: 'Dubai', country: 'United Arab Emirates', countryCode: 'AE', currency: 'AED', currencyName: 'UAE Dirham' },
  istanbul: { city: 'Istanbul', country: 'Turkey', countryCode: 'TR', currency: 'TRY', currencyName: 'Turkish Lira' },
  zurich: { city: 'Zurich', country: 'Switzerland', countryCode: 'CH', currency: 'CHF', currencyName: 'Swiss Franc' },
};

/** Countries that require a city follow-up when entered alone (except city-states like Singapore/Hong Kong). */
export const COUNTRY_ONLY_NAMES: Record<string, { country: string; countryCode: string }> = {
  japan: { country: 'Japan', countryCode: 'JP' },
  'south korea': { country: 'South Korea', countryCode: 'KR' },
  korea: { country: 'South Korea', countryCode: 'KR' },
  thailand: { country: 'Thailand', countryCode: 'TH' },
  malaysia: { country: 'Malaysia', countryCode: 'MY' },
  france: { country: 'France', countryCode: 'FR' },
  italy: { country: 'Italy', countryCode: 'IT' },
  spain: { country: 'Spain', countryCode: 'ES' },
  germany: { country: 'Germany', countryCode: 'DE' },
  'united kingdom': { country: 'United Kingdom', countryCode: 'GB' },
  uk: { country: 'United Kingdom', countryCode: 'GB' },
  'united states': { country: 'United States', countryCode: 'US' },
  usa: { country: 'United States', countryCode: 'US' },
  australia: { country: 'Australia', countryCode: 'AU' },
  indonesia: { country: 'Indonesia', countryCode: 'ID' },
  vietnam: { country: 'Vietnam', countryCode: 'VN' },
  taiwan: { country: 'Taiwan', countryCode: 'TW' },
  switzerland: { country: 'Switzerland', countryCode: 'CH' },
  china: { country: 'China', countryCode: 'CN' },
  canada: { country: 'Canada', countryCode: 'CA' },
  'new zealand': { country: 'New Zealand', countryCode: 'NZ' },
  turkey: { country: 'Turkey', countryCode: 'TR' },
};

export function isSupportedCurrency(code: string): boolean {
  return Boolean(SUPPORTED_CURRENCIES[code.toUpperCase()]);
}

export function getCurrencyName(code: string): string {
  return SUPPORTED_CURRENCIES[code.toUpperCase()]?.name ?? code.toUpperCase();
}

export function detectCurrencyFromCountry(countryCodeOrName?: string | null): string | null {
  if (!countryCodeOrName) return null;
  const trimmed = countryCodeOrName.trim();
  const upper = trimmed.toUpperCase();
  if (COUNTRY_CODE_TO_CURRENCY[upper]) {
    return COUNTRY_CODE_TO_CURRENCY[upper]!;
  }
  const byName = COUNTRY_NAME_TO_CODE[trimmed.toLowerCase()];
  if (byName && COUNTRY_CODE_TO_CURRENCY[byName]) {
    return COUNTRY_CODE_TO_CURRENCY[byName]!;
  }
  return null;
}

interface UsdRatesTable {
  rates: Record<string, number>; // 1 USD -> X currency
  provider: string;
  fetchedAt: string;
}

/**
 * Multi-provider Exchange Rate Service with 24-hour LRU caching:
 * - Primary: Frankfurter API (free, unlimited, MIT, no API key)
 * - Fallback: ExchangeRate-API (open.er-api.com or keyed v6 endpoint, covers VND/TWD/MYR/etc.)
 * Never fabricates live rates — throws HTTP 503 `FX_UNAVAILABLE` if no live or cached rate exists.
 */
export class CurrencyExchangeService {
  private readonly usdCache = new TtlLruCache<UsdRatesTable>(24 * HOUR_MS, 20);
  private lastKnownValidTable: UsdRatesTable | null = null;

  constructor(
    private readonly fetchFn: FetchLike = fetch,
    private readonly getExchangeRateApiKey: () => string | undefined = () =>
      env.EXCHANGERATE_API_KEY,
  ) {}

  async getUsdRates(): Promise<{ table: UsdRatesTable; cached: boolean }> {
    const cached = this.usdCache.get('USD');
    if (cached) {
      return { table: cached, cached: true };
    }

    // 1. Primary: ExchangeRate-API (covers all 160+ currencies including VND, TWD, AED, MYR, JPY, KRW)
    const erKey = this.getExchangeRateApiKey();
    const erUrl = erKey
      ? `https://v6.exchangerate-api.com/v6/${encodeURIComponent(erKey)}/latest/USD`
      : 'https://open.er-api.com/v6/latest/USD';

    const primaryTable = await this._tryFetchRates(
      erUrl,
      erKey ? 'exchangerate-api' : 'exchangerate-api-open',
      (json) => {
        const rates =
          (json.conversion_rates as Record<string, number> | undefined) ??
          (json.rates as Record<string, number> | undefined);
        return rates;
      },
    );
    if (primaryTable) {
      this.usdCache.set('USD', primaryTable);
      this.lastKnownValidTable = primaryTable;
      return { table: primaryTable, cached: false };
    }

    // 2. Fallback: Frankfurter API (ECB currencies, unlimited, no key)
    const frankfurterTable = await this._tryFetchRates(
      'https://api.frankfurter.dev/v1/latest?base=USD',
      'frankfurter',
      (json) => json.rates as Record<string, number> | undefined,
    );
    if (frankfurterTable) {
      this.usdCache.set('USD', frankfurterTable);
      this.lastKnownValidTable = frankfurterTable;
      return { table: frankfurterTable, cached: false };
    }

    // 3. Stale-while-error fallback ONLY if we previously fetched a verified snapshot in this runtime
    if (this.lastKnownValidTable) {
      return { table: this.lastKnownValidTable, cached: true };
    }

    throw new AppError(
      503,
      'FX_UNAVAILABLE',
      'Live currency exchange rates are temporarily unavailable. Please retry in a moment.',
      true,
    );
  }

  /**
   * Builds a single consistent ExchangeRateSnapshot for one entire itinerary generation pass.
   * Ensures every budget -> USD -> destination currency -> budget summary conversion uses the exact same rate.
   */
  async createSnapshot(params: {
    baseCurrency: string;
    destinationCurrency: string;
  }): Promise<ExchangeRateSnapshot> {
    const base = params.baseCurrency.toUpperCase();
    const dest = params.destinationCurrency.toUpperCase();

    if (!isSupportedCurrency(base)) {
      throw new AppError(400, 'UNSUPPORTED_CURRENCY', `Currency "${base}" is not supported.`);
    }
    if (!isSupportedCurrency(dest)) {
      throw new AppError(400, 'UNSUPPORTED_CURRENCY', `Currency "${dest}" is not supported.`);
    }

    if (base === 'USD' && dest === 'USD') {
      return {
        baseCurrency: 'USD',
        destinationCurrency: 'USD',
        baseToUsdRate: 1,
        usdToDestinationRate: 1,
        usdToBaseRate: 1,
        provider: 'identity',
        cached: true,
        fetchedAt: new Date().toISOString(),
      };
    }

    const { table, cached } = await this.getUsdRates();
    const usdToBase = base === 'USD' ? 1 : table.rates[base];
    const usdToDest = dest === 'USD' ? 1 : table.rates[dest];

    if (typeof usdToBase !== 'number' || usdToBase <= 0) {
      throw new AppError(
        503,
        'FX_RATE_MISSING',
        `Reliable exchange rate for ${base} is currently unavailable. Itinerary generation paused.`,
        true,
      );
    }
    if (typeof usdToDest !== 'number' || usdToDest <= 0) {
      throw new AppError(
        503,
        'FX_RATE_MISSING',
        `Reliable exchange rate for ${dest} is currently unavailable. Itinerary generation paused.`,
        true,
      );
    }

    return {
      baseCurrency: base,
      destinationCurrency: dest,
      baseToUsdRate: 1 / usdToBase,
      usdToDestinationRate: usdToDest,
      usdToBaseRate: usdToBase,
      provider: table.provider,
      cached,
      fetchedAt: table.fetchedAt,
    };
  }

  convertToUsd(amountMajor: number, snapshot: ExchangeRateSnapshot): number {
    return Math.round(amountMajor * snapshot.baseToUsdRate * 100) / 100;
  }

  convertUsdToDestinationMinor(usdAmount: number, snapshot: ExchangeRateSnapshot): number {
    const destMajor = usdAmount * snapshot.usdToDestinationRate;
    return Math.max(0, Math.round(destMajor * 100));
  }

  convertUsdToBaseMinor(usdAmount: number, snapshot: ExchangeRateSnapshot): number {
    const baseMajor = usdAmount * snapshot.usdToBaseRate;
    return Math.max(0, Math.round(baseMajor * 100));
  }

  clearCache(): void {
    this.usdCache.clear();
    this.lastKnownValidTable = null;
  }

  private async _tryFetchRates(
    url: string,
    provider: string,
    extract: (json: Record<string, unknown>) => Record<string, number> | undefined,
  ): Promise<UsdRatesTable | null> {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 7000);
    try {
      const res = await this.fetchFn(url, {
        signal: controller.signal,
        headers: { Accept: 'application/json' },
      });
      if (!res.ok) return null;
      const json = (await res.json()) as Record<string, unknown>;
      const rawRates = extract(json);
      if (!rawRates || typeof rawRates !== 'object') return null;

      const normalized: Record<string, number> = { USD: 1 };
      for (const [k, v] of Object.entries(rawRates)) {
        if (typeof v === 'number' && Number.isFinite(v) && v > 0) {
          normalized[k.toUpperCase()] = v;
        }
      }
      if (Object.keys(normalized).length < 5) return null;

      return {
        rates: normalized,
        provider,
        fetchedAt: new Date().toISOString(),
      };
    } catch {
      return null;
    } finally {
      clearTimeout(timer);
    }
  }
}
