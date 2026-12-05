import assert from "node:assert/strict";
import {
  configureCatalogImageBucket,
  parseManifest,
  publishCatalogBottleImages,
} from "./publish_catalog_bottle_images.ts";

const png = Uint8Array.fromBase64(
  "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jD1sAAAAASUVORK5CYII=",
);
const previousPng = Uint8Array.fromBase64(
  "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNgYAAAAAMAASsJTYQAAAAASUVORK5CYII=",
);
const previousHash = new Uint8Array(
  await crypto.subtle.digest("SHA-256", previousPng),
).toHex();
const hash = Array.from(
  new Uint8Array(await crypto.subtle.digest("SHA-256", png)),
  (byte) => byte.toString(16).padStart(2, "0"),
).join("");
const producerID = "00000000-0000-4000-a000-000000000001";
const targetCuveeID = "00000000-0000-4000-a000-000000000002";
const secondCuveeID = "00000000-0000-4000-a000-000000000003";
const draftPath = "/storage/v1/object/authenticated/catalog-image-drafts/";
const deliveryReadPath = "/storage/v1/object/authenticated/catalog-images/";
const deliveryInfoPath =
  "/storage/v1/object/info/authenticated/catalog-images/";
const deliveryWritePath = "/storage/v1/object/catalog-images/";
const deliveryBucketPath = "/storage/v1/bucket/catalog-images";

function draftFile(cuveeSlug: string, sha256 = hash) {
  return {
    producerSlug: "producer",
    cuveeSlug,
    objectPath: `example-v1/producer/${cuveeSlug}.png`,
    sha256,
    width: 1,
    height: 1,
    bytes: png.byteLength,
    usagePermission: {
      rightsHolder: "Fixture owner",
      evidence: "Fixture consent record",
      terms: "In-app display and cutout",
      checkedOn: "2026-12-03",
      appDisplayAllowed: true,
      cutoutAllowed: true,
    },
  };
}

function manifest(files: unknown[] = [draftFile("wine")]) {
  return {
    bucket: "catalog-image-drafts",
    pathPrefix: "example-v1/",
    files,
  };
}

