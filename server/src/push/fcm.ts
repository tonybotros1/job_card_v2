import { config } from '../config.js';
import { googleAccessToken, loadServiceAccount, type ServiceAccount } from '../google/auth.js';

/**
 * Push notifications through Firebase Cloud Messaging (the only way to reach an
 * Android phone whose app is closed). The server signs in with a service
 * account that may do nothing but send messages; without its key file
 * (FCM_SERVICE_ACCOUNT_FILE) push is simply off and everything else works.
 */
const SCOPE = 'https://www.googleapis.com/auth/firebase.messaging';

export interface PushMessage {
  title: string;
  body: string;
  /** Small values the app reads when the notification is tapped. Strings only. */
  data: Record<string, string>;
}

/** `dead`: the phone no longer has this token (app removed, signed in elsewhere …). */
export type PushResult = 'sent' | 'dead' | 'failed';

/** The Android notification channel the app creates at start-up. */
export const ANDROID_CHANNEL = 'cards';

const serviceAccount = () => loadServiceAccount(config.fcmServiceAccountFile, 'Push');
const accessToken = (account: ServiceAccount) => googleAccessToken(account, SCOPE);

export async function pushEnabled(): Promise<boolean> {
  return (await serviceAccount()) !== null;
}

/** What is sent to Google for one phone. */
export function fcmBody(deviceToken: string, message: PushMessage) {
  return {
    message: {
      token: deviceToken,
      notification: { title: message.title, body: message.body },
      data: message.data,
      android: {
        priority: 'HIGH',
        notification: { channel_id: ANDROID_CHANNEL, sound: 'default' },
      },
    },
  };
}

/** Sends one notification to one phone. Never throws. */
export async function sendPush(deviceToken: string, message: PushMessage): Promise<PushResult> {
  try {
    const sa = await serviceAccount();
    if (!sa) return 'failed';
    const response = await fetch(`https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`, {
      method: 'POST',
      headers: { authorization: `Bearer ${await accessToken(sa)}`, 'content-type': 'application/json' },
      body: JSON.stringify(fcmBody(deviceToken, message)),
      signal: AbortSignal.timeout(15_000),
    });
    if (response.ok) return 'sent';
    const text = await response.text();
    // Only these two mean "this phone is gone". Anything else (a bad message, a
    // Google outage) must not cost a working phone its notifications.
    if (response.status === 404 || text.includes('UNREGISTERED') || text.includes('SENDER_ID_MISMATCH')) return 'dead';
    console.warn(`Push refused (${response.status}): ${text.slice(0, 300)}`);
    return 'failed';
  } catch (error) {
    console.warn(`Push failed: ${(error as Error).message}`);
    return 'failed';
  }
}
