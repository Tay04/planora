# Phase 2.1 — Geoapify Place Search, Multi-Stop Routing & Open-Meteo Weather BFF

## 1. Feature Overview
Implements Planora's server-side Geo and Weather proxy layer inside `backend/` using **Geoapify** (all-in-one Place Autocomplete, Geocoding & Multi-Stop Routing) and **Open-Meteo** (free hourly forecast & rain alerts, zero API key required), protected by an in-memory **LRU TTL cache** so daily API usage stays well below free-tier limits.

## 2. Files Created / Modified
| File | Action | Purpose |
| :--- | :--- | :--- |
| `backend/src/utils/ttlCache.ts` | Created | Generic zero-dependency LRU cache with per-entry TTL (`24h` Geoapify, `3h` Open-Meteo, `12h` AI). |
| `backend/src/services/geo/geoapify.ts` | Created | `GeoapifyService` implementing `RoutingProvider` with autocomplete search, multi-stop GeoJSON polyline extraction, 24h caching, and Haversine fallback on quota/network failure. |
| `backend/src/services/geo/openMeteo.ts` | Created | `OpenMeteoService` fetching hourly temperature, rain probability, WMO condition labels, and structured `rainAlert` windows (`>= 45%` probability) with 3h grid-cell caching. |
| `backend/src/routes/geo.routes.ts` | Created | Zod-validated Express routes: `GET /api/v1/places/search`, `POST /api/v1/routes/directions`, and `GET /api/v1/weather/forecast`. |
| `backend/src/tests/geo.test.ts` | Created | Automated Vitest + Supertest suite verifying place caching, route parsing, `429` Haversine failover, and Open-Meteo rain alert detection. |

## 3. Code Explanation
- **`TtlLruCache<T>`**: Wraps a JavaScript `Map` (which preserves insertion order). On every `get()` hit, expired items are evicted and active items are deleted and re-inserted to refresh recency; when capacity (`500` entries) is reached, the oldest key is evicted in O(1) time.
- **`GeoapifyService.getRouteDirections()`**: Normalizes waypoint coordinates to 4 decimal places for cache reuse across minor edits. Parses both GeoJSON `LineString` and `MultiLineString` geometries into `[lat, lng]` vertices (downsampling >180 points for mobile payload speed) and automatically degrades to `buildHaversineFallbackRoute()` if `GEOAPIFY_API_KEY` is missing or Geoapify returns `429`/5xx.
- **`OpenMeteoService.getForecast()`**: Queries Open-Meteo's public endpoint (no API key required) using rounded `(lat, lng)` to 2 decimals (~1.1 km grid) for a 3-hour TTL cache. Inspects daytime hours (`08:00–21:00`) and triggers `rainAlert.hasRainRisk = true` whenever hourly precipitation probability reaches `>= 45%`.

## 4. Implementation Logic
1. Flutter sends a Geo or Weather request to `/api/v1/*` with `Authorization: Bearer <Firebase_ID_Token>`.
2. Express validates query/body via Zod and checks the corresponding `TtlLruCache`.
3. On cache miss, the service calls Geoapify or Open-Meteo with an `AbortController` timeout (`8–10s`), normalizes the payload, caches it, and returns `{ ok: true, data, meta: { provider, cached, isMock: false } }`.

## 5. Data Flow
```mermaid
sequenceDiagram
    participant F as Flutter App
    participant B as Express BFF (/api/v1)
    participant C as TtlLruCache (24h / 3h)
    participant G as Geoapify / Open-Meteo

    F->>B: GET /places/search or POST /routes/directions or GET /weather/forecast
    B->>C: Lookup normalized cache key
    alt Cache Hit
        C-->>B: Cached payload
        B-->>F: 200 OK (meta.cached = true)
    else Cache Miss
        B->>G: Upstream HTTPS request (8-10s timeout)
        G-->>B: JSON / GeoJSON response (or 429 -> Haversine fallback)
        B->>C: Store normalized result
        B-->>F: 200 OK (meta.cached = false)
    end
```

## 6. Technical Decisions
- **Why proxy Geoapify through Express instead of calling from Flutter?** Keeps `GEOAPIFY_API_KEY` strictly on the server (zero secrets in the Flutter client) and lets all users share a single 24-hour LRU cache.
- **Why define a `RoutingProvider` interface?** Allows swapping in OpenRouteService post-Capstone without modifying any route handler or Flutter widget.

## 7. Dependencies
- Native Node.js 22 `fetch`, `zod ^3.24.2`, `express ^5.1.0`.

## 8. Error Handling & Security
- Strict Zod bounds on latitude (`-90..90`), longitude (`-180..180`), waypoint counts (`2..20`), and date format (`YYYY-MM-DD`).
- Geoapify routing failures fall back transparently to Haversine street-detour estimates (`fallbackUsed: true`) instead of breaking the map screen.

## 9. Testing
- `backend/src/tests/geo.test.ts` — **3/3 tests passed** verifying Geoapify place search + 24h cache hit, Geoapify polyline routing + `429` Haversine fallback, and Open-Meteo rain alert window detection + 3h cache hit.

## 10. Known Limitations
- In-memory LRU caches reset when the Node.js process restarts (sufficient for MVP/Capstone scale; Redis can be plugged in later if horizontally scaling).
