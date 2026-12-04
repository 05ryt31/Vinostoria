import assert from "node:assert/strict";
import {
  parseManifest,
  publishCatalogBottleImages,
} from "./publish_catalog_bottle_images.ts";

const png = Uint8Array.fromBase64(
  "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jD1sAAAAASUVORK5CYII=",
);
const hash = Array.from(
  new Uint8Array(await crypto.subtle.digest("SHA-256", png)),
  (byte) => byte.toString(16).padStart(2, "0"),
).join("");
const producerID = "00000000-0000-4000-a000-000000000001";
const targetCuveeID = "00000000-0000-4000-a000-000000000002";
const secondCuveeID = "00000000-0000-4000-a000-000000000003";
const draftPath = "/storage/v1/object/authenticated/catalog-image-drafts/";
const deliveryReadPath = "/storage/v1/object/authenticated/catalog-images/";
const deliveryWritePath = "/storage/v1/object/catalog-images/";

function draftFile(cuveeSlug: string, sha256 = hash) {
  return {
    producerSlug: "producer",
    cuveeSlug,
    objectPath: `example-v1/producer/${cuveeSlug}.png`,
    sha256,
    width: 1,
    height: 1,
    bytes: png.byteLength,
  };
}

function manifest(files = [draftFile("wine")]) {
  return {
    bucket: "catalog-image-drafts",
    pathPrefix: "example-v1/",
    files,
  };
}

function fixture() {
  const objects = new Map<string, Uint8Array<ArrayBuffer>>();
  const sourceObjects = new Map([
    [draftFile("wine").objectPath, png],
    [draftFile("second-wine").objectPath, png],
  ]);
  const cuvees = new Map<string, string[]>([
    ["wine", [targetCuveeID]],
    ["second-wine", [secondCuveeID]],
  ]);
  const posts: string[] = [];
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
      assert.ok(url.pathname.startsWith(draftPath));
      const bytes = sourceObjects.get(url.pathname.slice(draftPath.length));
      return bytes ? new Response(bytes) : notFound();
    }

    assert.equal(url.hostname, "target.example.test");
    assert.equal(headers.get("apikey"), "sb_secret_target_fixture");
    if (url.pathname === "/rest/v1/producers") {
      assert.equal(url.searchParams.get("slug"), "eq.producer");
      return Response.json([{ id: producerID }]);
    }
    if (url.pathname === "/rest/v1/wine_cuvees") {
      assert.equal(url.searchParams.get("producer_id"), `eq.${producerID}`);
      const slug = url.searchParams.get("slug")?.replace(/^eq\./, "") ?? "";
      return Response.json(cuvees.get(slug)?.map((id) => ({ id })) ?? []);
    }
    if (url.pathname.startsWith(deliveryReadPath)) {
      if (destinationReadStatus !== undefined) {
        return Response.json({ error: "forbidden" }, {
          status: destinationReadStatus,
        });
      }
      const bytes = objects.get(url.pathname.slice(deliveryReadPath.length));
      return bytes ? new Response(bytes) : notFound();
    }
    assert.ok(url.pathname.startsWith(deliveryWritePath));
    assert.equal(init?.method, "POST");
    assert.equal(headers.get("content-type"), "image/png");
    assert.notEqual(headers.get("x-upsert"), "true");
    const key = url.pathname.slice(deliveryWritePath.length);
    posts.push(key);
    if (objects.has(key)) return new Response(null, { status: 409 });
    assert.ok(init?.body instanceof Uint8Array);
    objects.set(key, new Uint8Array(init.body));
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
    sourceObjects,
    cuvees,
    posts,
    setDestinationReadStatus: (status: number) => {
      destinationReadStatus = status;
    },
  };
}

Deno.test("plans from the target's slugs and applies the exact PNG once", async () => {
  const { options, objects, posts, cuvees } = fixture();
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

  const repeated = await publishCatalogBottleImages(input, {
    ...options,
    apply: true,
  });
  assert.equal(repeated[0].action, "unchanged");
  assert.deepEqual(posts, [`${targetCuveeID}.png`]);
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
  const { bytes: _bytes, sha256: _sha256, ...original } = draftFile("wine");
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
