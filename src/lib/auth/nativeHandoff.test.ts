import { test } from "node:test";
import assert from "node:assert/strict";
import { randomBytes } from "node:crypto";
import {
  nativeCallbackUrl,
  openNativePayload,
  parseNativeKey,
  sealNativePayload,
  type NativeSessionPayload,
} from "./nativeHandoff";
import { bearerTokenFrom } from "./bearer";

const payload: NativeSessionPayload = {
  accessToken: "a.b.c",
  refreshToken: "refresh",
  expiresAt: 1_900_000_000,
  email: "user@example.com",
  supabaseUrl: "https://example.supabase.co",
  supabaseAnonKey: "anon",
};

test("parseNativeKey accepts exactly 32 base64url bytes", () => {
  const key = randomBytes(32);
  assert.deepEqual(parseNativeKey(key.toString("base64url")), key);
  assert.equal(parseNativeKey(randomBytes(16).toString("base64url")), null);
  assert.equal(parseNativeKey("not a key"), null);
  assert.equal(parseNativeKey(null), null);
});

test("sealed payload round-trips with the same key", () => {
  const key = randomBytes(32);
  assert.deepEqual(openNativePayload(sealNativePayload(payload, key), key), payload);
});

test("sealed payload can't be opened with a different key", () => {
  const sealed = sealNativePayload(payload, randomBytes(32));
  assert.throws(() => openNativePayload(sealed, randomBytes(32)));
});

test("sealed payload rejects tampering", () => {
  const key = randomBytes(32);
  const bytes = Buffer.from(sealNativePayload(payload, key), "base64url");
  bytes[14] ^= 0xff;
  assert.throws(() => openNativePayload(bytes.toString("base64url"), key));
});

test("nativeCallbackUrl targets the app's custom scheme", () => {
  const url = new URL(nativeCallbackUrl({ payload: "abc" }));
  assert.equal(url.protocol, "sundae:");
  assert.equal(url.searchParams.get("payload"), "abc");
  assert.equal(new URL(nativeCallbackUrl({ error: "x" })).searchParams.get("error"), "x");
});

test("bearerTokenFrom only accepts a JWT-shaped bearer token", () => {
  assert.equal(bearerTokenFrom("Bearer aaa.bbb.ccc"), "aaa.bbb.ccc");
  assert.equal(bearerTokenFrom("bearer aaa.bbb.ccc"), "aaa.bbb.ccc");
  assert.equal(bearerTokenFrom("Bearer nope"), null);
  assert.equal(bearerTokenFrom("Basic aaa.bbb.ccc"), null);
  assert.equal(bearerTokenFrom(null), null);
});
