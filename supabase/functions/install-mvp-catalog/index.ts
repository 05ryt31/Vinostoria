import { timingSafeEqual } from "node:crypto";
import catalog from "./catalog.json" with { type: "json" };

const encoder = new TextEncoder();

Deno.serve(async (request) => {
  if (request.method !== "POST") {
    return new Response(null, { status: 405, headers: { allow: "POST" } });
  }
  const credentials = serviceCredentials(request);
  if (!credentials) {
    return Response.json({ error: "service_key_required" }, { status: 401 });
  }
  const project = Deno.env.get("SUPABASE_URL");
  if (!project) {
    return Response.json({ error: "catalog_import_unavailable" }, {
      status: 502,
    });
  }

  try {
    const response = await fetch(
      new URL("/rest/v1/rpc/install_mvp_catalog", project),
      {
        method: "POST",
        redirect: "error",
        signal: request.signal,
        headers: { ...credentials, "content-type": "application/json" },
        body: JSON.stringify({ entries: catalog }),
      },
    );
    if (response.ok) {
      return new Response(await response.text(), {
        headers: {
          "cache-control": "no-store",
          "content-type": "application/json",
        },
      });
    }
    const failure: unknown = await response.json().catch(() => null);
    const databaseCode = failure && typeof failure === "object" &&
        "code" in failure && typeof failure.code === "string" &&
        /^[A-Z0-9]{5}$/.test(failure.code)
      ? failure.code
      : null;
    console.error("MVP catalog import failed", {
      status: response.status,
      databaseCode,
    });
  } catch (error) {
    console.error("MVP catalog import unavailable", {
      errorType: error instanceof Error ? error.name : "UnknownError",
    });
    return Response.json({ error: "catalog_import_unavailable" }, {
      status: 502,
    });
  }
  return Response.json({ error: "catalog_import_failed" }, { status: 502 });
});

function serviceCredentials(request: Request): Record<string, string> | null {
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
