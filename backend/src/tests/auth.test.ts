import request from 'supertest';
import { describe, expect, it } from 'vitest';
import { createApp } from '../app.js';

describe('Planora BFF Phase 1 Firebase JWT Middleware', () => {
  const app = createApp({
    tokenVerifier: async (token) => {
      if (token === 'valid-test-jwt') {
        return {
          uid: 'uid-maya-123',
          email: 'maya@example.com',
          name: 'Maya Lin',
          emailVerified: true,
        };
      }
      if (token === 'unverified-test-jwt') {
        return {
          uid: 'uid-unverified-456',
          email: 'unverified@example.com',
          name: 'New User',
          emailVerified: false,
        };
      }
      throw new Error('Invalid token');
    },
  });

  it('rejects requests without Authorization header with 401 AUTH_MISSING_TOKEN', async () => {
    const res = await request(app).get('/api/v1/auth/me');
    expect(res.status).toBe(401);
    expect(res.body.ok).toBe(false);
    expect(res.body.error.code).toBe('AUTH_MISSING_TOKEN');
  });

  it('rejects requests with an invalid token with 401 AUTH_INVALID_TOKEN', async () => {
    const res = await request(app)
      .get('/api/v1/auth/me')
      .set('Authorization', 'Bearer expired-or-fake-token');
    expect(res.status).toBe(401);
    expect(res.body.ok).toBe(false);
    expect(res.body.error.code).toBe('AUTH_INVALID_TOKEN');
  });

  it('rejects unverified email accounts with 403 EMAIL_NOT_VERIFIED', async () => {
    const res = await request(app)
      .get('/api/v1/auth/me')
      .set('Authorization', 'Bearer unverified-test-jwt');
    expect(res.status).toBe(403);
    expect(res.body.ok).toBe(false);
    expect(res.body.error.code).toBe('EMAIL_NOT_VERIFIED');
  });

  it('allows valid verified Firebase ID token and returns decoded user identity', async () => {
    const res = await request(app)
      .get('/api/v1/auth/me')
      .set('Authorization', 'Bearer valid-test-jwt');
    expect(res.status).toBe(200);
    expect(res.body.ok).toBe(true);
    expect(res.body.data.uid).toBe('uid-maya-123');
    expect(res.body.data.email).toBe('maya@example.com');
  });
});
