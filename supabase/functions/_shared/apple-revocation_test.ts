import assert from "node:assert/strict";
import { exportJWK, generateKeyPair, SignJWT } from "npm:jose@6.2.18";
import {
  AppleRevocationError,
  revokeAppleAuthorization,
} from "./apple-revocation.ts";

const issuer = "https://appleid.apple.com";
const signingKeyID = "test-signing-key";
const credentials = {
  clientID: "test.example.app",
  clientSecret: "fixture-only",
};
const request = {
  authorizationCode: "native-code-fixture",
  expectedAppleSubject: "linked-apple-user",
};
const signingKey = await generateKeyPair("RS256");
const unrelatedKey = await generateKeyPair("RS256");
const publicKey = {
  ...await exportJWK(signingKey.publicKey),
  kid: signingKeyID,
  use: "sig",
  alg: "RS256",
};

async function exchangeResponse(
  overrides: {
    iss?: string;
    aud?: string | string[];
    sub?: string;
    exp?: number;
  } = {},
  options: { fakeSignature?: boolean; accessTokenOnly?: boolean } = {},
): Promise<Response> {
  const idToken = await new SignJWT({
    iss: issuer,
    aud: credentials.clientID,
    sub: request.expectedAppleSubject,
    exp: Math.floor(Date.now() / 1_000) + 300,
    ...overrides,
  })
    .setProtectedHeader({ alg: "RS256", kid: signingKeyID })
    .sign(
      options.fakeSignature ? unrelatedKey.privateKey : signingKey.privateKey,
    );
  return Response.json({
    id_token: idToken,
    ...(options.accessTokenOnly ? {} : { refresh_token: "refresh-fixture" }),
    access_token: "access-fixture",
  });
}

type Call = { path: string; method?: string; body: Record<string, string> };

function providerStub(
  exchange: Response,
  {
    jwks = Response.json({ keys: [publicKey] }),
    revoke = new Response(null, { status: 200 }),
  }: { jwks?: Response | Error; revoke?: Response | Error } = {},
) {
  const calls: Call[] = [];
  const fetcher: typeof fetch = (input, init) => {
    const url = new URL(input instanceof Request ? input.url : input);
    assert.equal(url.origin, issuer);
    assert.equal(init?.redirect, "error");
    assert.ok(init?.signal);
    const body = init.body instanceof URLSearchParams
      ? Object.fromEntries(init.body)
      : {};
    calls.push({ path: url.pathname, method: init.method, body });

    switch (url.pathname) {
      case "/auth/token":
        return Promise.resolve(exchange);
      case "/auth/keys":
        return jwks instanceof Error
          ? Promise.reject(jwks)
          : Promise.resolve(jwks);
      case "/auth/revoke":
        return revoke instanceof Error
          ? Promise.reject(revoke)
          : Promise.resolve(revoke);
      default:
        return Promise.reject(new Error("Unexpected provider path"));
    }
  };
  return { calls, fetcher };
}

function failure(code: AppleRevocationError["code"]) {
  return (error: unknown) =>
    error instanceof AppleRevocationError && error.code === code &&
    error.message === code && error.cause === undefined;
}

Deno.test("revokes the linked account's refresh token after verification", async () => {
  const { calls, fetcher } = providerStub(await exchangeResponse());

  await revokeAppleAuthorization(request, credentials, fetcher);

  assert.deepEqual(calls, [
    {
      path: "/auth/token",
      method: "POST",
      body: {
        client_id: credentials.clientID,
        client_secret: credentials.clientSecret,
        code: request.authorizationCode,
        grant_type: "authorization_code",
      },
    },
    { path: "/auth/keys", method: "GET", body: {} },
    {
      path: "/auth/revoke",
      method: "POST",
      body: {
        client_id: credentials.clientID,
        client_secret: credentials.clientSecret,
        token: "refresh-fixture",
        token_type_hint: "refresh_token",
      },
    },
  ]);
});

