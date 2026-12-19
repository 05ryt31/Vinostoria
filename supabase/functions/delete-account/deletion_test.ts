import assert from "node:assert/strict";
import { AppleRevocationError } from "../_shared/apple-revocation.ts";
import {
  createAccountDeletion,
  type DeletionDependencies,
  DeletionError,
  parseDeletionRequest,
} from "./deletion.ts";

const userID = "ad000000-0000-4000-8000-000000000001";
const credentials = {
  clientID: "test.example.app",
  teamID: "TESTTEAM01",
  keyID: "TESTKEY001",
  privateKeyPEM: "pem",
};

type Call = { method: string; path: string; body?: unknown };

function fakeProject(options: {
  apple?: boolean;
  photos?: string[];
  userStatus?: number;
  deleteUserStatus?: number;
} = {}) {
  const calls: Call[] = [];
  let photos = [...(options.photos ?? [])];
  const respond = (
    input: string | URL | Request,
    init?: RequestInit,
  ): Response => {
    const url = new URL(input instanceof Request ? input.url : input);
    const method = init?.method ?? "GET";
    const body = typeof init?.body === "string"
      ? JSON.parse(init.body)
      : undefined;
    calls.push({ method, path: url.pathname, body });

    if (url.pathname === "/auth/v1/user") {
      if (options.userStatus) {
        return new Response(null, { status: options.userStatus });
      }
      return Response.json({
        id: userID,
        role: "authenticated",
        identities: options.apple
          ? [{
            provider: "apple",
            id: "apple-sub",
            identity_data: { sub: "apple-sub" },
          }]
          : [],
      });
    }
    if (url.pathname === "/storage/v1/object/list/bottle-photos") {
      assert.equal(body.prefix, `${userID}/`);
      return Response.json(photos.map((name) => ({ name })));
    }
    if (url.pathname === "/storage/v1/object/bottle-photos") {
      const removed = body.prefixes as string[];
      assert.ok(removed.every((path) => path.startsWith(`${userID}/`)));
      photos = photos.filter((name) => !removed.includes(`${userID}/${name}`));
      return Response.json(removed.map((name) => ({ name })));
    }
    if (url.pathname === `/auth/v1/admin/users/${userID}`) {
      return new Response(null, { status: options.deleteUserStatus ?? 200 });
    }
    if (url.pathname.startsWith("/rest/v1/rpc/")) {
      return new Response(null, { status: 204 });
    }
    throw new Error(`unexpected ${method} ${url.pathname}`);
  };
  const fetcher = (input: string | URL | Request, init?: RequestInit) =>
    Promise.resolve().then(() => respond(input, init));
  return { calls, fetcher, remainingPhotos: () => photos };
}

function deletion(
  project: ReturnType<typeof fakeProject>,
  revokeApple: DeletionDependencies["revokeApple"] = () => Promise.resolve(),
) {
  return createAccountDeletion({
    project: new URL("https://project.test"),
    publishableKey: "sb_publishable_test",
    serviceHeaders: { apikey: "sb_secret_test" },
    appleCredentials: () => credentials,
    revokeApple,
    fetcher: project.fetcher as typeof fetch,
  });
}

const bearer = "Bearer a.b.c";
const paths = (calls: Call[]) => calls.map((call) => call.path);

Deno.test("a guest's photos are removed before the auth user", async () => {
  const project = fakeProject({ photos: ["a.jpg", "b.jpg"] });
  const outcome = await deletion(project)(bearer, {
    skipAppleRevocation: false,
  });

  assert.equal(outcome, "not_linked");
  assert.deepEqual(project.remainingPhotos(), []);
  const order = paths(project.calls);
  assert.ok(
    order.indexOf("/rest/v1/rpc/begin_account_deletion") <
      order.indexOf("/storage/v1/object/bottle-photos"),
  );
  assert.ok(
    order.indexOf("/storage/v1/object/bottle-photos") <
      order.indexOf(`/auth/v1/admin/users/${userID}`),
  );
  assert.equal(order.at(-1), "/rest/v1/rpc/complete_account_deletion");
});

