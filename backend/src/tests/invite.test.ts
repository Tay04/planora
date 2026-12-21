import request from 'supertest';
import { describe, expect, it } from 'vitest';
import { createApp } from '../app.js';
import { AppError } from '../middleware/errorHandler.js';
import {
  EXPIRED_INVITE_MESSAGE,
  InviteService,
  type AcceptedInvite,
  type CreatedInvite,
  type InviteStore,
} from '../services/invites/inviteService.js';

class InMemoryInviteStore implements InviteStore {
  invites = new Map<
    string,
    { tripId: string; createdAt: Date; expiresAt: Date; maxUses: number; usedCount: number }
  >();
  activeByTrip = new Map<
    string,
    { token: string; tokenHash: string; createdAt: Date; expiresAt: Date; maxUses: number }
  >();
  tripMembers = new Map<string, string[]>([
    ['trip-sg-1', ['uid-owner']],
    ['trip-jp-2', ['uid-owner']],
  ]);

  async getActiveInvite(params: {
    tripId: string;
    requesterUid: string;
    now: Date;
  }): Promise<CreatedInvite | null> {
    const members = this.tripMembers.get(params.tripId);
    if (!members) throw new AppError(404, 'TRIP_NOT_FOUND', 'Trip not found.');
    if (!members.includes(params.requesterUid)) {
      throw new AppError(403, 'TRIP_ACCESS_DENIED', 'Forbidden.');
    }
    const active = this.activeByTrip.get(params.tripId);
    if (!active || params.now.getTime() >= active.expiresAt.getTime()) return null;
    const backing = this.invites.get(active.tokenHash);
    if (!backing || backing.usedCount >= backing.maxUses) return null;
    return {
      token: active.token,
      tripId: params.tripId,
      createdAt: active.createdAt.toISOString(),
      expiresAt: active.expiresAt.toISOString(),
      maxUses: backing.maxUses,
      invitePath: `/invite/${active.token}`,
      reused: true,
    };
  }

  async getOrCreateInvite(params: {
    tripId: string;
    requesterUid: string;
    newToken: string;
    newTokenHash: string;
    now: Date;
    expiresAt: Date;
    maxUses: number;
  }): Promise<CreatedInvite> {
    const existing = await this.getActiveInvite({
      tripId: params.tripId,
      requesterUid: params.requesterUid,
      now: params.now,
    });
    if (existing) return existing;

    this.invites.set(params.newTokenHash, {
      tripId: params.tripId,
      createdAt: params.now,
      expiresAt: params.expiresAt,
      maxUses: params.maxUses,
      usedCount: 0,
    });
    this.activeByTrip.set(params.tripId, {
      token: params.newToken,
      tokenHash: params.newTokenHash,
      createdAt: params.now,
      expiresAt: params.expiresAt,
      maxUses: params.maxUses,
    });
    return {
      token: params.newToken,
      tripId: params.tripId,
      createdAt: params.now.toISOString(),
      expiresAt: params.expiresAt.toISOString(),
      maxUses: params.maxUses,
      invitePath: `/invite/${params.newToken}`,
      reused: false,
    };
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
    const members = this.tripMembers.get(inv.tripId) ?? [];
    if (members[0] === params.userUid) {
      return {
        joined: false,
        alreadyMember: true,
        isOwner: true,
        role: 'owner',
        tripId: inv.tripId,
        tripTitle: 'Singapore Walk',
      };
    }
    if (members.includes(params.userUid)) {
      return {
        joined: false,
        alreadyMember: true,
        isOwner: false,
        role: 'editor',
        tripId: inv.tripId,
        tripTitle: 'Singapore Walk',
      };
    }
    if (params.now.getTime() >= inv.expiresAt.getTime()) {
      throw new AppError(410, 'INVITE_EXPIRED', EXPIRED_INVITE_MESSAGE);
    }
    if (inv.usedCount >= inv.maxUses) {
      throw new AppError(409, 'INVITE_LIMIT_REACHED', 'Max uses reached.');
    }
    if (members.length >= 10) {
      throw new AppError(409, 'TRIP_MEMBER_LIMIT_REACHED', 'Trip full.');
    }
    members.push(params.userUid);
    inv.usedCount += 1;
    return {
      joined: true,
      alreadyMember: false,
      isOwner: false,
      role: 'editor',
      tripId: inv.tripId,
      tripTitle: 'Singapore Walk',
    };
  }

