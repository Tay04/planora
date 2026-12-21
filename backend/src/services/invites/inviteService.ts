import crypto from 'node:crypto';
import { FieldValue, Timestamp } from '@google-cloud/firestore';
import { getAdminFirestore } from '../../config/firebaseAdmin.js';
import { AppError } from '../../middleware/errorHandler.js';

export interface CreatedInvite {
  token: string;
  tripId: string;
  createdAt: string;
  expiresAt: string;
  maxUses: number;
  invitePath: string;
  reused: boolean;
}

export interface AcceptedInvite {
  joined: boolean;
  alreadyMember: boolean;
  isOwner: boolean;
  role: 'owner' | 'editor' | 'viewer';
  tripId: string;
  tripTitle: string;
}

export interface InviteStore {
  getActiveInvite(params: {
    tripId: string;
    requesterUid: string;
    now: Date;
  }): Promise<CreatedInvite | null>;

  getOrCreateInvite(params: {
    tripId: string;
    requesterUid: string;
    newToken: string;
    newTokenHash: string;
    now: Date;
    expiresAt: Date;
    maxUses: number;
  }): Promise<CreatedInvite>;

  acceptInvite(params: {
    tokenHash: string;
    userUid: string;
    userName: string;
    userInitials: string;
    now: Date;
  }): Promise<AcceptedInvite>;

  revokeTripInvites(params: {
    tripId: string;
    requesterUid: string;
  }): Promise<{ revokedCount: number }>;
}

const INVITE_TTL_MS = 24 * 60 * 60 * 1000; // 24 hours
const MAX_TRIP_MEMBERS = 10;
export const EXPIRED_INVITE_MESSAGE =
  'This invitation link has expired. Please request a new link from the trip owner.';

export function hashInviteToken(token: string): string {
  return crypto.createHash('sha256').update(token).digest('hex');
}

export function deriveInitials(name: string): string {
  const parts = name.trim().split(/\s+/).filter(Boolean);
  if (parts.length === 0) return 'TR';
  if (parts.length === 1) return parts[0]!.slice(0, 2).toUpperCase();
  return `${parts[0]![0]}${parts[parts.length - 1]![0]}`.toUpperCase();
}

function parseFirestoreDate(value: unknown): Date {
  if (value instanceof Timestamp) return value.toDate();
  if (value instanceof Date) return value;
  return new Date(String(value ?? 0));
}

/**
 * Production Firestore Admin SDK store enforcing atomic transactions on
 * `trip_invites/{tripId}`, `invites/{tokenHash}`, and `trips/{tripId}`.
 *
 * Each Trip Plan owns a single active 24-hour invite record in `trip_invites/{tripId}`
 * so refreshing, re-logging in, switching devices, or clicking Share/Invite repeatedly
 * always returns the exact same active link until the 24-hour window expires.
 */
export class FirestoreAdminInviteStore implements InviteStore {
  private _db() {
    const db = getAdminFirestore();
    if (!db) {
      throw new AppError(
        503,
        'FIREBASE_ADMIN_UNCONFIGURED',
        'Firebase Admin SDK credentials are required to issue or accept invite links.',
        true,
      );
    }
    return db;
  }

