import { Firestore } from '@google-cloud/firestore';
import { cert, getApps, initializeApp, type App } from 'firebase-admin/app';
import { getAuth, type DecodedIdToken } from 'firebase-admin/auth';
import { GoogleAuth, JWT } from 'google-auth-library';

export interface VerifiedUser {
  uid: string;
  email?: string;
  name?: string;
  emailVerified?: boolean;
}

export type TokenVerifier = (idToken: string) => Promise<VerifiedUser>;

let cachedApp: App | null = null;
let cachedFirestore: Firestore | null = null;

function readServiceAccountFromEnv(): {
  projectId: string;
  clientEmail: string;
  privateKey: string;
} | null {
  const projectId = process.env.FIREBASE_PROJECT_ID?.trim();
  const clientEmail = process.env.FIREBASE_CLIENT_EMAIL?.trim();
  const privateKey = process.env.FIREBASE_PRIVATE_KEY?.trim()
    .replace(/^["']|["']$/g, '')
    .replace(/\\n/g, '\n');

  if (!projectId || !clientEmail || !privateKey) {
    return null;
  }
  return { projectId, clientEmail, privateKey };
}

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

  const sa = readServiceAccountFromEnv();
  if (!sa) {
    return null;
  }

  cachedApp = initializeApp({
    credential: cert(sa),
  });
  return cachedApp;
}

/**
 * Lazily creates a Cloud Firestore Admin client configured with `GoogleAuth` +
 * `JWT` (`auth` option) instead of the deprecated `credentials` option passed
 * internally by `firebase-admin/firestore`'s `getFirestore(app)`.
 */
export function getAdminFirestore(): Firestore | null {
  if (cachedFirestore) return cachedFirestore;
  const sa = readServiceAccountFromEnv();
  if (!sa) {
    return null;
  }

  const jwtClient = new JWT({
    email: sa.clientEmail,
    key: sa.privateKey,
    scopes: ['https://www.googleapis.com/auth/datastore'],
  });
  const auth = new GoogleAuth({
    authClient: jwtClient,
    projectId: sa.projectId,
  });

  // Pass `auth` via GoogleAuth constructor so google-gax / google-auth-library
  // never receive the deprecated `credentials` option.
  cachedFirestore = new Firestore({
    projectId: sa.projectId,
    auth,
  } as ConstructorParameters<typeof Firestore>[0]);
  return cachedFirestore;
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
    emailVerified: decoded.email_verified === true,
  };
}