function fixture() {
  const objects = new Map<string, Uint8Array<ArrayBuffer>>();
  const objectHashes = new Map<string, string>();
  const downloaded: string[] = [];
  const bucketUpdates: string[] = [];
  const bucketSettings = {
    id: "catalog-images",
    public: false,
    file_size_limit: 4_000_000,
    allowed_mime_types: ["image/png"],
  };
  let draftPublic = false;
  const sourceObjects = new Map([
    [draftFile("wine").objectPath, png],
    [draftFile("second-wine").objectPath, png],
  ]);
  const cuvees = new Map<string, string[]>([
    ["wine", [targetCuveeID]],
    ["second-wine", [secondCuveeID]],
  ]);
  const posts: string[] = [];
  const writes: [string, string][] = [];
  const locks = new Map<string, string>();
  let failReplacement = false;
  let destinationReadStatus: number | undefined;
  const notFound = () =>
    Response.json({ statusCode: "404", error: "not_found" }, { status: 400 });
  const respond = (input: Parameters<typeof fetch>[0], init?: RequestInit) => {
    const url = new URL(String(input));
    const headers = new Headers(init?.headers);
    assert.equal(init?.redirect, "error");

    if (url.hostname === "draft.example.test") {
      assert.equal(headers.get("apikey"), "sb_secret_draft_fixture");
      assert.equal(headers.has("authorization"), false);
      assert.equal(init?.method ?? "GET", "GET");
      if (url.pathname === "/storage/v1/bucket/catalog-image-drafts") {
        return Response.json({
          id: "catalog-image-drafts",
          public: draftPublic,
        });
      }
      assert.ok(url.pathname.startsWith(draftPath));
      const bytes = sourceObjects.get(url.pathname.slice(draftPath.length));
      return bytes ? new Response(bytes) : notFound();
    }

    assert.equal(url.hostname, "target.example.test");
    assert.equal(headers.get("apikey"), "sb_secret_target_fixture");
    if (url.pathname === deliveryBucketPath) {
      if (init?.method === "PUT") {
        assert.equal(typeof init.body, "string");
        if (typeof init.body !== "string") throw new Error("invalid body");
        Object.assign(bucketSettings, JSON.parse(init.body));
        bucketUpdates.push(url.pathname);
      }
      return Response.json(bucketSettings);
    }
    if (url.pathname === "/rest/v1/producers") {
      assert.equal(url.searchParams.get("slug"), "eq.producer");
      return Response.json([{ id: producerID }]);
    }
    if (url.pathname === "/rest/v1/wine_cuvees") {
      assert.equal(url.searchParams.get("producer_id"), `eq.${producerID}`);
      const slug = url.searchParams.get("slug")?.replace(/^eq\./, "") ?? "";
      return Response.json(cuvees.get(slug)?.map((id) => ({ id })) ?? []);
    }
    if (url.pathname.startsWith("/rest/v1/rpc/")) {
      assert.equal(init?.method, "POST");
      assert.equal(typeof init?.body, "string");
      if (typeof init?.body !== "string") throw new Error("invalid body");
      const { p_cuvee_id: cuvee, p_operation_id: operation } = JSON.parse(
        init.body,
      );
      if (url.pathname.endsWith("/acquire_catalog_image_replacement_lock")) {
        writes.push(["acquire", cuvee]);
        if (locks.has(cuvee)) return Response.json(false);
        locks.set(cuvee, operation);
        return Response.json(true);
      }
      assert.ok(
        url.pathname.endsWith("/release_catalog_image_replacement_lock"),
      );
      writes.push(["release", cuvee]);
      if (locks.get(cuvee) !== operation) return Response.json(false);
      locks.delete(cuvee);
      return Response.json(true);
    }
    if (url.pathname.startsWith(deliveryInfoPath)) {
      if (destinationReadStatus !== undefined) {
        return Response.json({ error: "forbidden" }, {
          status: destinationReadStatus,
        });
      }
      const name = url.pathname.slice(deliveryInfoPath.length);
      if (!objects.has(name)) return notFound();
      const hash = objectHashes.get(name);
      return Response.json({
        name,
        metadata: hash && { vinostoria_sha256: hash },
      });
    }
    if (url.pathname.startsWith(deliveryReadPath)) {
      if (destinationReadStatus !== undefined) {
        return Response.json({ error: "forbidden" }, {
          status: destinationReadStatus,
        });
      }
      const name = url.pathname.slice(deliveryReadPath.length);
      const bytes = objects.get(name);
      if (bytes) downloaded.push(name);
      return bytes ? new Response(bytes) : notFound();
    }
    assert.ok(url.pathname.startsWith(deliveryWritePath));
    const key = url.pathname.slice(deliveryWritePath.length);
    const method = init?.method;
    assert.ok(method === "POST" || method === "PUT");
    writes.push([method, key]);
    assert.equal(headers.get("content-type"), "image/png");
    if (method === "POST") {
      assert.notEqual(headers.get("x-upsert"), "true");
      posts.push(key);
      if (objects.has(key)) return new Response(null, { status: 409 });
    } else {
      if (failReplacement) return new Response(null, { status: 503 });
      if (!objects.has(key)) return notFound();
    }
    assert.ok(init?.body instanceof Uint8Array);
    const metadata = JSON.parse(atob(headers.get("x-metadata") ?? ""));
    const actualHash = init.body.toBase64() === png.toBase64()
      ? hash
      : previousHash;
    assert.equal(metadata.vinostoria_sha256, actualHash);
    objects.set(key, new Uint8Array(init.body));
    objectHashes.set(key, metadata.vinostoria_sha256);
    return Response.json({});
  };
  return {
    options: {
      draft: {
        url: "https://draft.example.test",
        key: "sb_secret_draft_fixture",
      },
      target: {
        url: "https://target.example.test",
        key: "sb_secret_target_fixture",
      },
      fetch: (input: Parameters<typeof fetch>[0], init?: RequestInit) =>
        Promise.resolve(respond(input, init)),
    },
    objects,
    objectHashes,
    downloaded,
    bucketSettings,
    bucketUpdates,
    sourceObjects,
    cuvees,
    posts,
    writes,
    locks,
    failNextReplacement: () => {
      failReplacement = true;
    },
    setDraftPublic: () => {
      draftPublic = true;
    },
    setDestinationReadStatus: (status: number) => {
      destinationReadStatus = status;
    },
  };
}

