export interface MotherNotesToken {
  userId: string;
  moduleId: number;
  kind: 'file' | 'image';
  expiresAt: number;
}

const encoder = new TextEncoder();
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

async function mac(secret: string, message: string): Promise<string> {
  const key = await crypto.subtle.importKey('raw', encoder.encode(secret),
    { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const signature = new Uint8Array(await crypto.subtle.sign(
    'HMAC', key, encoder.encode(message)));
  return Array.from(signature, (byte) => byte.toString(16).padStart(2, '0')).join('');
}

function equalHex(a: string, b: string): boolean {
  if (a.length !== b.length || a.length !== 64) return false;
  let diff = 0;
  for (let index = 0; index < a.length; index++) {
    diff |= a.charCodeAt(index) ^ b.charCodeAt(index);
  }
  return diff === 0;
}

export async function signMotherNotesToken(
  payload: MotherNotesToken, secret: string,
): Promise<string> {
  if (secret.length < 32) throw new Error('invalid_signing_secret');
  const encoded = btoa(JSON.stringify(payload)).replaceAll('+', '-')
    .replaceAll('/', '_').replace(/=+$/, '');
  return `${encoded}.${await mac(secret, encoded)}`;
}

export async function verifyMotherNotesToken(
  token: string, secret: string, nowSeconds: number,
): Promise<MotherNotesToken | null> {
  if (secret.length < 32 || token.length > 1000) return null;
  const parts = /^([A-Za-z0-9_-]+)\.([a-f0-9]{64})$/.exec(token);
  if (!parts || !equalHex(await mac(secret, parts[1]), parts[2])) return null;
  let payload: unknown;
  try {
    const raw = parts[1].replaceAll('-', '+').replaceAll('_', '/');
    payload = JSON.parse(atob(raw));
  } catch {
    return null;
  }
  if (typeof payload !== 'object' || payload === null) return null;
  const value = payload as Partial<MotherNotesToken>;
  if (typeof value.userId !== 'string' || !uuid.test(value.userId) ||
      !Number.isSafeInteger(value.moduleId) || (value.moduleId ?? 0) <= 0 ||
      (value.kind !== 'file' && value.kind !== 'image') ||
      !Number.isSafeInteger(value.expiresAt) ||
      (value.expiresAt ?? 0) <= nowSeconds ||
      (value.expiresAt ?? 0) > nowSeconds + 60) return null;
  return value as MotherNotesToken;
}
