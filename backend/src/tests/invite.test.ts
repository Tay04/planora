import request from 'supertest';
import { describe, expect, it } from 'vitest';
import { createApp } from '../app.js';
import { AppError } from '../middleware/errorHandler.js';
import {
  InviteService,
  type AcceptedInvite,
  type InviteStore,
} from '../services/invites/inviteService.js';

class InMemoryInviteStore implements InviteStore {
  invites = new Map<
    string,
    { tripId: string; expiresAt: Date; maxUses: number; usedCount: number }
  >();
  tripMembers = new Map<string, string[]>([['trip-sg-1', ['uid-owner']]]);

  async createInvite(params: {
    tripId: string;
    requesterUid: string;
    tokenHash: string;
    expiresAt: Date;
    maxUses: number;
  }): Promise<void> {
    const members = this.tripMembers.get(params.tripId);
    if (!members) throw new AppError(404, 'TRIP_NOT_FOUND', 'Trip not found.');
    if (!members.includes(params.requesterUid)) {
      throw new AppError(403, 'TRIP_ACCESS_DENIED', 'Forbidden.');
    }
    this.invites.set(params.tokenHash, {
      tripId: params.tripId,
      expiresAt: params.expiresAt,
      maxUses: params.maxUses,
      usedCount: 0,
    });
  }

  async acceptInvite(params: {
    tokenHash: string;
    userUid: string;
    userName: string;
    userInitials: string;
    now: Date;
  }): Promise<AcceptedInvite> {
    const inv = this.invites.get(params.tokenHash);
    if (!inv) throw new AppError(404, 'INVITE_NOT_FOUND', 'Invalid invite.');
    if (params.now >= inv.expiresAt) {
      throw new AppError(410, 'INVITE_EXPIRED', 'Invite expired.');
    }
    if (inv.usedCount >= inv.maxUses) {
      throw new AppError(409, 'INVITE_LIMIT_REACHED', 'Max uses reached.');
    }
    const members = this.tripMembers.get(inv.tripId) ?? [];
    if (members.includes(params.userUid)) {
      return {
        joined: true,
        alreadyMember: true,
        tripId: inv.tripId,
        tripTitle: 'Singapore Walk',
      };
    }
    if (members.length >= 10) {
      throw new AppError(409, 'TRIP_MEMBER_LIMIT_REACHED', 'Trip full.');
    }
    members.push(params.userUid);
    inv.usedCount += 1;
    return {
      joined: true,
      alreadyMember: false,
      tripId: inv.tripId,
      tripTitle: 'Singapore Walk',
    };
  }
}

describe('Phase 3 24-Hour Collaborative Invite Links', () => {
  it('issues a SHA-256 hashed 24h invite token and atomically adds a companion on accept', async () => {
    const store = new InMemoryInviteStore();
    const inviteService = new InviteService(store);
    const app = createApp({
      tokenVerifier: async (token) =>
        token === 'owner-jwt'
          ? { uid: 'uid-owner', name: 'Maya Lin', email: 'maya@planora.dev' }
          : { uid: 'uid-guest', name: 'Leo Kim', email: 'leo@planora.dev' },
      inviteService,
    });

    const created = await request(app)
      .post('/api/v1/invites')
      .set('Authorization', 'Bearer owner-jwt')
      .send({ tripId: 'trip-sg-1', maxUses: 1 });

    expect(created.status).toBe(201);
    const rawToken = created.body.data.token as string;
    expect(rawToken.length).toBeGreaterThanOrEqual(24);
    // Plaintext token must NOT be stored as key in store (only SHA-256 hash!)
    expect(store.invites.has(rawToken)).toBe(false);

    // Guest accepts invite -> added to trip members
    const accepted = await request(app)
      .post(`/api/v1/invites/${rawToken}/accept`)
      .set('Authorization', 'Bearer guest-jwt');

    expect(accepted.status).toBe(200);
    expect(accepted.body.data).toMatchObject({
      joined: true,
      alreadyMember: false,
      tripId: 'trip-sg-1',
    });
    expect(store.tripMembers.get('trip-sg-1')).toContain('uid-guest');

    // Second acceptance when maxUses=1 is rejected cleanly with HTTP 409
    const exhausted = await request(app)
      .post(`/api/v1/invites/${rawToken}/accept`)
      .set('Authorization', 'Bearer guest-jwt');
    expect(exhausted.status).toBe(409);
    expect(exhausted.body.error.code).toBe('INVITE_LIMIT_REACHED');
  });

  it('rejects expired 24-hour invites with HTTP 410', async () => {
    const store = new InMemoryInviteStore();
    const inviteService = new InviteService(store);
    const t0 = new Date('2026-12-10T00:00:00Z');
    const created = await inviteService.createInvite({
      tripId: 'trip-sg-1',
      requesterUid: 'uid-owner',
      now: t0,
    });

    const after25Hours = new Date(t0.getTime() + 25 * 60 * 60 * 1000);
    await expect(
      inviteService.acceptInvite({
        token: created.token,
        userUid: 'uid-late',
        userName: 'Late Guest',
        now: after25Hours,
      }),
    ).rejects.toMatchObject({
      statusCode: 410,
      code: 'INVITE_EXPIRED',
    });
  });
});