  async getActiveInvite(params: {
    tripId: string;
    requesterUid: string;
    now: Date;
  }): Promise<CreatedInvite | null> {
    const db = this._db();
    const tripSnap = await db.collection('trips').doc(params.tripId).get();
    if (!tripSnap.exists) {
      throw new AppError(404, 'TRIP_NOT_FOUND', 'Trip does not exist.');
    }

    const tripData = tripSnap.data() ?? {};
    const memberIds = Array.isArray(tripData.memberIds)
      ? (tripData.memberIds as string[])
      : [];
    if (!memberIds.includes(params.requesterUid)) {
      throw new AppError(
        403,
        'TRIP_ACCESS_DENIED',
        'Only existing trip members can view or generate an invite link.',
      );
    }
    const membersMap =
      typeof tripData.members === 'object' && tripData.members !== null
        ? (tripData.members as Record<string, { role?: string }>)
        : {};
    if (
      String(tripData.createdBy ?? '') !== params.requesterUid &&
      String(membersMap[params.requesterUid]?.role ?? '').toLowerCase() === 'viewer'
    ) {
      throw new AppError(
        403,
        'VIEWER_FORBIDDEN',
        'Viewers have read-only access and cannot manage trip invite links.',
      );
    }

    const activeSnap = await db.collection('trip_invites').doc(params.tripId).get();
    if (!activeSnap.exists) return null;

    const data = activeSnap.data() ?? {};
    const token = String(data.token ?? '').trim();
    const tokenHash = String(data.tokenHash ?? '').trim();
    const createdAt = parseFirestoreDate(data.createdAt);
    const expiresAt = parseFirestoreDate(data.expiresAt);
    const maxUses = Number(data.maxUses ?? MAX_TRIP_MEMBERS);

    if (!token || !tokenHash || Number.isNaN(expiresAt.getTime())) {
      return null;
    }
    if (params.now.getTime() >= expiresAt.getTime()) {
      return null;
    }

    // Verify backing invite doc is still valid and below its usage limit
    const inviteSnap = await db.collection('invites').doc(tokenHash).get();
    if (!inviteSnap.exists) return null;
    const inviteData = inviteSnap.data() ?? {};
    const usedCount = Number(inviteData.usedCount ?? 0);
    const backingMaxUses = Number(inviteData.maxUses ?? maxUses);
    if (usedCount >= backingMaxUses) return null;

    return {
      token,
      tripId: params.tripId,
      createdAt: Number.isNaN(createdAt.getTime())
        ? new Date(expiresAt.getTime() - INVITE_TTL_MS).toISOString()
        : createdAt.toISOString(),
      expiresAt: expiresAt.toISOString(),
      maxUses: backingMaxUses,
      invitePath: `/invite/${token}`,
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
    const db = this._db();
    const tripRef = db.collection('trips').doc(params.tripId);
    const activeRef = db.collection('trip_invites').doc(params.tripId);

    return db.runTransaction(async (tx) => {
      const tripSnap = await tx.get(tripRef);
      if (!tripSnap.exists) {
        throw new AppError(404, 'TRIP_NOT_FOUND', 'Trip does not exist.');
      }

      const tripData = tripSnap.data() ?? {};
      const memberIds = Array.isArray(tripData.memberIds)
        ? (tripData.memberIds as string[])
        : [];
      if (!memberIds.includes(params.requesterUid)) {
        throw new AppError(
          403,
          'TRIP_ACCESS_DENIED',
          'Only existing trip members can generate an invite link.',
        );
      }
      const membersMap =
        typeof tripData.members === 'object' && tripData.members !== null
          ? (tripData.members as Record<string, { role?: string }>)
          : {};
      if (
        String(tripData.createdBy ?? '') !== params.requesterUid &&
        String(membersMap[params.requesterUid]?.role ?? '').toLowerCase() === 'viewer'
      ) {
        throw new AppError(
          403,
          'VIEWER_FORBIDDEN',
          'Viewers have read-only access and cannot generate invite links.',
        );
      }

      const activeSnap = await tx.get(activeRef);
      if (activeSnap.exists) {
        const existing = activeSnap.data() ?? {};
        const existingToken = String(existing.token ?? '').trim();
        const existingHash = String(existing.tokenHash ?? '').trim();
        const existingCreatedAt = parseFirestoreDate(existing.createdAt);
        const existingExpiresAt = parseFirestoreDate(existing.expiresAt);
        const existingMaxUses = Number(existing.maxUses ?? MAX_TRIP_MEMBERS);

        if (
          existingToken &&
          existingHash &&
          !Number.isNaN(existingExpiresAt.getTime()) &&
          params.now.getTime() < existingExpiresAt.getTime()
        ) {
          const backingSnap = await tx.get(db.collection('invites').doc(existingHash));
          if (backingSnap.exists) {
            const backingData = backingSnap.data() ?? {};
            const usedCount = Number(backingData.usedCount ?? 0);
            const backingMaxUses = Number(backingData.maxUses ?? existingMaxUses);
            if (usedCount < backingMaxUses) {
              return {
                token: existingToken,
                tripId: params.tripId,
                createdAt: Number.isNaN(existingCreatedAt.getTime())
                  ? new Date(existingExpiresAt.getTime() - INVITE_TTL_MS).toISOString()
                  : existingCreatedAt.toISOString(),
                expiresAt: existingExpiresAt.toISOString(),
                maxUses: backingMaxUses,
                invitePath: `/invite/${existingToken}`,
                reused: true,
              };
            }
          }
        }
      }

      // No valid active link exists (first time or expired) -> atomically create a fresh 24h link
      const createdAtTs = Timestamp.fromDate(params.now);
      const expiresAtTs = Timestamp.fromDate(params.expiresAt);
      const invitePath = `/invite/${params.newToken}`;

      tx.set(db.collection('invites').doc(params.newTokenHash), {
        tripId: params.tripId,
        createdBy: params.requesterUid,
        maxUses: params.maxUses,
        usedCount: 0,
        createdAt: createdAtTs,
        expiresAt: expiresAtTs,
      });

      tx.set(activeRef, {
        tripId: params.tripId,
        token: params.newToken,
        tokenHash: params.newTokenHash,
        invitePath,
        createdBy: params.requesterUid,
        maxUses: params.maxUses,
        createdAt: createdAtTs,
        expiresAt: expiresAtTs,
      });

      return {
        token: params.newToken,
        tripId: params.tripId,
        createdAt: params.now.toISOString(),
        expiresAt: params.expiresAt.toISOString(),
        maxUses: params.maxUses,
        invitePath,
        reused: false,
      };
    });
  }

  async acceptInvite(params: {
    tokenHash: string;
    userUid: string;
    userName: string;
    userInitials: string;
    now: Date;
  }): Promise<AcceptedInvite> {
    const db = this._db();
    const inviteRef = db.collection('invites').doc(params.tokenHash);

    return db.runTransaction(async (tx) => {
      const inviteSnap = await tx.get(inviteRef);
      if (!inviteSnap.exists) {
        throw new AppError(404, 'INVITE_NOT_FOUND', 'This invite link is invalid.');
      }

      const invite = inviteSnap.data() ?? {};
      const expiresAt = parseFirestoreDate(invite.expiresAt);
      const maxUses = Number(invite.maxUses ?? MAX_TRIP_MEMBERS);
      const usedCount = Number(invite.usedCount ?? 0);

      const tripId = String(invite.tripId ?? '');
      const tripRef = db.collection('trips').doc(tripId);
      const tripSnap = await tx.get(tripRef);
      if (!tripSnap.exists) {
        throw new AppError(404, 'TRIP_NOT_FOUND', 'The invited trip no longer exists.');
      }

      const trip = tripSnap.data() ?? {};
      if (trip.status === 'trashed') {
        throw new AppError(410, 'INVITE_EXPIRED', EXPIRED_INVITE_MESSAGE);
      }
      const tripTitle = String(trip.title ?? 'Collaborative Trip');
      const createdBy = String(trip.createdBy ?? '');
      const memberIds = Array.isArray(trip.memberIds)
        ? (trip.memberIds as string[])
        : [];
      const existingMembersMap =
        typeof trip.members === 'object' && trip.members !== null
          ? (trip.members as Record<string, { role?: string; name?: string; initials?: string; photoUrl?: string }>)
          : {};

      // 1. Signed-in Trip Owner: never re-join, never mutate role/members, redirect directly.
      if (createdBy === params.userUid) {
        return {
          joined: false,
          alreadyMember: true,
          isOwner: true,
          role: 'owner',
          tripId,
          tripTitle,
        };
      }

      // 2. Existing member (Editor or Viewer): never duplicate join, redirect directly.
      if (memberIds.includes(params.userUid)) {
        const rawRole = String(existingMembersMap[params.userUid]?.role ?? 'editor').toLowerCase();
        const existingRole: 'editor' | 'viewer' = rawRole === 'viewer' ? 'viewer' : 'editor';
        return {
          joined: false,
          alreadyMember: true,
          isOwner: false,
          role: existingRole,
          tripId,
          tripTitle,
        };
      }

      // 3. First-time guest joining: enforce 24-hour validity & usage/member caps.
      if (Number.isNaN(expiresAt.getTime()) || params.now.getTime() >= expiresAt.getTime()) {
        throw new AppError(410, 'INVITE_EXPIRED', EXPIRED_INVITE_MESSAGE);
      }

      if (usedCount >= maxUses) {
        throw new AppError(
          409,
          'INVITE_LIMIT_REACHED',
          'This invite link has reached its maximum number of uses.',
        );
      }

      if (memberIds.length >= MAX_TRIP_MEMBERS) {
        throw new AppError(
          409,
          'TRIP_MEMBER_LIMIT_REACHED',
          `This trip already has the maximum of ${MAX_TRIP_MEMBERS} members.`,
        );
      }

      // Read user's latest profile photo & display name so collaborators immediately see it.
      let resolvedName = params.userName;
      let resolvedPhotoUrl: string | undefined;
      try {
        const userSnap = await tx.get(db.collection('users').doc(params.userUid));
        if (userSnap.exists) {
          const userData = userSnap.data() ?? {};
          const profileName = String(userData.displayName ?? '').trim();
          const profilePhoto = String(userData.photoUrl ?? '').trim();
          if (profileName) resolvedName = profileName;
          if (profilePhoto) resolvedPhotoUrl = profilePhoto;
        }
      } catch {
        // Non-fatal: fall back to Auth token display name.
      }

      const updatedMemberIds = [...memberIds, params.userUid];
      const membersMap: Record<string, unknown> = { ...existingMembersMap };

      membersMap[params.userUid] = {
        name: resolvedName,
        initials: deriveInitials(resolvedName),
        role: 'editor',
        ...(resolvedPhotoUrl ? { photoUrl: resolvedPhotoUrl } : {}),
      };

      tx.update(tripRef, {
        memberIds: updatedMemberIds,
        members: membersMap,
        updatedAt: FieldValue.serverTimestamp(),
      });
      tx.update(inviteRef, {
        usedCount: usedCount + 1,
      });

      return {
        joined: true,
        alreadyMember: false,
        isOwner: false,
        role: 'editor',
        tripId,
        tripTitle,
      };
    });
  }

  async revokeTripInvites(params: {
    tripId: string;
    requesterUid: string;
  }): Promise<{ revokedCount: number }> {
    const db = this._db();
    const tripSnap = await db.collection('trips').doc(params.tripId).get();
    if (!tripSnap.exists) {
      throw new AppError(404, 'TRIP_NOT_FOUND', 'Trip does not exist.');
    }
    const tripData = tripSnap.data() ?? {};
    if (String(tripData.createdBy ?? '') !== params.requesterUid) {
      throw new AppError(
        403,
        'OWNER_ONLY',
        'Only the trip owner can revoke invite links or trash this trip.',
      );
    }

    const invitesSnap = await db
      .collection('invites')
      .where('tripId', '==', params.tripId)
      .get();
    const batch = db.batch();
    batch.delete(db.collection('trip_invites').doc(params.tripId));
    for (const doc of invitesSnap.docs) {
      batch.delete(doc.ref);
    }
    await batch.commit();
    return { revokedCount: invitesSnap.size };
  }
}

/**
 * Invite Service managing one persistent 24-hour invite link per Trip Plan.
 * Reuses the active link while within 24 hours; only generates a fresh link after expiry.
 */
export class InviteService {
  constructor(private readonly store: InviteStore = new FirestoreAdminInviteStore()) {}

