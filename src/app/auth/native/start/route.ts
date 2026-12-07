import { NextResponse, type NextRequest } from "next/server";
import {
  NATIVE_KEY_COOKIE,
  NATIVE_KEY_COOKIE_PATH,
  NATIVE_KEY_MAX_AGE_SECONDS,
  parseNativeKey,
} from "@/lib/auth/nativeHandoff";

// Entry point for the native desktop app's sign-in (see nativeHandoff.ts).
// Holds the app's one-time key in a short-lived cookie scoped to
// /auth/native, then runs the same Google sign-in the web app uses, landing
// on /auth/native/complete afterwards.
export async function GET(request: NextRequest) {
  const { searchParams, origin } = request.nextUrl;
  const key = searchParams.get("key");

  if (!parseNativeKey(key)) {
    return NextResponse.json({ error: "Missing or invalid `key`." }, { status: 400 });
  }

  const login = new URL("/login", origin);
  login.searchParams.set("auto", "google");
  login.searchParams.set("next", "/auth/native/complete");

  const response = NextResponse.redirect(login);
  response.cookies.set(NATIVE_KEY_COOKIE, key!, {
    httpOnly: true,
    secure: request.nextUrl.protocol === "https:",
    sameSite: "lax",
    path: NATIVE_KEY_COOKIE_PATH,
    maxAge: NATIVE_KEY_MAX_AGE_SECONDS,
  });
  return response;
}
