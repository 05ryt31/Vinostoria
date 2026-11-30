type WineLabel = {
  label_lines: string[];
  label_vintage: number | null;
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

  let label: WineLabel | null;
  try {
    label = parseLabel(await readBoundedJSON(request));
  } catch (error) {
    return error instanceof RangeError
      ? failure(413, "label_too_large")
      : failure(400, "invalid_label");
  }
  if (!label) {
    return failure(400, "invalid_label");
  }

  const project = Deno.env.get("SUPABASE_URL");
  const key = projectPublishableKey();
  if (!project || !key) {
    return failure(502, "match_unavailable");
  }

  try {
    const match = await fetch(
      new URL("/rest/v1/rpc/match_wine_label", project),
      {
        method: "POST",
        headers: {
          authorization,
          apikey: key,
          "content-type": "application/json",
        },
        body: JSON.stringify(label),
        redirect: "error",
        signal: request.signal,
      },
    );
    if (match.status === 401 || match.status === 403) {
      return failure(match.status, "authentication_required");
    }
    if (!match.ok) {
      return failure(502, "match_unavailable");
    }
    return new Response(match.body, {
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

function parseLabel(value: unknown): WineLabel | null {
  if (
    typeof value !== "object" || value === null || !("label_lines" in value)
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

  return { label_lines: lines, label_vintage: vintage ?? null };
}

function isLabelLine(line: unknown): line is string {
  return typeof line === "string" && line.isWellFormed() &&
    !line.includes("\0") &&
    encoder.encode(line).byteLength <= 480 && [...line].length <= 160;
}

function projectPublishableKey(): string | undefined {
  const fallback = Deno.env.get("SUPABASE_PUBLISHABLE_KEY") ||
    Deno.env.get("SUPABASE_ANON_KEY");
  const named = Deno.env.get("SUPABASE_PUBLISHABLE_KEYS");
  if (named) {
    try {
      const keys: unknown = JSON.parse(named);
      if (
        typeof keys === "object" && keys !== null && "default" in keys &&
        typeof keys.default === "string" &&
        keys.default.startsWith("sb_publishable_")
      ) {
        return keys.default;
      }
    } catch {
      return fallback;
    }
  }
  return fallback;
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
