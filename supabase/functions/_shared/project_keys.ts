export function namedProjectKey(
  name: string,
  prefix: string,
): string | undefined {
  const named = Deno.env.get(name);
  if (!named) return undefined;
  try {
    const keys: unknown = JSON.parse(named);
    if (
      typeof keys === "object" && keys !== null && "default" in keys &&
      typeof keys.default === "string" && keys.default.startsWith(prefix)
    ) {
      return keys.default;
    }
  } catch {
    return undefined;
  }
}

export function publishableProjectKey(): string | undefined {
  return namedProjectKey("SUPABASE_PUBLISHABLE_KEYS", "sb_publishable_") ||
    Deno.env.get("SUPABASE_PUBLISHABLE_KEY") ||
    Deno.env.get("SUPABASE_ANON_KEY");
}

export function serviceRoleHeaders(): Record<string, string> | undefined {
  const secret = namedProjectKey("SUPABASE_SECRET_KEYS", "sb_secret_");
  if (secret) return { apikey: secret };
  const roleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (roleKey) {
    return { apikey: roleKey, authorization: `Bearer ${roleKey}` };
  }
}
