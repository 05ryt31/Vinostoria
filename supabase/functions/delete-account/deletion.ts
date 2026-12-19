import {
  type AppleClientCredentials,
  AppleRevocationError,
} from "../_shared/apple-revocation.ts";

// concept.md §5.1, Issue #55. Every step is idempotent so a failed run can be retried.

export type DeletionRequest = {
  appleAuthorizationCode?: string;
  skipAppleRevocation: boolean;
};

export type AppleRevocationOutcome = "not_linked" | "revoked" | "skipped";

export class DeletionError extends Error {
  constructor(readonly status: number, readonly code: string) {
    super(code);
    this.name = "DeletionError";
  }
}

export type DeletionDependencies = {
  project: URL;
  publishableKey: string;
  serviceHeaders: Record<string, string>;
  appleCredentials: () => AppleClientCredentials | undefined;
  revokeApple: (
    request: { authorizationCode: string; expectedAppleSubject: string },
    credentials: AppleClientCredentials,
  ) => Promise<void>;
  fetcher?: typeof fetch;
};

type AccountUser = { id: string; appleSubject?: string };

const photoBucket = "bottle-photos";
const photoPage = 100;
const maxPhotoPages = 100;
const photoName = /^[A-Za-z0-9_-][A-Za-z0-9._-]*$/;
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export function parseDeletionRequest(value: unknown): DeletionRequest | null {
  if (typeof value !== "object" || value === null || Array.isArray(value)) {
    return null;
  }
  const code = "apple_authorization_code" in value
    ? value.apple_authorization_code
    : undefined;
  const skip = "skip_apple_revocation" in value
    ? value.skip_apple_revocation
    : false;
  if (
    (code !== undefined && code !== null &&
      (typeof code !== "string" || !code.trim() || code.length > 4_096)) ||
    typeof skip !== "boolean"
  ) {
    return null;
  }
  return {
    appleAuthorizationCode: typeof code === "string" ? code : undefined,
    skipAppleRevocation: skip,
  };
}

