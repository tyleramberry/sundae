import { createCipheriv, createDecipheriv, randomBytes } from "node:crypto";

// Native desktop sign-in handoff. The app opens /auth/native/start?key=<k>
// in an ephemeral browser session, the user signs in through the normal
// Google OAuth flow (so /auth/callback still stores their calendar tokens),
// and /auth/native/complete hands the session back through the app's
// `sundae://` callback URL. A custom URL scheme can be claimed by any local
// app, so the session is sealed with the app's one-time AES-256-GCM key: the
// callback URL alone is useless without the key the app never let leave the
// HTTPS request that started the flow.
export const NATIVE_KEY_COOKIE = "sundae_native_key";
export const NATIVE_KEY_COOKIE_PATH = "/auth/native";
export const NATIVE_KEY_MAX_AGE_SECONDS = 600;
export const NATIVE_CALLBACK_URL = "sundae://auth-callback";

export type NativeSessionPayload = {
  accessToken: string;
  refreshToken: string;
  expiresAt: number;
  email: string | null;
  supabaseUrl: string;
  supabaseAnonKey: string;
};

const BASE64URL_32_BYTES = /^[A-Za-z0-9_-]{43}$/;

export function parseNativeKey(value: string | null | undefined): Buffer | null {
  if (!value || !BASE64URL_32_BYTES.test(value)) return null;
  const key = Buffer.from(value, "base64url");
  return key.length === 32 ? key : null;
}

// Output is base64url(nonce[12] | ciphertext | tag[16]) -- the layout
// CryptoKit's AES.GCM.SealedBox(combined:) reads directly.
export function sealNativePayload(payload: NativeSessionPayload, key: Buffer): string {
  const nonce = randomBytes(12);
  const cipher = createCipheriv("aes-256-gcm", key, nonce);
  const ciphertext = Buffer.concat([
    cipher.update(JSON.stringify(payload), "utf8"),
    cipher.final(),
  ]);
  return Buffer.concat([nonce, ciphertext, cipher.getAuthTag()]).toString("base64url");
}

export function openNativePayload(sealed: string, key: Buffer): NativeSessionPayload {
  const combined = Buffer.from(sealed, "base64url");
  const nonce = combined.subarray(0, 12);
  const tag = combined.subarray(combined.length - 16);
  const ciphertext = combined.subarray(12, combined.length - 16);
  const decipher = createDecipheriv("aes-256-gcm", key, nonce);
  decipher.setAuthTag(tag);
  const plaintext = Buffer.concat([decipher.update(ciphertext), decipher.final()]);
  return JSON.parse(plaintext.toString("utf8")) as NativeSessionPayload;
}

export function nativeCallbackUrl(params: { payload?: string; error?: string }): string {
  const url = new URL(NATIVE_CALLBACK_URL);
  if (params.payload) url.searchParams.set("payload", params.payload);
  if (params.error) url.searchParams.set("error", params.error);
  return url.toString();
}
