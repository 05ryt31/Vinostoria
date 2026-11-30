type WineLabel = {
  label_lines: string[];
  label_vintage: number | null;
};

type WineLabelRequest = {
  attemptID: string;
  label: WineLabel;
};

const bodyLimit = 64 * 1024;
const encoder = new TextEncoder();
const decoder = new TextDecoder("utf-8", { fatal: true });

Deno.serve(async (request) => {
  if (request.method !== "POST") {
    return failure(405, "method_not_allowed", { allow: "POST" });
  }

  const authorization = request.headers.get("authorization");
  if (
    !authorization || !/^Bearer [\w-]+\.[\w-]+\.[\w-]+$/i.test(authorization)
  ) {
    return failure(401, "authentication_required");
  }

  let input: WineLabelRequest | null;
  try {
    input = parseLabelRequest(await readBoundedJSON(request));
  } catch (error) {
    return error instanceof RangeError
      ? failure(413, "label_too_large")
      : failure(400, "invalid_label");
  }
  if (!input) {
    return failure(400, "invalid_label");
  }

  const project = Deno.env.get("SUPABASE_URL");
  const publishableKey = namedProjectKey(
    "SUPABASE_PUBLISHABLE_KEYS",
    "sb_publishable_",
  ) || Deno.env.get("SUPABASE_PUBLISHABLE_KEY") ||
    Deno.env.get("SUPABASE_ANON_KEY");
  const serviceHeaders = scanAttemptServiceHeaders();
  if (!project || !publishableKey || !serviceHeaders) {
    return failure(502, "match_unavailable");
  }

  const upstreamOptions: RequestInit = {
    redirect: "error",
    signal: request.signal,
  };
  const callerHeaders = { authorization, apikey: publishableKey };

  try {
    const user = await fetch(new URL("/auth/v1/user", project), {
      ...upstreamOptions,
      headers: callerHeaders,
    });
    if (user.status === 401 || user.status === 403) {
      return failure(user.status, "authentication_required");
    }
    if (!user.ok) {
      return failure(502, "match_unavailable");
    }
    const userID = authenticatedUserID(await user.json());
    if (!userID) {
      return failure(403, "authentication_required");
    }

    const match = await fetch(
      new URL("/rest/v1/rpc/match_wine_label_v2", project),
      {
        ...upstreamOptions,
        method: "POST",
        headers: {
          ...callerHeaders,
          "content-type": "application/json",
        },
        body: JSON.stringify(input.label),
      },
    );
    if (match.status === 401 || match.status === 403) {
      return failure(match.status, "authentication_required");
    }
    if (!match.ok) {
      return failure(502, "match_unavailable");
    }
    const matches = await match.text();

    const attempts = new URL("/rest/v1/scan_attempts", project);
    attempts.searchParams.set("on_conflict", "user_id,attempt_id");
    const accepted = await fetch(attempts, {
      ...upstreamOptions,
      method: "POST",
      headers: {
        ...serviceHeaders,
        "content-type": "application/json",
        prefer: "resolution=ignore-duplicates,return=minimal",
      },
      body: JSON.stringify({ user_id: userID, attempt_id: input.attemptID }),
    });
    if (!accepted.ok) {
      return failure(502, "match_unavailable");
    }

    return new Response(matches, {
      headers: {
        "content-type": "application/json",
        "cache-control": "no-store",
      },
    });
  } catch {
    return failure(502, "match_unavailable");
  }
});

async function readBoundedJSON(request: Request): Promise<unknown> {
  if (Number(request.headers.get("content-length")) > bodyLimit) {
    throw new RangeError();
  }
  const reader = request.body?.getReader();
  if (!reader) {
    throw new SyntaxError();
  }
  const bytes = new Uint8Array(bodyLimit);
  let length = 0;
  try {
    for (;;) {
      const { done, value } = await reader.read();
      if (done) break;
      if (value.byteLength > bodyLimit - length) {
        await reader.cancel();
        throw new RangeError();
      }
      bytes.set(value, length);
      length += value.byteLength;
    }
  } finally {
    reader.releaseLock();
  }
  return JSON.parse(decoder.decode(bytes.subarray(0, length)));
}

function parseLabelRequest(value: unknown): WineLabelRequest | null {
  if (
    typeof value !== "object" || value === null || !("label_lines" in value) ||
    !("attempt_id" in value) || !isUUID(value.attempt_id)
  ) {
    return null;
  }
  const lines = value.label_lines;
  if (
    !Array.isArray(lines) || lines.length < 1 || lines.length > 32 ||
    !lines.every(isLabelLine)
  ) {
    return null;
  }

  const vintage = "label_vintage" in value ? value.label_vintage : null;
  if (
    vintage != null && (
      typeof vintage !== "number" || !Number.isInteger(vintage) ||
      vintage < 1800 || vintage > 2099
    )
  ) {
    return null;
  }

  return {
    attemptID: value.attempt_id,
    label: { label_lines: lines, label_vintage: vintage ?? null },
  };
}

function authenticatedUserID(value: unknown): string | null {
  if (
    typeof value !== "object" || value === null || !("role" in value) ||
    value.role !== "authenticated" || !("id" in value) || !isUUID(value.id)
  ) {
    return null;
  }
  return value.id;
}

function isUUID(value: unknown): value is string {
  return typeof value === "string" &&
    /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i
      .test(value);
}

function isLabelLine(line: unknown): line is string {
  return typeof line === "string" && line.isWellFormed() &&
    !line.includes("\0") &&
    encoder.encode(line).byteLength <= 480 && [...line].length <= 160;
}

function namedProjectKey(name: string, prefix: string): string | undefined {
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

function scanAttemptServiceHeaders(): Record<string, string> | undefined {
  const secret = namedProjectKey("SUPABASE_SECRET_KEYS", "sb_secret_");
  if (secret) return { apikey: secret };
  const roleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (roleKey) {
    return { apikey: roleKey, authorization: `Bearer ${roleKey}` };
  }
}

function failure(
  status: number,
  error: string,
  headers: Record<string, string> = {},
): Response {
  return Response.json({ error }, {
    status,
    headers: { ...headers, "cache-control": "no-store" },
  });
}
