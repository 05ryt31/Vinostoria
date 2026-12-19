import { revokeAppleAuthorization } from "../_shared/apple-revocation.ts";
import {
  publishableProjectKey,
  serviceRoleHeaders,
} from "../_shared/project_keys.ts";
import {
  createAccountDeletion,
  DeletionError,
  parseDeletionRequest,
} from "./deletion.ts";

const bodyLimit = 8 * 1024;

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
  if (Number(request.headers.get("content-length")) > bodyLimit) {
    return failure(413, "request_too_large");
  }
  const text = await request.text().catch(() => "");
  if (text.length > bodyLimit) return failure(413, "request_too_large");
  let input;
  try {
    input = parseDeletionRequest(text ? JSON.parse(text) : {});
  } catch {
    input = null;
  }
  if (!input) return failure(400, "invalid_request");

  const project = Deno.env.get("SUPABASE_URL");
  const publishableKey = publishableProjectKey();
  const serviceHeaders = serviceRoleHeaders();
  if (!project || !publishableKey || !serviceHeaders) {
    return failure(502, "deletion_unavailable");
  }

  const deleteAccount = createAccountDeletion({
    project: new URL(project),
    publishableKey,
    serviceHeaders,
    appleCredentials,
    revokeApple: revokeAppleAuthorization,
  });
  try {
    const appleRevocation = await deleteAccount(authorization, input);
    return Response.json({ apple_revocation: appleRevocation }, {
      headers: { "cache-control": "no-store" },
    });
  } catch (error) {
    if (error instanceof DeletionError) {
      return failure(error.status, error.code);
    }
    return failure(502, "deletion_unavailable");
  }
});

function appleCredentials() {
  const clientID = Deno.env.get("APPLE_SIGN_IN_CLIENT_ID");
  const teamID = Deno.env.get("APPLE_SIGN_IN_TEAM_ID");
  const keyID = Deno.env.get("APPLE_SIGN_IN_KEY_ID");
  const privateKeyPEM = Deno.env.get("APPLE_SIGN_IN_PRIVATE_KEY");
  if (!clientID || !teamID || !keyID || !privateKeyPEM) return undefined;
  return { clientID, teamID, keyID, privateKeyPEM };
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
