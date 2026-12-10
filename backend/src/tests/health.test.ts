import request from 'supertest';
import { describe, expect, it } from 'vitest';
import { createApp } from '../app.js';

describe('Planora BFF Phase 0 Health & Error Handling', () => {
  const app = createApp();

  it('GET /api/v1/health returns healthy envelope without exposing secrets', async () => {
    const res = await request(app).get('/api/v1/health');

    expect(res.status).toBe(200);
    expect(res.body.ok).toBe(true);
    expect(res.body.data.service).toBe('planora-bff');
    expect(res.body.data.status).toBe('healthy');
    expect(typeof res.body.data.providers.geminiConfigured).toBe('boolean');
  });

  it('returns standardized JSON 404 for unknown routes', async () => {
    const res = await request(app).get('/api/v1/does-not-exist');

    expect(res.status).toBe(404);
    expect(res.body.ok).toBe(false);
    expect(res.body.error.code).toBe('NOT_FOUND');
  });
});