Deno.test("an Apple member's link is revoked with the server-side subject", async () => {
  const project = fakeProject({ apple: true });
  let received: unknown;
  const outcome = await deletion(project, (request) => {
    received = request;
    return Promise.resolve();
  })(bearer, { appleAuthorizationCode: "code", skipAppleRevocation: false });

  assert.equal(outcome, "revoked");
  assert.deepEqual(received, {
    authorizationCode: "code",
    expectedAppleSubject: "apple-sub",
  });
  const begin = project.calls.find((call) =>
    call.path === "/rest/v1/rpc/begin_account_deletion"
  );
  assert.deepEqual(begin?.body, {
    p_user_id: userID,
    p_apple_revocation: "revoked",
  });
});

Deno.test("an Apple member must re-authenticate or confirm skipping", async () => {
  const project = fakeProject({ apple: true });
  await assert.rejects(
    deletion(project)(bearer, { skipAppleRevocation: false }),
    (error) =>
      error instanceof DeletionError &&
      error.code === "apple_reauthentication_required",
  );
  assert.deepEqual(paths(project.calls), ["/auth/v1/user"]);

  const skipped = await deletion(project)(bearer, {
    skipAppleRevocation: true,
  });
  assert.equal(skipped, "skipped");
});

Deno.test("Apple failures leave the account untouched", async () => {
  for (
    const [appleCode, expected] of [
      ["different_apple_account", "different_apple_account"],
      ["authorization_rejected", "apple_revocation_failed"],
      ["apple_unavailable", "apple_revocation_failed"],
      ["invalid_configuration", "apple_revocation_failed"],
    ] as const
  ) {
    const project = fakeProject({ apple: true, photos: ["a.jpg"] });
    await assert.rejects(
      deletion(
        project,
        () => Promise.reject(new AppleRevocationError(appleCode)),
      )(
        bearer,
        { appleAuthorizationCode: "code", skipAppleRevocation: false },
      ),
      (error) => error instanceof DeletionError && error.code === expected,
    );
    assert.deepEqual(paths(project.calls), ["/auth/v1/user"]);
    assert.deepEqual(project.remainingPhotos(), ["a.jpg"]);
  }
});

Deno.test("a failed auth deletion can be retried", async () => {
  const failing = fakeProject({ photos: ["a.jpg"], deleteUserStatus: 500 });
  await assert.rejects(
    deletion(failing)(bearer, { skipAppleRevocation: false }),
    (error) => error instanceof DeletionError && error.status === 502,
  );
  assert.ok(
    !paths(failing.calls).includes("/rest/v1/rpc/complete_account_deletion"),
  );

  const retry = fakeProject({ deleteUserStatus: 404 });
  assert.equal(
    await deletion(retry)(bearer, { skipAppleRevocation: false }),
    "not_linked",
  );
});

Deno.test("an expired or deleted session is rejected", async () => {
  const project = fakeProject({ userStatus: 401 });
  await assert.rejects(
    deletion(project)(bearer, { skipAppleRevocation: false }),
    (error) =>
      error instanceof DeletionError &&
      error.code === "authentication_required",
  );
});

Deno.test("requests are validated", () => {
  assert.deepEqual(parseDeletionRequest({}), {
    appleAuthorizationCode: undefined,
    skipAppleRevocation: false,
  });
  assert.deepEqual(
    parseDeletionRequest({
      apple_authorization_code: "c",
      skip_apple_revocation: true,
    }),
    { appleAuthorizationCode: "c", skipAppleRevocation: true },
  );
  assert.equal(parseDeletionRequest({ apple_authorization_code: " " }), null);
  assert.equal(parseDeletionRequest({ skip_apple_revocation: "yes" }), null);
  assert.equal(parseDeletionRequest([]), null);
});
