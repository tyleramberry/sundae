import { createServerClient } from "@supabase/ssr";
import { createClient as createSupabaseClient } from "@supabase/supabase-js";
import { cookies, headers } from "next/headers";
import { bearerTokenFrom } from "@/lib/auth/bearer";

// Never used to refresh: the native client refreshes its own session before
// its access token expires, and an expired token should fail as a 401 the
// client retries after refreshing -- not silently rotate the client's real
// refresh token out from under it.
const NATIVE_PLACEHOLDER_REFRESH_TOKEN = "native-client";

export async function createClient() {
  const bearer = bearerTokenFrom((await headers()).get("authorization"));
  if (bearer) return createBearerClient(bearer);

  const cookieStore = await cookies();

  return createServerClient(
    process.env.NEXT_PUBLIC_SUPABASE_URL!,
    process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY!,
    {
      cookies: {
        getAll() {
          return cookieStore.getAll();
        },
        setAll(cookiesToSet) {
          try {
            cookiesToSet.forEach(({ name, value, options }) =>
              cookieStore.set(name, value, options),
            );
          } catch {
            // The `setAll` method was called from a Server Component.
            // This can be ignored if you have middleware refreshing
            // user sessions.
          }
        },
      },
    },
  );
}

// The native desktop app sends `Authorization: Bearer <supabase access
// token>` instead of session cookies. setSession validates the token with
// Supabase Auth, so `auth.getUser()` and RLS behave exactly as they do for a
// cookie session; an invalid or expired token leaves the client signed out
// and routes answer 401 like any other unauthenticated request.
async function createBearerClient(accessToken: string) {
  const supabase = createSupabaseClient(
    process.env.NEXT_PUBLIC_SUPABASE_URL!,
    process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY!,
    {
      auth: {
        persistSession: false,
        autoRefreshToken: false,
        detectSessionInUrl: false,
      },
    },
  );
  try {
    await supabase.auth.setSession({
      access_token: accessToken,
      refresh_token: NATIVE_PLACEHOLDER_REFRESH_TOKEN,
    });
  } catch (error) {
    // auth-js throws (rather than returning an error) on a token it can't
    // decode; that's still just "not signed in".
    console.warn("[supabase/server] rejected bearer token:", error);
  }
  return supabase;
}