Deno.test("plans from the target's slugs and applies the exact PNG once", async () => {
  const { options, objects, posts, downloaded, cuvees } = fixture();
  const input = parseManifest(manifest());

  const pending = await publishCatalogBottleImages(input, options);
  assert.equal(pending[0].targetObjectPath, `${targetCuveeID}.png`);
  assert.equal(pending[0].action, "upload");
  assert.deepEqual(posts, []);

  const alternate = fixture();
  alternate.cuvees.set("wine", [secondCuveeID]);
  const otherTarget = await publishCatalogBottleImages(
    input,
    alternate.options,
  );
  assert.equal(otherTarget[0].targetObjectPath, `${secondCuveeID}.png`);

  const applied = await publishCatalogBottleImages(input, {
    ...options,
    apply: true,
  });
  assert.equal(applied[0].action, "uploaded");
  assert.deepEqual(posts, [`${targetCuveeID}.png`]);
  assert.deepEqual(objects.get(`${targetCuveeID}.png`), png);
  assert.deepEqual(cuvees.get("wine"), [targetCuveeID]);
  assert.equal(
    (await publishCatalogBottleImages(input, options))[0].action,
    "unchanged",
  );
  assert.deepEqual(downloaded, [`${targetCuveeID}.png`]);

  const repeated = await publishCatalogBottleImages(input, {
    ...options,
    apply: true,
  });
  assert.equal(repeated[0].action, "unchanged");
  assert.deepEqual(posts, [`${targetCuveeID}.png`]);
  assert.deepEqual(downloaded, [
    `${targetCuveeID}.png`,
    `${targetCuveeID}.png`,
  ]);
});

Deno.test("an apply rejects different bytes even when the preview metadata matches", async () => {
  const { options, objects, objectHashes, posts } = fixture();
  const path = `${targetCuveeID}.png`;
  objects.set(path, new Uint8Array([1, 2, 3]));
  objectHashes.set(path, hash);

  const input = parseManifest(manifest());
  assert.equal(
    (await publishCatalogBottleImages(input, options))[0].action,
    "unchanged",
  );
  await assert.rejects(
    publishCatalogBottleImages(input, { ...options, apply: true }),
    /配信済み.*SHA-256/,
  );
  assert.deepEqual(posts, []);
});

Deno.test("uses metadata for new objects and downloads a legacy object to verify it", async () => {
  const { options, objects, objectHashes, downloaded, posts } = fixture();
  const path = `${targetCuveeID}.png`;
  objects.set(path, png);
  const input = parseManifest(manifest());
  assert.equal(
    (await publishCatalogBottleImages(input, options))[0].action,
    "unchanged",
  );
  assert.deepEqual(downloaded, [path]);
  objectHashes.set(path, "0".repeat(64));
  await assert.rejects(
    publishCatalogBottleImages(input, options),
    /配信済み.*producer\/wine/,
  );
  assert.deepEqual(downloaded, [path]);
  assert.deepEqual(posts, []);
});

Deno.test("can preview drafts but will not publish without a per-image permission record", async () => {
  const { options, posts } = fixture();
  const { usagePermission: _permission, ...unconfirmed } = draftFile(
    "second-wine",
  );
  const input = parseManifest(manifest([draftFile("wine"), unconfirmed]));
  assert.equal((await publishCatalogBottleImages(input, options)).length, 2);
  await assert.rejects(
    publishCatalogBottleImages(input, { ...options, apply: true }),
    /許諾記録.*second-wine/,
  );
  assert.deepEqual(posts, []);
  const denied = {
    ...draftFile("wine"),
    usagePermission: {
      ...draftFile("wine").usagePermission,
      cutoutAllowed: false,
    },
  };
  assert.throws(() => parseManifest(manifest([denied])), /許諾記録/);
});

