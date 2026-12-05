import { serviceCredentials } from "../_shared/service_credentials.ts";
import catalog from "./catalog.json" with { type: "json" };
import expansion from "./catalog-expansion.json" with { type: "json" };
import diWine from "./catalog-di-wine.json" with { type: "json" };

const expandedEntries = [...expansion.entries, ...diWine.entries].map((
  { source, ...entry },
) => ({
  ...entry,
  cuveeProfile: {
    country: entry.country,
    region: entry.region,
    style: entry.style,
    grapes: [entry.grape],
    source,
  },
}));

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
      new URL("/rest/v1/rpc/install_expanded_wine_catalog", project),
      {
        method: "POST",
        redirect: "error",
        signal: request.signal,
        headers: { ...credentials, "content-type": "application/json" },
        body: JSON.stringify({
          reference_data: expansion.referenceData,
          entries: [...catalog, ...expandedEntries],
        }),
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
