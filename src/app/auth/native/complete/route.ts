import { NextResponse, type NextRequest } from "next/server";
import { createClient } from "@/lib/supabase/server";
import {
  NATIVE_KEY_COOKIE,
  NATIVE_KEY_COOKIE_PATH,
  nativeCallbackUrl,
  parseNativeKey,
  sealNativePayload,
} from "@/lib/auth/nativeHandoff";

// Second half of the native sign-in handoff (see nativeHandoff.ts):
// /auth/callback has already exchanged the OAuth code and stored the
// Google tokens, so this only seals the resulting Supabase session with the
// app's one-time key and redirects to the app's callback URL.
export async function GET(request: NextRequest) {
  const key = parseNativeKey(request.cookies.get(NATIVE_KEY_COOKIE)?.value);

  const finish = (params: { payload?: string; error?: string }) => {
    const response = NextResponse.redirect(nativeCallbackUrl(params));
    response.cookies.set(NATIVE_KEY_COOKIE, "", { path: NATIVE_KEY_COOKIE_PATH, maxAge: 0 });
    return response;
  };

  if (!key) return finish({ error: "expired" });

  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  const {
    data: { session },
  } = await supabase.auth.getSession();

  if (!user || !session || session.user.id !== user.id) {
    return finish({ error: "not_signed_in" });
  }

  const payload = sealNativePayload(
    {
      accessToken: session.access_token,
      refreshToken: session.refresh_token,
      expiresAt: session.expires_at ?? Math.floor(Date.now() / 1000) + 3600,
      email: user.email ?? null,
      supabaseUrl: process.env.NEXT_PUBLIC_SUPABASE_URL!,
      supabaseAnonKey: process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY!,
    },
    key,
  );
  return finish({ payload });
}