Deno.test("checks bucket privacy and reconciles existing delivery limits without changing objects", async () => {
  const {
    options,
    setDraftPublic,
    objects,
    bucketSettings,
    bucketUpdates,
    posts,
  } = fixture();
  const path = `${targetCuveeID}.png`;
  objects.set(path, png);
  Object.assign(bucketSettings, {
    public: true,
    file_size_limit: 8_000_000,
    allowed_mime_types: ["image/jpeg"],
  });
  await assert.rejects(
    publishCatalogBottleImages(parseManifest(manifest()), options),
    /--configure-target/,
  );
  assert.equal(
    await configureCatalogImageBucket(options.target, options.fetch),
    "updated",
  );
  assert.equal(
    await configureCatalogImageBucket(options.target, options.fetch),
    "unchanged",
  );
  assert.equal(bucketSettings.file_size_limit, 4_000_000);
  assert.equal(bucketSettings.public, false);
  assert.deepEqual(bucketSettings.allowed_mime_types, ["image/png"]);
  assert.deepEqual(bucketUpdates, [deliveryBucketPath]);
  assert.deepEqual(objects.get(path), png);
  setDraftPublic();
  await assert.rejects(
    publishCatalogBottleImages(parseManifest(manifest()), options),
    /下書き.*非公開/,
  );
  assert.deepEqual(posts, []);
});

Deno.test("preflights the whole batch before a bad hash or invalid PNG can write", async () => {
  const { options, posts, sourceObjects } = fixture();
  const input = parseManifest(manifest([
    draftFile("wine"),
    draftFile("second-wine", "a".repeat(64)),
  ]));
  await assert.rejects(
    publishCatalogBottleImages(input, { ...options, apply: true }),
    /SHA-256.*second-wine/,
  );
  assert.deepEqual(posts, []);

  const malformed = new Uint8Array(png);
  malformed[0] = 0;
  sourceObjects.set(draftFile("second-wine").objectPath, malformed);
  const validHashInput = parseManifest(manifest([
    draftFile("wine"),
    draftFile("second-wine"),
  ]));
  await assert.rejects(
    publishCatalogBottleImages(validHashInput, { ...options, apply: true }),
    /PNG.*second-wine/,
  );
  assert.deepEqual(posts, []);
});

Deno.test("refuses missing or ambiguous IDs and existing different images", async () => {
  const { options, cuvees, objects, posts } = fixture();
  const input = parseManifest(manifest());
  cuvees.delete("wine");
  await assert.rejects(
    publishCatalogBottleImages(input, { ...options, apply: true }),
    /銘柄.*producer\/wine/,
  );
  cuvees.set("wine", [targetCuveeID, secondCuveeID]);
  await assert.rejects(
    publishCatalogBottleImages(input, { ...options, apply: true }),
    /銘柄.*producer\/wine/,
  );
  cuvees.set("wine", [targetCuveeID]);
  objects.set(`${targetCuveeID}.png`, new Uint8Array([1, 2, 3]));
  await assert.rejects(
    publishCatalogBottleImages(input, { ...options, apply: true }),
    /配信済み.*producer\/wine/,
  );
  assert.deepEqual(posts, []);
});

Deno.test("a denied destination read never becomes an upload", async () => {
  const { options, posts, setDestinationReadStatus } = fixture();
  setDestinationReadStatus(403);
  await assert.rejects(
    publishCatalogBottleImages(parseManifest(manifest()), {
      ...options,
      apply: true,
    }),
    /403/,
  );
  assert.deepEqual(posts, []);
});

