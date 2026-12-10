import { cert, getApps, initializeApp, type App } from 'firebase-admin/app';
import { getAuth, type DecodedIdToken } from 'firebase-admin/auth';

export interface VerifiedUser {
  uid: string;
  email?: string;
  name?: string;
}

export type TokenVerifier = (idToken: string) => Promise<VerifiedUser>;

let cachedApp: App | null = null;

/**
 * Lazily initializes Firebase Admin SDK when service account credentials exist.
 * Returns null safely in local dev/CI without crashing if keys are not configured yet.
 */
export function getFirebaseAdminApp(): App | null {
  if (cachedApp) return cachedApp;
  const existing = getApps();
  if (existing.length > 0) {
    cachedApp = existing[0] ?? null;
    return cachedApp;
  }

  const projectId = process.env.FIREBASE_PROJECT_ID?.trim();
  const clientEmail = process.env.FIREBASE_CLIENT_EMAIL?.trim();
  const privateKey = process.env.FIREBASE_PRIVATE_KEY?.trim()
    .replace(/^["']|["']$/g, '')
    .replace(/\\n/g, '\n');

  if (!projectId || !clientEmail || !privateKey) {
    return null;
  }

  cachedApp = initializeApp({
    credential: cert({ projectId, clientEmail, privateKey }),
  });
  return cachedApp;
}

/**
 * Default Firebase ID token verifier using firebase-admin.
 */
export async function defaultFirebaseTokenVerifier(
  idToken: string,
): Promise<VerifiedUser> {
  const app = getFirebaseAdminApp();
  if (!app) {
    throw new Error('FIREBASE_ADMIN_UNCONFIGURED');
  }
  const decoded: DecodedIdToken = await getAuth(app).verifyIdToken(idToken);
  return {
    uid: decoded.uid,
    email: decoded.email,
    name: typeof decoded.name === 'string' ? decoded.name : undefined,
  };
}