export function createAccountDeletion(dependencies: DeletionDependencies) {
  const fetcher = dependencies.fetcher ?? fetch;
  const service = dependencies.serviceHeaders;

  const call = async (path: string, init: RequestInit): Promise<Response> => {
    try {
      return await fetcher(new URL(path, dependencies.project), {
        ...init,
        redirect: "error",
      });
    } catch {
      throw new DeletionError(502, "deletion_unavailable");
    }
  };

  const rpc = async (name: string, body: Record<string, string>) => {
    const response = await call(`/rest/v1/rpc/${name}`, {
      method: "POST",
      headers: { ...service, "content-type": "application/json" },
      body: JSON.stringify(body),
    });
    if (!response.ok) throw new DeletionError(502, "deletion_unavailable");
  };

  const currentUser = async (authorization: string): Promise<AccountUser> => {
    const response = await call("/auth/v1/user", {
      headers: { authorization, apikey: dependencies.publishableKey },
    });
    if ([401, 403, 404].includes(response.status)) {
      throw new DeletionError(401, "authentication_required");
    }
    if (!response.ok) throw new DeletionError(502, "deletion_unavailable");
    const user = readUser(await response.json().catch(() => undefined));
    if (!user) throw new DeletionError(401, "authentication_required");
    return user;
  };

  const revokeApple = async (
    user: AccountUser,
    request: DeletionRequest,
  ): Promise<AppleRevocationOutcome> => {
    if (!user.appleSubject) return "not_linked";
    if (!request.appleAuthorizationCode) {
      if (request.skipAppleRevocation) return "skipped";
      throw new DeletionError(409, "apple_reauthentication_required");
    }
    // Missing or invalid Apple keys must not block deletion: the person can
    // confirm deleting without revocation, which is recorded as "skipped".
    const credentials = dependencies.appleCredentials();
    if (!credentials) throw new DeletionError(409, "apple_revocation_failed");
    try {
      await dependencies.revokeApple({
        authorizationCode: request.appleAuthorizationCode,
        expectedAppleSubject: user.appleSubject,
      }, credentials);
      return "revoked";
    } catch (error) {
      if (!(error instanceof AppleRevocationError)) throw error;
      if (error.code === "different_apple_account") {
        throw new DeletionError(409, "different_apple_account");
      }
      throw new DeletionError(409, "apple_revocation_failed");
    }
  };

  const deletePhotos = async (userID: string) => {
    for (let page = 0; page < maxPhotoPages; page++) {
      const listed = await call(`/storage/v1/object/list/${photoBucket}`, {
        method: "POST",
        headers: { ...service, "content-type": "application/json" },
        body: JSON.stringify({
          prefix: `${userID}/`,
          limit: photoPage,
          offset: 0,
        }),
      });
      if (!listed.ok) throw new DeletionError(502, "deletion_unavailable");
      const names = readPhotoNames(await listed.json().catch(() => undefined));
      if (names.length === 0) return;

      const removed = await call(`/storage/v1/object/${photoBucket}`, {
        method: "DELETE",
        headers: { ...service, "content-type": "application/json" },
        body: JSON.stringify({
          prefixes: names.map((name) => `${userID}/${name}`),
        }),
      });
      if (!removed.ok) throw new DeletionError(502, "deletion_unavailable");
      const deleted: unknown = await removed.json().catch(() => undefined);
      if (!Array.isArray(deleted) || deleted.length === 0) {
        throw new DeletionError(502, "deletion_unavailable");
      }
    }
    throw new DeletionError(502, "deletion_unavailable");
  };

  const deleteAuthUser = async (userID: string) => {
    const response = await call(`/auth/v1/admin/users/${userID}`, {
      method: "DELETE",
      headers: service,
    });
    if (!response.ok && response.status !== 404) {
      throw new DeletionError(502, "deletion_unavailable");
    }
  };

  return async (
    authorization: string,
    request: DeletionRequest,
  ): Promise<AppleRevocationOutcome> => {
    const user = await currentUser(authorization);
    // Apple is checked first so a different Apple Account or a cancelled
    // re-authentication leaves every record in place.
    const appleRevocation = await revokeApple(user, request);
    await rpc("begin_account_deletion", {
      p_user_id: user.id,
      p_apple_revocation: appleRevocation,
    });
    // Supabase Auth refuses to delete a user who still owns Storage objects.
    await deletePhotos(user.id);
    // Records, scan history, discoveries and badges cascade from auth.users.
    await deleteAuthUser(user.id);
    await rpc("complete_account_deletion", { p_user_id: user.id })
      .catch(() => undefined);
    return appleRevocation;
  };
}

function readUser(value: unknown): AccountUser | null {
  if (
    typeof value !== "object" || value === null || !("role" in value) ||
    value.role !== "authenticated" || !("id" in value) ||
    typeof value.id !== "string" || !uuid.test(value.id)
  ) {
    return null;
  }
  const identities = "identities" in value && Array.isArray(value.identities)
    ? value.identities
    : [];
  const apple = identities.find((identity: unknown) =>
    typeof identity === "object" && identity !== null &&
    "provider" in identity && identity.provider === "apple"
  );
  return { id: value.id.toLowerCase(), appleSubject: appleSubject(apple) };
}

function appleSubject(identity: unknown): string | undefined {
  if (typeof identity !== "object" || identity === null) return undefined;
  const data = "identity_data" in identity ? identity.identity_data : null;
  if (
    typeof data === "object" && data !== null && "sub" in data &&
    typeof data.sub === "string" && data.sub
  ) {
    return data.sub;
  }
  return "id" in identity && typeof identity.id === "string" && identity.id
    ? identity.id
    : undefined;
}

function readPhotoNames(value: unknown): string[] {
  if (!Array.isArray(value)) {
    throw new DeletionError(502, "deletion_unavailable");
  }
  return value.flatMap((entry: unknown) =>
    typeof entry === "object" && entry !== null && "name" in entry &&
      typeof entry.name === "string" && photoName.test(entry.name)
      ? [entry.name]
      : []
  );
}
