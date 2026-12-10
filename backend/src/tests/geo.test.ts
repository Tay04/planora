import request from 'supertest';
import { describe, expect, it, vi } from 'vitest';
import { createApp } from '../app.js';
import { GeoapifyService, type FetchLike } from '../services/geo/geoapify.js';
import { OpenMeteoService } from '../services/geo/openMeteo.js';

const mockVerifier = async () => ({
  uid: 'user-geo-test',
  email: 'traveler@planora.dev',
});

describe('Phase 2 Geoapify & Open-Meteo APIs', () => {
  it('GET /api/v1/places/search returns normalized Geoapify places and caches for 24h', async () => {
    const fetchMock = vi.fn<FetchLike>().mockResolvedValue(
      new Response(
        JSON.stringify({
          features: [
            {
              properties: {
                place_id: 'place-sg-1',
                name: 'Maxwell Food Centre',
                formatted: '1 Kadayanallur St, Singapore 069184',
                city: 'Singapore',
                country: 'Singapore',
                category: 'catering.food_court',
                lat: 1.2803,
                lon: 103.8448,
              },
            },
          ],
        }),
        { status: 200 },
      ),
    );

    const geoapify = new GeoapifyService(() => 'test-geo-key', fetchMock);
    const app = createApp({ tokenVerifier: mockVerifier, geoapifyService: geoapify });

    const first = await request(app)
      .get('/api/v1/places/search?q=Maxwell&lat=1.28&lng=103.84')
      .set('Authorization', 'Bearer valid-jwt');

    expect(first.status).toBe(200);
    expect(first.body.ok).toBe(true);
    expect(first.body.meta.cached).toBe(false);
    expect(first.body.data.places).toHaveLength(1);
    expect(first.body.data.places[0]).toMatchObject({
      title: 'Maxwell Food Centre',
      category: 'Dining',
      lat: 1.2803,
      lng: 103.8448,
    });

    // Second identical query must hit the 24h LRU cache without a second fetch call
    const second = await request(app)
      .get('/api/v1/places/search?q=maxwell&lat=1.28&lng=103.84')
      .set('Authorization', 'Bearer valid-jwt');

    expect(second.status).toBe(200);
    expect(second.body.meta.cached).toBe(true);
    expect(fetchMock).toHaveBeenCalledTimes(1);
  });

  it('POST /api/v1/routes/directions parses Geoapify route and falls back to Haversine on 429', async () => {
    const geoFetchOk = vi.fn<FetchLike>().mockResolvedValue(
      new Response(
        JSON.stringify({
          features: [
            {
              properties: {
                distance: 340,
                time: 260,
                legs: [{ distance: 340, time: 260 }],
              },
              geometry: {
                type: 'LineString',
                coordinates: [
                  [103.8518, 1.3066],
                  [103.8514, 1.3067],
                  [103.8510, 1.3067],
                ],
              },
            },
          ],
        }),
        { status: 200 },
      ),
    );

    const appOk = createApp({
      tokenVerifier: mockVerifier,
      geoapifyService: new GeoapifyService(() => 'test-geo-key', geoFetchOk),
    });

    const okRes = await request(appOk)
      .post('/api/v1/routes/directions')
      .set('Authorization', 'Bearer valid-jwt')
      .send({
        mode: 'walk',
        waypoints: [
          { lat: 1.3066, lng: 103.8518 },
          { lat: 1.3067, lng: 103.8510 },
        ],
      });

    expect(okRes.status).toBe(200);
    expect(okRes.body.data.provider).toBe('geoapify');
    expect(okRes.body.data.fallbackUsed).toBe(false);
    expect(okRes.body.data.totalDistanceM).toBe(340);
    expect(okRes.body.data.polyline).toHaveLength(3);

    // Simulate Geoapify 429 rate-limit -> graceful Haversine fallback
    const geoFetch429 = vi.fn<FetchLike>().mockResolvedValue(new Response('', { status: 429 }));
    const appFallback = createApp({
      tokenVerifier: mockVerifier,
      geoapifyService: new GeoapifyService(() => 'test-geo-key', geoFetch429),
    });

    const fbRes = await request(appFallback)
      .post('/api/v1/routes/directions')
      .set('Authorization', 'Bearer valid-jwt')
      .send({
        mode: 'walk',
        waypoints: [
          { lat: 1.3066, lng: 103.8518 },
          { lat: 1.3008, lng: 103.8590 },
        ],
      });

    expect(fbRes.status).toBe(200);
    expect(fbRes.body.data.fallbackUsed).toBe(true);
    expect(fbRes.body.data.provider).toBe('haversine-fallback');
    expect(fbRes.body.data.totalDistanceM).toBeGreaterThan(500);
  });

  it('GET /api/v1/weather/forecast detects rain alerts and caches for 3h', async () => {
    const wxFetch = vi.fn<FetchLike>().mockResolvedValue(
      new Response(
        JSON.stringify({
          hourly: {
            time: [
              '2026-09-22T09:00',
              '2026-09-22T14:00',
              '2026-09-22T15:00',
              '2026-09-22T18:00',
            ],
            temperature_2m: [28.4, 31.2, 29.0, 27.1],
            precipitation_probability: [15, 72, 65, 20],
            weather_code: [1, 80, 61, 2],
          },
        }),
        { status: 200 },
      ),
    );

    const openMeteo = new OpenMeteoService(wxFetch);
    const app = createApp({ tokenVerifier: mockVerifier, openMeteoService: openMeteo });

    const first = await request(app)
      .get('/api/v1/weather/forecast?lat=1.3521&lng=103.8198&date=2026-09-22')
      .set('Authorization', 'Bearer valid-jwt');

    expect(first.status).toBe(200);
    expect(first.body.data.rainAlert.hasRainRisk).toBe(true);
    expect(first.body.data.rainAlert.peakProbability).toBe(72);
    expect(first.body.data.rainAlert.windowStart).toBe('14:00');
    expect(first.body.data.rainAlert.windowEnd).toBe('15:00');
    expect(first.body.meta.cached).toBe(false);

    const second = await request(app)
      .get('/api/v1/weather/forecast?lat=1.3521&lng=103.8198&date=2026-09-22')
      .set('Authorization', 'Bearer valid-jwt');
    expect(second.body.meta.cached).toBe(true);
    expect(wxFetch).toHaveBeenCalledTimes(1);
  });
});