  async getActiveInvite(params: {
    tripId: string;
    requesterUid: string;
    now?: Date;
  }): Promise<CreatedInvite | null> {
    return this.store.getActiveInvite({
      tripId: params.tripId,
      requesterUid: params.requesterUid,
      now: params.now ?? new Date(),
    });
  }

  async createInvite(params: {
    tripId: string;
    requesterUid: string;
    maxUses?: number;
    now?: Date;
  }): Promise<CreatedInvite> {
    const now = params.now ?? new Date();
    const expiresAt = new Date(now.getTime() + INVITE_TTL_MS);
    const maxUses = Math.min(Math.max(params.maxUses ?? MAX_TRIP_MEMBERS, 1), MAX_TRIP_MEMBERS);
    const newToken = crypto.randomBytes(24).toString('base64url');
    const newTokenHash = hashInviteToken(newToken);

    return this.store.getOrCreateInvite({
      tripId: params.tripId,
      requesterUid: params.requesterUid,
      newToken,
      newTokenHash,
      now,
      expiresAt,
      maxUses,
    });
  }

  async acceptInvite(params: {
    token: string;
    userUid: string;
    userName?: string;
    userEmail?: string;
    now?: Date;
  }): Promise<AcceptedInvite> {
    const cleanToken = params.token.trim();
    if (cleanToken.length < 12) {
      throw new AppError(400, 'INVALID_INVITE_TOKEN', 'Invite token format is invalid.');
    }
    const tokenHash = hashInviteToken(cleanToken);
    const displayName =
      params.userName?.trim() ||
      params.userEmail?.split('@')[0] ||
      'Companion';

    return this.store.acceptInvite({
      tokenHash,
      userUid: params.userUid,
      userName: displayName,
      userInitials: deriveInitials(displayName),
      now: params.now ?? new Date(),
    });
  }

  async revokeTripInvites(params: {
    tripId: string;
    requesterUid: string;
  }): Promise<{ revokedCount: number }> {
    return this.store.revokeTripInvites(params);
  }
}
