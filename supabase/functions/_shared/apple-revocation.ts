import { createRemoteJWKSet, customFetch, jwtVerify } from "npm:jose@6.2.18";

const appleIssuer = "https://appleid.apple.com";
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

type AppleClientCredentials = {
  clientID: string;
  clientSecret: string;
};

type RevocableToken = {
  value: string;
  hint: "refresh_token" | "access_token";
};

export async function revokeAppleAuthorization(
  request: AppleRevocationRequest,
  credentials: AppleClientCredentials,
  fetcher: typeof fetch = fetch,
): Promise<void> {
  if (
    !request.authorizationCode.trim() ||
    request.authorizationCode.length > 4_096 ||
    !request.expectedAppleSubject.trim()
  ) {
    throw new AppleRevocationError("invalid_request");
  }
  if (!credentials.clientID.trim() || !credentials.clientSecret.trim()) {
    throw new AppleRevocationError("invalid_configuration");
  }

  const client = {
    client_id: credentials.clientID,
    client_secret: credentials.clientSecret,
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