Deno.test("uses the access token if Apple supplied no refresh token", async () => {
  const { calls, fetcher } = providerStub(
    await exchangeResponse({}, { accessTokenOnly: true }),
  );

  await revokeAppleAuthorization(request, credentials, fetcher);

  assert.equal(calls.at(-1)?.body.token, "access-fixture");
  assert.equal(calls.at(-1)?.body.token_type_hint, "access_token");
});

Deno.test("never revokes authorization for a different signed Apple account", async () => {
  const { calls, fetcher } = providerStub(
    await exchangeResponse({ sub: "another-account" }),
  );

  await assert.rejects(
    revokeAppleAuthorization(request, credentials, fetcher),
    failure("different_apple_account"),
  );
  assert.deepEqual(calls.map((call) => call.path), [
    "/auth/token",
    "/auth/keys",
  ]);
});

Deno.test("never revokes authorization for an untrusted identity token", async (test) => {
  const fixtures = [
    { label: "invalid issuer", claims: { iss: "https://example.invalid" } },
    { label: "wrong audience", claims: { aud: "test.example.other" } },
    {
      label: "unexpected multiple audiences",
      claims: { aud: [credentials.clientID, "test.example.other"] },
    },
    { label: "expired", claims: { exp: Math.floor(Date.now() / 1_000) - 1 } },
    { label: "invalid signature", claims: {}, fakeSignature: true },
  ];
  for (const { label, claims, fakeSignature } of fixtures) {
    await test.step(label, async () => {
      const { calls, fetcher } = providerStub(
        await exchangeResponse(claims, { fakeSignature }),
      );

      await assert.rejects(
        revokeAppleAuthorization(request, credentials, fetcher),
        failure("invalid_identity"),
      );
      assert.ok(calls.some((call) => call.path === "/auth/keys"));
      assert.ok(calls.every((call) => call.path !== "/auth/revoke"));
    });
  }
});

Deno.test("a rejected authorization code never proceeds to token revocation", async () => {
  const { calls, fetcher } = providerStub(
    Response.json({ error: "invalid_grant" }, { status: 400 }),
  );

  await assert.rejects(
    revokeAppleAuthorization(request, credentials, fetcher),
    failure("authorization_rejected"),
  );
  assert.deepEqual(calls.map((call) => call.path), ["/auth/token"]);
});

Deno.test("an incomplete token response never proceeds to token revocation", async () => {
  const { calls, fetcher } = providerStub(Response.json({ id_token: null }));

  await assert.rejects(
    revokeAppleAuthorization(request, credentials, fetcher),
    failure("invalid_token_response"),
  );
  assert.deepEqual(calls.map((call) => call.path), ["/auth/token"]);
});

Deno.test("a JWKS network failure stops before token revocation", async () => {
  const { calls, fetcher } = providerStub(await exchangeResponse(), {
    jwks: new Error("opaque provider error"),
  });

  await assert.rejects(
    revokeAppleAuthorization(request, credentials, fetcher),
    failure("apple_unavailable"),
  );
  assert.deepEqual(calls.map((call) => call.path), [
    "/auth/token",
    "/auth/keys",
  ]);
});

Deno.test("Apple failure responses cannot be mistaken for successful revocation", async (test) => {
  for (
    const [status, code] of [
      [400, "revocation_rejected"],
      [429, "apple_unavailable"],
      [503, "apple_unavailable"],
      [302, "apple_unavailable"],
    ] as const
  ) {
    await test.step(String(status), async () => {
      const { calls, fetcher } = providerStub(await exchangeResponse(), {
        revoke: new Response("opaque provider response", { status }),
      });

      await assert.rejects(
        revokeAppleAuthorization(request, credentials, fetcher),
        failure(code),
      );
      assert.deepEqual(calls.map((call) => call.path), [
        "/auth/token",
        "/auth/keys",
        "/auth/revoke",
      ]);
    });
  }
});
