import { serviceCredentials } from "../_shared/service_credentials.ts";

Deno.serve(async (request) => {
  if (request.method !== "POST") {
    return new Response(null, { status: 405, headers: { allow: "POST" } });
  }
  const credentials = serviceCredentials(request);
  if (!credentials) {
    return Response.json({ error: "service_key_required" }, { status: 401 });
  }
  const project = Deno.env.get("SUPABASE_URL");
  if (project) {
    try {
      const response = await fetch(
        new URL("/rest/v1/rpc/install_initial_wine_terms", project),
        {
          method: "POST",
          redirect: "error",
          signal: request.signal,
          headers: { ...credentials, "content-type": "application/json" },
          body: "{}",
        },
      );
      if (response.ok) {
        return Response.json(await response.json(), {
          headers: { "cache-control": "no-store" },
        });
      }
      console.error("Wine terms import failed", { status: response.status });
    } catch (error) {
      console.error("Wine terms import unavailable", {
        errorType: error instanceof Error ? error.name : "UnknownError",
      });
    }
  }
  return Response.json({ error: "wine_terms_import_failed" }, { status: 502 });
});