  async revokeTripInvites(params: {
    tripId: string;
    requesterUid: string;
  }): Promise<{ revokedCount: number }> {
    const members = this.tripMembers.get(params.tripId);
    if (!members) throw new AppError(404, 'TRIP_NOT_FOUND', 'Trip not found.');
    if (members[0] !== params.requesterUid) {
      throw new AppError(403, 'OWNER_ONLY', 'Only the trip owner can revoke invite links.');
    }
    this.activeByTrip.delete(params.tripId);
    let count = 0;
    for (const [hash, inv] of this.invites.entries()) {
      if (inv.tripId === params.tripId) {
        this.invites.delete(hash);
        count++;
      }
    }
    return { revokedCount: count };
  }
}

describe('Phase 3 24-Hour Collaborative Invite Links', () => {
  it('reuses the exact same 24h invite link per trip, allows multiple guests to join, and keeps trips independent', async () => {
    const store = new InMemoryInviteStore();
    const inviteService = new InviteService(store);
    const app = createApp({
      tokenVerifier: async (token) => {
        if (token === 'owner-jwt') {
          return { uid: 'uid-owner', name: 'Maya Lin', email: 'maya@planora.dev' };
        }
        if (token === 'guest-1-jwt') {
          return { uid: 'uid-guest-1', name: 'Leo Kim', email: 'leo@planora.dev' };
        }
        return { uid: 'uid-guest-2', name: 'Ava Tan', email: 'ava@planora.dev' };
      },
      inviteService,
    });

    // 1. Before generation, GET active invite returns null
    const before = await request(app)
      .get('/api/v1/invites/trip/trip-sg-1')
      .set('Authorization', 'Bearer owner-jwt');
    expect(before.status).toBe(200);
    expect(before.body.data).toBeNull();

    // 2. First POST creates a new 24h invite link (201, reused: false)
    const first = await request(app)
      .post('/api/v1/invites')
      .set('Authorization', 'Bearer owner-jwt')
      .send({ tripId: 'trip-sg-1' });
    expect(first.status).toBe(201);
    expect(first.body.data.reused).toBe(false);
    const rawToken = first.body.data.token as string;
    expect(rawToken.length).toBeGreaterThanOrEqual(24);
    expect(store.invites.has(rawToken)).toBe(false);

    // 3. Repeated POST & GET within 24h return the EXACT SAME token & expiresAt (never duplicates!)
    const second = await request(app)
      .post('/api/v1/invites')
      .set('Authorization', 'Bearer owner-jwt')
      .send({ tripId: 'trip-sg-1' });
    expect(second.status).toBe(200);
    expect(second.body.data.reused).toBe(true);
    expect(second.body.data.token).toBe(rawToken);
    expect(second.body.data.expiresAt).toBe(first.body.data.expiresAt);
    expect(second.body.data.createdAt).toBe(first.body.data.createdAt);

    const fetched = await request(app)
      .get('/api/v1/invites/trip/trip-sg-1')
      .set('Authorization', 'Bearer owner-jwt');
    expect(fetched.status).toBe(200);
    expect(fetched.body.data.token).toBe(rawToken);

    // 4. Another Trip Plan generates its own independent invite link
    const otherTrip = await request(app)
      .post('/api/v1/invites')
      .set('Authorization', 'Bearer owner-jwt')
      .send({ tripId: 'trip-jp-2' });
    expect(otherTrip.status).toBe(201);
    expect(otherTrip.body.data.token).not.toBe(rawToken);
    expect(otherTrip.body.data.tripId).toBe('trip-jp-2');

    // 5. Owner clicking their own invite link does NOT re-join or consume a use
    const ownerClick = await request(app)
      .post(`/api/v1/invites/${rawToken}/accept`)
      .set('Authorization', 'Bearer owner-jwt');
    expect(ownerClick.status).toBe(200);
    expect(ownerClick.body.data).toMatchObject({
      joined: false,
      alreadyMember: true,
      isOwner: true,
      role: 'owner',
      tripId: 'trip-sg-1',
    });

    // 6. Multiple guests can join the same trip with the SAME valid invite link, without duplicate joins
    const join1 = await request(app)
      .post(`/api/v1/invites/${rawToken}/accept`)
      .set('Authorization', 'Bearer guest-1-jwt');
    expect(join1.status).toBe(200);
    expect(join1.body.data).toMatchObject({
      joined: true,
      alreadyMember: false,
      isOwner: false,
      role: 'editor',
      tripId: 'trip-sg-1',
    });

    const join2 = await request(app)
      .post(`/api/v1/invites/${rawToken}/accept`)
      .set('Authorization', 'Bearer guest-2-jwt');
    expect(join2.status).toBe(200);
    expect(join2.body.data).toMatchObject({
      joined: true,
      alreadyMember: false,
      isOwner: false,
      role: 'editor',
      tripId: 'trip-sg-1',
    });

    const join1Again = await request(app)
      .post(`/api/v1/invites/${rawToken}/accept`)
      .set('Authorization', 'Bearer guest-1-jwt');
    expect(join1Again.status).toBe(200);
    expect(join1Again.body.data).toMatchObject({
      joined: false,
      alreadyMember: true,
      isOwner: false,
      role: 'editor',
      tripId: 'trip-sg-1',
    });

    expect(store.tripMembers.get('trip-sg-1')).toEqual(['uid-owner', 'uid-guest-1', 'uid-guest-2']);
    expect(store.tripMembers.get('trip-jp-2')).toEqual(['uid-owner']);
  });

  it('rejects expired 24-hour invites with exact friendly message and generates a fresh 24h link only after expiry', async () => {
    const store = new InMemoryInviteStore();
    const inviteService = new InviteService(store);
    const t0 = new Date('2026-12-10T00:00:00Z');
    const created = await inviteService.createInvite({
      tripId: 'trip-sg-1',
      requesterUid: 'uid-owner',
      now: t0,
    });
    expect(created.reused).toBe(false);

    // 12 hours later -> still within 24h -> reuses exact same link!
    const after12Hours = new Date(t0.getTime() + 12 * 60 * 60 * 1000);
    const reused = await inviteService.createInvite({
      tripId: 'trip-sg-1',
      requesterUid: 'uid-owner',
      now: after12Hours,
    });
    expect(reused.reused).toBe(true);
    expect(reused.token).toBe(created.token);
    expect(reused.expiresAt).toBe(created.expiresAt);

    // 25 hours later -> old link is expired with the exact friendly English message!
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
      message: EXPIRED_INVITE_MESSAGE,
    });

    // Owner clicking their own expired link still opens their trip without re-joining
    const ownerExpired = await inviteService.acceptInvite({
      token: created.token,
      userUid: 'uid-owner',
      userName: 'Maya Lin',
      now: after25Hours,
    });
    expect(ownerExpired).toMatchObject({
      joined: false,
      alreadyMember: true,
      isOwner: true,
      role: 'owner',
      tripId: 'trip-sg-1',
    });

    // Active invite lookup returns null after expiry
    const activeAfterExpiry = await inviteService.getActiveInvite({
      tripId: 'trip-sg-1',
      requesterUid: 'uid-owner',
      now: after25Hours,
    });
    expect(activeAfterExpiry).toBeNull();

    // Requesting an invite after 24h generates a brand-new token with a fresh 24h window!
    const regenerated = await inviteService.createInvite({
      tripId: 'trip-sg-1',
      requesterUid: 'uid-owner',
      now: after25Hours,
    });
    expect(regenerated.reused).toBe(false);
    expect(regenerated.token).not.toBe(created.token);
    expect(regenerated.createdAt).toBe(after25Hours.toISOString());
    expect(regenerated.expiresAt).toBe(
      new Date(after25Hours.getTime() + 24 * 60 * 60 * 1000).toISOString(),
    );
  });

  it('enforces owner-only permission on DELETE /api/v1/invites/trip/:tripId and invalidates existing invite links', async () => {
    const store = new InMemoryInviteStore();
    const inviteService = new InviteService(store);
    const app = createApp({
      tokenVerifier: async (token) => {
        if (token === 'owner-jwt') return { uid: 'uid-owner', name: 'Owner' };
        return { uid: 'uid-guest', name: 'Guest' };
      },
      inviteService,
    });

    const created = await request(app)
      .post('/api/v1/invites')
      .set('Authorization', 'Bearer owner-jwt')
      .send({ tripId: 'trip-sg-1' });
    expect(created.status).toBe(201);
    const rawToken = created.body.data.token as string;

    // Non-owner cannot revoke invite links
    const nonOwnerRevoke = await request(app)
      .delete('/api/v1/invites/trip/trip-sg-1')
      .set('Authorization', 'Bearer guest-jwt');
    expect(nonOwnerRevoke.status).toBe(403);

    // Owner revokes invite links when moving trip to trash
    const ownerRevoke = await request(app)
      .delete('/api/v1/invites/trip/trip-sg-1')
      .set('Authorization', 'Bearer owner-jwt');
    expect(ownerRevoke.status).toBe(200);
    expect(ownerRevoke.body.data.revokedCount).toBe(1);

    // Old invite link is now invalid
    const acceptRevoked = await request(app)
      .post(`/api/v1/invites/${rawToken}/accept`)
      .set('Authorization', 'Bearer guest-jwt');
    expect(acceptRevoked.status).toBe(404);
  });
});
