import crypto from 'node:crypto';
import { FieldValue, Timestamp, getFirestore } from 'firebase-admin/firestore';
import { getFirebaseAdminApp } from '../../config/firebaseAdmin.js';
import { AppError } from '../../middleware/errorHandler.js';

export interface CreatedInvite {
  token: string;
  tripId: string;
  expiresAt: string;
  maxUses: number;
  invitePath: string;
}

export interface AcceptedInvite {
  joined: boolean;
  alreadyMember: boolean;
  tripId: string;
  tripTitle: string;
}

export interface InviteStore {
  createInvite(params: {
    tripId: string;
    requesterUid: string;
    tokenHash: string;
    expiresAt: Date;
    maxUses: number;
  }): Promise<void>;

  acceptInvite(params: {
    tokenHash: string;
    userUid: string;
    userName: string;
    userInitials: string;
    now: Date;
  }): Promise<AcceptedInvite>;
}

const INVITE_TTL_MS = 24 * 60 * 60 * 1000; // 24 hours
const MAX_TRIP_MEMBERS = 10;

export function hashInviteToken(token: string): string {
  return crypto.createHash('sha256').update(token).digest('hex');
}

export function deriveInitials(name: string): string {
  const parts = name.trim().split(/\s+/).filter(Boolean);
  if (parts.length === 0) return 'TR';
  if (parts.length === 1) return parts[0]!.slice(0, 2).toUpperCase();
  return `${parts[0]![0]}${parts[parts.length - 1]![0]}`.toUpperCase();
}

/**
 * Production Firestore Admin SDK store enforcing atomic transactions on
 * `invites/{tokenHash}` and `trips/{tripId}`.
 */
export class FirestoreAdminInviteStore implements InviteStore {
  private _db() {
    const app = getFirebaseAdminApp();
    if (!app) {
      throw new AppError(
        503,
        'FIREBASE_ADMIN_UNCONFIGURED',
        'Firebase Admin SDK credentials are required to issue or accept invite links.',
        true,
      );
    }
    return getFirestore(app);
  }

  async createInvite(params: {
    tripId: string;
    requesterUid: string;
    tokenHash: string;
    expiresAt: Date;
    maxUses: number;
  }): Promise<void> {
    const db = this._db();
    const tripRef = db.collection('trips').doc(params.tripId);
    const tripSnap = await tripRef.get();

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

    await db.collection('invites').doc(params.tokenHash).set({
      tripId: params.tripId,
      createdBy: params.requesterUid,
      maxUses: params.maxUses,
      usedCount: 0,
      expiresAt: Timestamp.fromDate(params.expiresAt),
      createdAt: FieldValue.serverTimestamp(),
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
      const expiresAt =
        invite.expiresAt instanceof Timestamp
          ? invite.expiresAt.toDate()
          : new Date(String(invite.expiresAt ?? 0));

      if (params.now.getTime() >= expiresAt.getTime()) {
        throw new AppError(
          410,
          'INVITE_EXPIRED',
          'This 24-hour invite link has expired. Ask the trip owner for a new link.',
        );
      }

      const maxUses = Number(invite.maxUses ?? MAX_TRIP_MEMBERS);
      const usedCount = Number(invite.usedCount ?? 0);
      if (usedCount >= maxUses) {
        throw new AppError(
          409,
          'INVITE_LIMIT_REACHED',
          'This invite link has reached its maximum number of uses.',
        );
      }

      const tripId = String(invite.tripId ?? '');
      const tripRef = db.collection('trips').doc(tripId);
      const tripSnap = await tx.get(tripRef);
      if (!tripSnap.exists) {
        throw new AppError(404, 'TRIP_NOT_FOUND', 'The invited trip no longer exists.');
      }

      const trip = tripSnap.data() ?? {};
      const tripTitle = String(trip.title ?? 'Collaborative Trip');
      const memberIds = Array.isArray(trip.memberIds)
        ? (trip.memberIds as string[])
        : [];

      if (memberIds.includes(params.userUid)) {
        return {
          joined: true,
          alreadyMember: true,
          tripId,
          tripTitle,
        };
      }

      if (memberIds.length >= MAX_TRIP_MEMBERS) {
        throw new AppError(
          409,
          'TRIP_MEMBER_LIMIT_REACHED',
          `This trip already has the maximum of ${MAX_TRIP_MEMBERS} members.`,
        );
      }

      const updatedMemberIds = [...memberIds, params.userUid];
      const membersMap =
        typeof trip.members === 'object' && trip.members !== null
          ? { ...(trip.members as Record<string, unknown>) }
          : {};

      membersMap[params.userUid] = {
        name: params.userName,
        initials: params.userInitials,
        role: 'editor',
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
        tripId,
        tripTitle,
      };
    });
  }
}

/**
 * Invite Service generating cryptographically random 24-hour invite tokens
 * and storing only SHA-256 hashes.
 */
export class InviteService {
  constructor(private readonly store: InviteStore = new FirestoreAdminInviteStore()) {}

  async createInvite(params: {
    tripId: string;
    requesterUid: string;
    maxUses?: number;
    now?: Date;
  }): Promise<CreatedInvite> {
    const now = params.now ?? new Date();
    const expiresAt = new Date(now.getTime() + INVITE_TTL_MS);
    const maxUses = Math.min(Math.max(params.maxUses ?? MAX_TRIP_MEMBERS, 1), MAX_TRIP_MEMBERS);
    const token = crypto.randomBytes(24).toString('base64url');
    const tokenHash = hashInviteToken(token);

    await this.store.createInvite({
      tripId: params.tripId,
      requesterUid: params.requesterUid,
      tokenHash,
      expiresAt,
      maxUses,
    });

    return {
      token,
      tripId: params.tripId,
      expiresAt: expiresAt.toISOString(),
      maxUses,
      invitePath: `/invite/${token}`,
    };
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
}
