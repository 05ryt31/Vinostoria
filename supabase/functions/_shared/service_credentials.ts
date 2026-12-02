import { timingSafeEqual } from "node:crypto";

const encoder = new TextEncoder();

export function serviceCredentials(
  request: Request,
): Record<string, string> | null {
  const secret = defaultSecret();
  if (secret && sameKey(request.headers.get("apikey"), secret)) {
    return { apikey: secret };
  }
  const legacyKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (legacyKey) {
    const authorization = `Bearer ${legacyKey}`;
    if (sameKey(request.headers.get("authorization"), authorization)) {
      return { apikey: legacyKey, authorization };
    }
  }
  return null;
}

function defaultSecret(): string | null {
  const configured = Deno.env.get("SUPABASE_SECRET_KEYS");
  if (!configured) return null;
  try {
    const keys: unknown = JSON.parse(configured);
    if (
      keys && typeof keys === "object" && "default" in keys &&
      typeof keys.default === "string" && keys.default.startsWith("sb_secret_")
    ) {
      return keys.default;
    }
  } catch {
    return null;
  }
  return null;
}

function sameKey(provided: string | null, expected: string): boolean {
  if (!provided) return false;
  const receivedBytes = encoder.encode(provided);
  const expectedBytes = encoder.encode(expected);
  return receivedBytes.length === expectedBytes.length &&
    timingSafeEqual(receivedBytes, expectedBytes);
}
