// Parses an `Authorization: Bearer <token>` header. Only a JWT-shaped token
// (three base64url segments) counts, so a malformed header falls through to
// the normal cookie session instead of failing the request outright.
const JWT_SHAPE = /^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/;

export function bearerTokenFrom(header: string | null | undefined): string | null {
  if (!header) return null;
  const match = /^Bearer\s+(\S+)$/i.exec(header.trim());
  if (!match) return null;
  return JWT_SHAPE.test(match[1]) ? match[1] : null;
}