Deno.test("validates bucket, paths, duplicates and optional manifest metadata", () => {
  const {
    bytes: _bytes,
    sha256: _sha256,
    usagePermission: _permission,
    ...original
  } = draftFile("wine");
  assert.equal(
    parseManifest({ ...manifest(), files: [original] }).files.length,
    1,
  );
  assert.throws(() => parseManifest({ ...manifest(), bucket: "other" }));
  assert.throws(() =>
    parseManifest({
      ...manifest(),
      files: [{ ...original, objectPath: "example-v1/other/wine.png" }],
    })
  );
  assert.throws(() =>
    parseManifest({ ...manifest(), files: [original, original] })
  );
  assert.throws(() =>
    parseManifest({ ...manifest(), files: [{ ...original, bytes: "1" }] })
  );
});

const activePath = `${targetCuveeID}.png`;
const archivePath = `unpublished/replaced/${targetCuveeID}/${previousHash}.png`;
Deno.test("archives the existing bytes before replacing the same cuvée once", async () => {
  const { options, objects, writes, objectHashes, locks } = fixture();
  objects.set(activePath, previousPng);
  objectHashes.set(activePath, hash);
  const replacement = { ...options, replace: previousHash };
  const input = parseManifest(manifest());

  const [preview] = await publishCatalogBottleImages(input, replacement);
  assert.equal(preview.action, "replace");
  assert.deepEqual(writes, []);

  const applied = { ...replacement, apply: true };
  const [updated] = await publishCatalogBottleImages(input, applied);
  assert.equal(updated.action, "replaced");
  assert.deepEqual(objects.get(activePath), png);
  assert.deepEqual(objects.get(archivePath), previousPng);
  assert.equal(locks.has(targetCuveeID), false);
  assert.deepEqual(writes, [
    ["acquire", targetCuveeID],
    ["POST", archivePath],
    ["PUT", activePath],
    ["release", targetCuveeID],
  ]);

  const [repeated] = await publishCatalogBottleImages(input, applied);
  assert.equal(repeated.action, "already-replaced");
  assert.equal(writes.length, 4);
});

Deno.test("refuses to replace a changed image or an image without permission", async () => {
  const { options, objects, writes } = fixture();
  objects.set(activePath, previousPng);
  const input = parseManifest(manifest());
  const replacement = { ...options, replace: "a".repeat(64), apply: true };
  await assert.rejects(
    publishCatalogBottleImages(input, replacement),
    /差し替え前のSHA-256/,
  );
  const unconfirmed = draftFile("wine");
  const noPermission = parseManifest(manifest([{
    ...unconfirmed,
    usagePermission: undefined,
  }]));
  await assert.rejects(
    publishCatalogBottleImages(noPermission, {
      ...options,
      replace: previousHash,
    }),
    /許諾記録/,
  );
  assert.deepEqual(writes, []);
  assert.deepEqual(objects.get(activePath), previousPng);
});

Deno.test("preserves the old image, archive and lock if replacement cannot be verified", async () => {
  const { options, objects, writes, failNextReplacement, locks } = fixture();
  objects.set(activePath, previousPng);
  failNextReplacement();
  const input = parseManifest(manifest());
  const applied = { ...options, replace: previousHash, apply: true };

  await assert.rejects(
    publishCatalogBottleImages(input, applied),
    /配信結果を確認できません/,
  );
  assert.deepEqual(objects.get(activePath), previousPng);
  assert.deepEqual(objects.get(archivePath), previousPng);
  assert.equal(locks.has(targetCuveeID), true);
  await assert.rejects(
    publishCatalogBottleImages(input, applied),
    /差し替えロック/,
  );
  assert.equal(writes.filter(([method]) => method === "PUT").length, 1);
});

Deno.test("stops before writing when the archived image cannot be verified", async () => {
  const { options, objects, writes } = fixture();
  objects.set(activePath, previousPng);
  objects.set(archivePath, png);
  const applied = { ...options, replace: previousHash, apply: true };

  await assert.rejects(
    publishCatalogBottleImages(parseManifest(manifest()), applied),
    /退避画像のSHA-256/,
  );
  assert.deepEqual(objects.get(activePath), previousPng);
  assert.deepEqual(writes, [["acquire", targetCuveeID], [
    "release",
    targetCuveeID,
  ]]);
});
