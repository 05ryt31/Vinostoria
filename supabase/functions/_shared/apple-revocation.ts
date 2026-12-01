import {
  createRemoteJWKSet,
  customFetch,
  importPKCS8,
  jwtVerify,
  SignJWT,
} from "npm:jose@6.2.18";

const appleIssuer = "https://appleid.apple.com";
const clientSecretLifetimeSeconds = 300;
const timeoutMilliseconds = 5_000;

type AppleRevocationFailure =
  | "invalid_request"
  | "invalid_configuration"
  | "authorization_rejected"
  | "invalid_token_response"
  | "invalid_identity"
  | "different_apple_account"
  | "revocation_rejected"
  | "apple_unavailable";

export class AppleRevocationError extends Error {
  constructor(readonly code: AppleRevocationFailure) {
    super(code);
    this.name = "AppleRevocationError";
  }
}

type AppleRevocationRequest = {
  authorizationCode: string;
  expectedAppleSubject: string;
};

export type AppleClientCredentials = {
  clientID: string;
  teamID: string;
  keyID: string;
  privateKeyPEM: string;
};

type RevocableToken = {
  value: string;
  hint: "refresh_token" | "access_token";
};

export function createAppleAuthorizationRevoker(fetcher: typeof fetch = fetch) {
  const keys = createRemoteJWKSet(new URL("/auth/keys", appleIssuer), {
    timeoutDuration: timeoutMilliseconds,
    [customFetch]: async (url, options) => {
      const response = await fetcher(url, { ...options, redirect: "error" })
        .catch(() => undefined);
      if (response?.status !== 200) {
        throw new AppleRevocationError("apple_unavailable");
      }
      return response;
    },
  });

  return async (
    request: AppleRevocationRequest,
    credentials: AppleClientCredentials,
  ): Promise<void> => {
    if (
      !request.authorizationCode.trim() ||
      request.authorizationCode.length > 4_096 ||
      !request.expectedAppleSubject.trim()
    ) {
      throw new AppleRevocationError("invalid_request");
    }

    const client = {
      client_id: credentials.clientID,
      client_secret: await createAppleClientSecret(credentials),
    };
    const exchange = await postToApple(
      "token",
      {
        ...client,
        code: request.authorizationCode,
        grant_type: "authorization_code",
      },
      fetcher,
    );
    const { idToken, revocableToken } = await readTokenResponse(exchange);

    const { payload } = await jwtVerify(idToken, keys, {
      algorithms: ["RS256"],
      issuer: appleIssuer,
      audience: credentials.clientID,
      requiredClaims: ["exp", "sub"],
    }).catch((error: unknown) => {
      if (error instanceof AppleRevocationError) throw error;
      throw new AppleRevocationError("invalid_identity");
    });
    if (payload.aud !== credentials.clientID) {
      throw new AppleRevocationError("invalid_identity");
    }
    if (payload.sub !== request.expectedAppleSubject) {
      throw new AppleRevocationError("different_apple_account");
    }

    await postToApple(
      "revoke",
      {
        ...client,
        token: revocableToken.value,
        token_type_hint: revocableToken.hint,
      },
      fetcher,
    );
  };
}

export const revokeAppleAuthorization = createAppleAuthorizationRevoker();

async function createAppleClientSecret({
  clientID,
  teamID,
  keyID,
  privateKeyPEM,
}: AppleClientCredentials): Promise<string> {
  if (
    !clientID || !/^[A-Za-z0-9.-]+$/.test(clientID) ||
    !/^[A-Z0-9]{10}$/.test(teamID) ||
    !/^[A-Z0-9]{10}$/.test(keyID)
  ) {
    throw new AppleRevocationError("invalid_configuration");
  }
  try {
    const key = await importPKCS8(privateKeyPEM.trim(), "ES256");
    const issuedAt = Math.floor(Date.now() / 1_000);
    return await new SignJWT()
      .setProtectedHeader({ alg: "ES256", kid: keyID })
      .setIssuer(teamID)
      .setSubject(clientID)
      .setAudience(appleIssuer)
      .setIssuedAt(issuedAt)
      .setExpirationTime(issuedAt + clientSecretLifetimeSeconds)
      .sign(key);
  } catch {
    throw new AppleRevocationError("invalid_configuration");
  }
}

async function postToApple(
  endpoint: "token" | "revoke",
  parameters: Record<string, string>,
  fetcher: typeof fetch,
): Promise<Response> {
  let response: Response;
  try {
    response = await fetcher(new URL("/auth/" + endpoint, appleIssuer), {
      method: "POST",
      body: new URLSearchParams(parameters),
      redirect: "error",
      signal: AbortSignal.timeout(timeoutMilliseconds),
    });
  } catch {
    throw new AppleRevocationError("apple_unavailable");
  }
  if (response.status === 200) return response;

  if (
    response.status === 429 || response.status < 400 || response.status >= 500
  ) {
    throw new AppleRevocationError("apple_unavailable");
  }
  throw new AppleRevocationError(
    endpoint === "token" ? "authorization_rejected" : "revocation_rejected",
  );
}

async function readTokenResponse(response: Response): Promise<{
  idToken: string;
  revocableToken: RevocableToken;
}> {
  const value: unknown = await response.json().catch(() => undefined);
  if (
    !value || typeof value !== "object" ||
    !("id_token" in value) || typeof value.id_token !== "string" ||
    !value.id_token.trim()
  ) {
    throw new AppleRevocationError("invalid_token_response");
  }
  if (
    "refresh_token" in value && typeof value.refresh_token === "string" &&
    value.refresh_token.trim()
  ) {
    return {
      idToken: value.id_token,
      revocableToken: { value: value.refresh_token, hint: "refresh_token" },
    };
  }
  if (
    "access_token" in value && typeof value.access_token === "string" &&
    value.access_token.trim()
  ) {
    return {
      idToken: value.id_token,
      revocableToken: { value: value.access_token, hint: "access_token" },
    };
  }
  throw new AppleRevocationError("invalid_token_response");
}
