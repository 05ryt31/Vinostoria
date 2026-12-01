import assert from "node:assert/strict";
import {
  exportJWK,
  exportPKCS8,
  generateKeyPair,
  jwtVerify,
  SignJWT,
} from "npm:jose@6.2.18";
import {
  AppleRevocationError,
  createAppleAuthorizationRevoker,
} from "./apple-revocation.ts";

const issuer = "https://appleid.apple.com";
const signingKeyID = "test-signing-key";
const clientKey = await generateKeyPair("ES256", { extractable: true });
const credentials = {
  clientID: "test.example.app",
  teamID: "TESTTEAM01",
  keyID: "TESTKEY001",
  privateKeyPEM: await exportPKCS8(clientKey.privateKey),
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
        return Promise.resolve(exchange.clone());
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
  return {
    calls,
    revokeAppleAuthorization: createAppleAuthorizationRevoker(fetcher),
  };
}

function failure(code: AppleRevocationError["code"]) {
  return (error: unknown) =>
    error instanceof AppleRevocationError && error.code === code &&
    error.message === code && error.cause === undefined;
}

Deno.test("revokes the linked account's refresh token after verification", async () => {
  const { calls, revokeAppleAuthorization } = providerStub(
    await exchangeResponse(),
  );
  const before = Math.floor(Date.now() / 1_000);

  await revokeAppleAuthorization(request, credentials);

  const clientSecret = calls[0]?.body.client_secret;
  assert.ok(clientSecret);
  const { payload, protectedHeader } = await jwtVerify(
    clientSecret,
    clientKey.publicKey,
    {
      algorithms: ["ES256"],
      issuer: credentials.teamID,
      subject: credentials.clientID,
      audience: issuer,
      requiredClaims: ["iat", "exp"],
    },
  );
  assert.deepEqual(protectedHeader, { alg: "ES256", kid: credentials.keyID });
  assert.equal(payload.aud, issuer);
  assert.ok(typeof payload.iat === "number");
  assert.ok(payload.iat >= before);
  assert.ok(payload.iat <= Math.floor(Date.now() / 1_000));
  assert.equal(payload.exp, payload.iat + 300);

  assert.deepEqual(calls, [
    {
      path: "/auth/token",
      method: "POST",
      body: {
        client_id: credentials.clientID,
        client_secret: clientSecret,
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
        client_secret: clientSecret,
        token: "refresh-fixture",
        token_type_hint: "refresh_token",
      },
    },
  ]);
});

Deno.test("reuses Apple's public keys across revocations", async () => {
  const { calls, revokeAppleAuthorization } = providerStub(
    await exchangeResponse(),
  );

  await revokeAppleAuthorization(request, credentials);
  await revokeAppleAuthorization(
    { ...request, authorizationCode: "another-code-fixture" },
    credentials,
  );

  assert.deepEqual(calls.map(({ path }) => path), [
    "/auth/token",
    "/auth/keys",
    "/auth/revoke",
    "/auth/token",
    "/auth/revoke",
  ]);
});

Deno.test("invalid Apple signing configuration fails before any provider request", async () => {
  const { calls, revokeAppleAuthorization } = providerStub(
    await exchangeResponse(),
  );
  const fixtures = [
    { clientID: "" },
    { teamID: "not-a-team" },
    { keyID: "not-a-key" },
    { privateKeyPEM: "" },
    { privateKeyPEM: "malformed-key" },
  ];
  for (const fixture of fixtures) {
    await assert.rejects(
      revokeAppleAuthorization(request, { ...credentials, ...fixture }),
      failure("invalid_configuration"),
    );
  }
  assert.deepEqual(calls, []);
});

Deno.test("uses the access token if Apple supplied no refresh token", async () => {
  const { calls, revokeAppleAuthorization } = providerStub(
    await exchangeResponse({}, { accessTokenOnly: true }),
  );

  await revokeAppleAuthorization(request, credentials);

  assert.equal(calls.at(-1)?.body.token, "access-fixture");
  assert.equal(calls.at(-1)?.body.token_type_hint, "access_token");
});

Deno.test("never revokes authorization for a different signed Apple account", async () => {
  const { calls, revokeAppleAuthorization } = providerStub(
    await exchangeResponse({ sub: "another-account" }),
  );

  await assert.rejects(
    revokeAppleAuthorization(request, credentials),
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
      const { calls, revokeAppleAuthorization } = providerStub(
        await exchangeResponse(claims, { fakeSignature }),
      );

      await assert.rejects(
        revokeAppleAuthorization(request, credentials),
        failure("invalid_identity"),
      );
      assert.ok(calls.some((call) => call.path === "/auth/keys"));
      assert.ok(calls.every((call) => call.path !== "/auth/revoke"));
    });
  }
});

Deno.test("a rejected authorization code never proceeds to token revocation", async () => {
  const { calls, revokeAppleAuthorization } = providerStub(
    Response.json({ error: "invalid_grant" }, { status: 400 }),
  );

  await assert.rejects(
    revokeAppleAuthorization(request, credentials),
    failure("authorization_rejected"),
  );
  assert.deepEqual(calls.map((call) => call.path), ["/auth/token"]);
});

Deno.test("an incomplete token response never proceeds to token revocation", async () => {
  const { calls, revokeAppleAuthorization } = providerStub(
    Response.json({ id_token: null }),
  );

  await assert.rejects(
    revokeAppleAuthorization(request, credentials),
    failure("invalid_token_response"),
  );
  assert.deepEqual(calls.map((call) => call.path), ["/auth/token"]);
});

Deno.test("a JWKS network failure stops before token revocation", async () => {
  const { calls, revokeAppleAuthorization } = providerStub(
    await exchangeResponse(),
    {
      jwks: new Error("opaque provider error"),
    },
  );

  await assert.rejects(
    revokeAppleAuthorization(request, credentials),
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
      const { calls, revokeAppleAuthorization } = providerStub(
        await exchangeResponse(),
        {
          revoke: new Response("opaque provider response", { status }),
        },
      );

      await assert.rejects(
        revokeAppleAuthorization(request, credentials),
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
