const draftBucket = "catalog-image-drafts";
const deliveryBucket = "catalog-images";
const maxImageBytes = 4_000_000;
const deliverySettings = {
  public: false,
  file_size_limit: maxImageBytes,
  allowed_mime_types: ["image/png"],
};
const hashMetadataKey = "vinostoria_sha256";
const slugPattern = /^[a-z0-9]+(?:-[a-z0-9]+)*$/;
const uuidPattern =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;
const sha256Pattern = /^[0-9a-f]{64}$/;
const pngSignature = [137, 80, 78, 71, 13, 10, 26, 10];

type DraftImage = {
  producerSlug: string;
  cuveeSlug: string;
  objectPath: string;
  sha256?: string;
  width?: number;
  height?: number;
  bytes?: number;
  permissionConfirmed: boolean;
};

type Manifest = { files: DraftImage[] };
type Project = { url: string; key: string };
type Options = {
  draft: Project;
  target: Project;
  apply?: boolean;
  replace?: string;
  fetch?: typeof fetch;
};

type PlannedImage =
  & {
    producerSlug: string;
    cuveeSlug: string;
    draftObjectPath: string;
    targetObjectPath: string;
    sha256: string;
  }
  & (
    | { action: "upload" | "uploaded" | "unchanged" }
    | {
      action: "replace" | "replaced" | "already-replaced";
      previousSha256: string;
      archiveObjectPath: string;
    }
  );

export function parseManifest(input: unknown): Manifest {
  if (
    !isObject(input) || input.bucket !== draftBucket ||
    typeof input.pathPrefix !== "string" ||
    !input.pathPrefix.endsWith("/") ||
    !slugPattern.test(input.pathPrefix.slice(0, -1)) ||
    !Array.isArray(input.files) || input.files.length === 0
  ) {
    throw new Error(
      "カタログ画像マニフェストのバケット、パス、件数が不正です。",
    );
  }

  const prefix = input.pathPrefix;
  const paths = new Set<string>();
  const files = input.files.map((file: unknown, index): DraftImage => {
    if (
      !isObject(file) ||
      typeof file.producerSlug !== "string" ||
      !slugPattern.test(file.producerSlug) ||
      typeof file.cuveeSlug !== "string" || !slugPattern.test(file.cuveeSlug)
    ) {
      throw new Error(`マニフェストの ${index + 1} 件目のslugが不正です。`);
    }

    const key = `${file.producerSlug}/${file.cuveeSlug}`;
    const objectPath = `${prefix}${key}.png`;
    if (file.objectPath !== objectPath || paths.has(objectPath)) {
      throw new Error(`マニフェストのパスが不正または重複しています。 ${key}`);
    }
    if (
      file.sha256 !== undefined &&
      (typeof file.sha256 !== "string" || !sha256Pattern.test(file.sha256))
    ) {
      throw new Error(`マニフェストのSHA-256が不正です。 ${key}`);
    }
    const width = optionalPositiveInteger(file.width, "幅", key);
    const height = optionalPositiveInteger(file.height, "高さ", key);
    const bytes = optionalPositiveInteger(file.bytes, "容量", key);
    if (bytes !== undefined && bytes > maxImageBytes) {
      throw new Error(`配信用バケットの容量上限を超えています。 ${key}`);
    }

    const permission = file.usagePermission;
    const permissionConfirmed = permission !== undefined;
    if (
      permissionConfirmed &&
      (!isObject(permission) || permission.appDisplayAllowed !== true ||
        permission.cutoutAllowed !== true ||
        !nonblank(permission.rightsHolder) ||
        !nonblank(permission.evidence) || !nonblank(permission.terms) ||
        typeof permission.checkedOn !== "string" ||
        !/^\d{4}-\d{2}-\d{2}$/.test(permission.checkedOn) ||
        file.sha256 === undefined)
    ) {
      throw new Error(`画像の掲載・加工の許諾記録が不正です。 ${key}`);
    }

    paths.add(objectPath);
    return {
      producerSlug: file.producerSlug,
      cuveeSlug: file.cuveeSlug,
      objectPath,
      sha256: file.sha256,
      width,
      height,
      bytes,
      permissionConfirmed,
    };
  });

  return { files };
}

export async function publishCatalogBottleImages(
  manifest: Manifest,
  options: Options,
): Promise<PlannedImage[]> {
  const replace = options.replace;
  if (
    replace !== undefined &&
    (!sha256Pattern.test(replace) || manifest.files.length !== 1)
  ) {
    throw new Error(
      "差し替えには1銘柄のマニフェストと現在のSHA-256を指定してください。",
    );
  }
  if (options.apply || replace !== undefined) {
    const unconfirmed = manifest.files.find((file) =>
      !file.permissionConfirmed
    );
    if (unconfirmed) {
      throw new Error(
        `画像の掲載・加工の許諾記録がありません。 ${keyFor(unconfirmed)}`,
      );
    }
  }
  const request = options.fetch ?? fetch;
  const draft = connect(options.draft, request, "下書き");
  const target = connect(options.target, request, "配信先");
  if ((await draft.readBucket(draftBucket)).public) {
    throw new Error(`下書きバケット ${draftBucket} を非公開にしてください。`);
  }
  if (!hasDeliverySettings(await target.readBucket(deliveryBucket))) {
    throw new Error(
      "配信先バケットの設定が異なります。 --configure-target で修正してください。",
    );
  }
  const producers = new Map<string, string>();
  const targets = new Set<string>();
  const plan: PlannedImage[] = [];

  for (const file of manifest.files) {
    const key = keyFor(file);
    let producerID = producers.get(file.producerSlug);
    if (!producerID) {
      producerID = await target.findID(
        "producers",
        { slug: file.producerSlug },
        `生産者 ${file.producerSlug}`,
      );
      producers.set(file.producerSlug, producerID);
    }
    const cuveeID = await target.findID(
      "wine_cuvees",
      { producer_id: producerID, slug: file.cuveeSlug },
      `銘柄 ${key}`,
    );
    const targetObjectPath = `${cuveeID}.png`;
    if (targets.has(targetObjectPath)) {
      throw new Error(`配信先UUIDが重複しています。 ${key}`);
    }
    targets.add(targetObjectPath);

    const { hash } = await sourceImage(draft, file);
    const existingHash = await target.readDeliveryHash(
      targetObjectPath,
      options.apply === true || replace !== undefined,
    );
    const image = {
      producerSlug: file.producerSlug,
      cuveeSlug: file.cuveeSlug,
      draftObjectPath: file.objectPath,
      targetObjectPath,
      sha256: hash,
    };
    if (replace !== undefined) {
      if (
        replace === hash || (existingHash !== replace && existingHash !== hash)
      ) {
        throw new Error(
          `差し替え前のSHA-256が配信中の画像と一致しません。 ${key}`,
        );
      }
      const archiveObjectPath =
        `unpublished/replaced/${cuveeID}/${replace}.png`;
      if (existingHash === hash) {
        await verifyArchivedImage(target, archiveObjectPath, replace);
      }
      plan.push({
        ...image,
        previousSha256: replace,
        archiveObjectPath,
        action: existingHash === hash ? "already-replaced" : "replace",
      });
    } else {
      if (existingHash !== null && existingHash !== hash) {
        throw new Error(`配信済み画像のSHA-256が異なります。 ${key}`);
      }
      plan.push({
        ...image,
        action: existingHash === null ? "upload" : "unchanged",
      });
    }
  }

  if (!options.apply) return plan;

  for (const [index, item] of plan.entries()) {
    if (item.action !== "upload" && item.action !== "replace") continue;
    const { data, hash } = await sourceImage(draft, manifest.files[index]);
    if (hash !== item.sha256) {
      throw new Error(`事前確認後に下書き画像が変わりました。 ${keyFor(item)}`);
    }
    if (item.action === "replace") {
      await replaceDeliveryImage(target, item, data);
      item.action = "replaced";
      continue;
    }
    const response = await target.uploadImage(
      item.targetObjectPath,
      data,
      hash,
    );
    if (!response.ok) {
      const concurrentHash = response.status === 400 || response.status === 409
        ? await target.readDeliveryHash(item.targetObjectPath, true)
        : null;
      if (concurrentHash === item.sha256) {
        item.action = "unchanged";
        continue;
      }
      throw new Error(
        `画像の登録に失敗しました (HTTP ${response.status})。 ${keyFor(item)}`,
      );
    }

    const written = await target.readImage(
      deliveryBucket,
      item.targetObjectPath,
    );
    if (!written || (await sha256(written)) !== item.sha256) {
      throw new Error(`登録後の画像を確認できません。 ${keyFor(item)}`);
    }
    item.action = "uploaded";
  }

  return plan;
}

async function verifyArchivedImage(
  target: ReturnType<typeof connect>,
  path: string,
  expectedHash: string,
): Promise<void> {
  if (await target.readDeliveryHash(path, true) !== expectedHash) {
    throw new Error(`退避画像のSHA-256を確認できません。 ${path}`);
  }
}

async function replaceDeliveryImage(
  target: ReturnType<typeof connect>,
  image: Extract<PlannedImage, { previousSha256: string }>,
  data: Uint8Array<ArrayBuffer>,
): Promise<void> {
  const { targetObjectPath, archiveObjectPath, previousSha256 } = image;
  const previous = await target.readImage(deliveryBucket, targetObjectPath);
  if (!previous || await sha256(previous) !== previousSha256) {
    throw new Error(`差し替え前のSHA-256が変わりました。 ${targetObjectPath}`);
  }

  const cuveeID = targetObjectPath.slice(0, -".png".length);
  const operationID = crypto.randomUUID();
  if (!await target.changeReplacementLock("acquire", cuveeID, operationID)) {
    throw new Error(`差し替えロックを取得できません。 ${cuveeID}`);
  }

  let releaseLock = true;
  try {
    if (await target.readDeliveryHash(archiveObjectPath, true) === null) {
      const archive = await target.uploadImage(
        archiveObjectPath,
        previous,
        previousSha256,
      );
      if (!archive.ok && archive.status !== 400 && archive.status !== 409) {
        throw new Error(
          `旧画像を退避できません (HTTP ${archive.status})。 ${archiveObjectPath}`,
        );
      }
    }
    await verifyArchivedImage(target, archiveObjectPath, previousSha256);
    if (
      await target.readDeliveryHash(targetObjectPath, true) !== previousSha256
    ) {
      throw new Error(
        `差し替え前のSHA-256が変わりました。 ${targetObjectPath}`,
      );
    }

    releaseLock = false;
    await target.uploadImage(targetObjectPath, data, image.sha256, "PUT").catch(
      () => null,
    );
    const published = await target.readDeliveryHash(targetObjectPath, true)
      .catch(() => null);
    if (published !== image.sha256) {
      throw new Error(
        `差し替え後の配信結果を確認できません。 ${cuveeID} (${operationID})`,
      );
    }
    releaseLock = true;
  } finally {
    if (releaseLock) {
      await target.changeReplacementLock("release", cuveeID, operationID);
    }
  }
}

function isObject(input: unknown): input is Record<string, unknown> {
  return typeof input === "object" && input !== null && !Array.isArray(input);
}

function nonblank(value: unknown): value is string {
  return typeof value === "string" && value.trim().length > 0;
}

function hasDeliverySettings(bucket: Record<string, unknown>): boolean {
  return bucket.public === deliverySettings.public &&
    bucket.file_size_limit === deliverySettings.file_size_limit &&
    Array.isArray(bucket.allowed_mime_types) &&
    bucket.allowed_mime_types.length === 1 &&
    bucket.allowed_mime_types[0] === deliverySettings.allowed_mime_types[0];
}

export async function configureCatalogImageBucket(
  project: Project,
  request: typeof fetch = fetch,
): Promise<"unchanged" | "updated"> {
  const target = connect(project, request, "配信先");
  if (hasDeliverySettings(await target.readBucket(deliveryBucket))) {
    return "unchanged";
  }
  await target.updateDeliverySettings();
  if (!hasDeliverySettings(await target.readBucket(deliveryBucket))) {
    throw new Error(
      `配信先バケット ${deliveryBucket} の設定を確認できません。`,
    );
  }
  return "updated";
}

function optionalPositiveInteger(
  value: unknown,
  name: string,
  key: string,
): number | undefined {
  if (value === undefined) return undefined;
  if (typeof value !== "number" || !Number.isSafeInteger(value) || value < 1) {
    throw new Error(`マニフェストの${name}が不正です。 ${key}`);
  }
  return value;
}

function keyFor(image: Pick<DraftImage, "producerSlug" | "cuveeSlug">): string {
  return `${image.producerSlug}/${image.cuveeSlug}`;
}

function connect(project: Project, request: typeof fetch, label: string) {
  let baseURL: URL;
  try {
    baseURL = new URL(project.url);
  } catch {
    throw new Error(`${label}のSupabase API URLが不正です。`);
  }
  const loopback = ["localhost", "127.0.0.1", "[::1]"].includes(
    baseURL.hostname,
  );
  if (
    (baseURL.protocol !== "https:" &&
      !(baseURL.protocol === "http:" && loopback)) ||
    baseURL.username || baseURL.password || baseURL.search || baseURL.hash ||
    baseURL.pathname !== "/"
  ) {
    throw new Error(`${label}のSupabase API URLが不正です。`);
  }

  const headers = new Headers();
  if (/^sb_secret_[A-Za-z0-9_-]+$/.test(project.key)) {
    headers.set("apikey", project.key);
  } else if (
    /^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(project.key)
  ) {
    headers.set("apikey", project.key);
    headers.set("authorization", `Bearer ${project.key}`);
  } else {
    throw new Error(`${label}のSupabaseサービスキーが不正です。`);
  }

  async function send(
    path: string,
    action: string,
    options: {
      params?: URLSearchParams;
      method?: "POST" | "PUT";
      body?: BodyInit;
      headers?: Record<string, string>;
    } = {},
  ): Promise<Response> {
    const url = new URL(path, baseURL);
    if (options.params) url.search = options.params.toString();
    const requestHeaders = new Headers(headers);
    for (const [name, value] of Object.entries(options.headers ?? {})) {
      requestHeaders.set(name, value);
    }
    try {
      return await request(url, {
        method: options.method ?? "GET",
        headers: requestHeaders,
        body: options.body,
        redirect: "error",
      });
    } catch {
      throw new Error(`${label}のSupabase APIに接続できません。 ${action}`);
    }
  }

  async function lookupObject(
    route: string,
    path: string,
  ): Promise<Response | null> {
    const response = await send(`/storage/v1/object/${route}`, path);
    if (response.ok) return response;
    if (response.status === 400 || response.status === 404) {
      const error: unknown = await response.json().catch(() => null);
      if (
        isObject(error) &&
        (error.statusCode === "404" || error.statusCode === 404) &&
        (error.error === "not_found" || error.error === "Not Found" ||
          error.code === "NoSuchKey")
      ) return null;
    }
    throw new Error(
      `画像の取得に失敗しました (HTTP ${response.status})。 ${path}`,
    );
  }

  async function readImage(bucket: string, path: string) {
    const response = await lookupObject(
      `authenticated/${bucket}/${path}`,
      path,
    );
    if (!response) return null;
    if (Number(response.headers.get("content-length")) > maxImageBytes) {
      throw new Error(`配信用バケットの容量上限を超えています。 ${path}`);
    }
    const data = new Uint8Array(await response.arrayBuffer());
    if (data.byteLength > maxImageBytes) {
      throw new Error(`配信用バケットの容量上限を超えています。 ${path}`);
    }
    return data;
  }

  return {
    async readBucket(bucket: string): Promise<Record<string, unknown>> {
      const response = await send(`/storage/v1/bucket/${bucket}`, bucket);
      if (!response.ok) {
        throw new Error(
          `バケットを確認できません (HTTP ${response.status})。 ${bucket}`,
        );
      }
      const data: unknown = await response.json();
      if (
        !isObject(data) || data.id !== bucket ||
        typeof data.public !== "boolean"
      ) {
        throw new Error(`バケット情報が不正です。 ${bucket}`);
      }
      return data;
    },
    async updateDeliverySettings(): Promise<void> {
      const response = await send(
        `/storage/v1/bucket/${deliveryBucket}`,
        deliveryBucket,
        {
          method: "PUT",
          body: JSON.stringify(deliverySettings),
          headers: { "content-type": "application/json" },
        },
      );
      if (!response.ok) {
        throw new Error(
          `配信先バケットの設定を更新できません (HTTP ${response.status})。`,
        );
      }
    },
    async findID(
      table: "producers" | "wine_cuvees",
      filters: Record<string, string>,
      description: string,
    ): Promise<string> {
      const params = new URLSearchParams({ select: "id", limit: "2" });
      for (const [name, value] of Object.entries(filters)) {
        params.set(name, `eq.${value}`);
      }
      const response = await send(`/rest/v1/${table}`, description, { params });
      if (!response.ok) {
        throw new Error(
          `照合に失敗しました (HTTP ${response.status})。 ${description}`,
        );
      }
      const data: unknown = await response.json().catch(() => null);
      if (
        !Array.isArray(data) || data.length !== 1 || !isObject(data[0]) ||
        typeof data[0].id !== "string" || !uuidPattern.test(data[0].id)
      ) {
        throw new Error(`対象環境で1件のUUIDに照合できません。 ${description}`);
      }
      return data[0].id;
    },
    readImage,
    async readDeliveryHash(
      path: string,
      verifyContent: boolean,
    ): Promise<string | null> {
      if (!verifyContent) {
        const response = await lookupObject(
          `info/authenticated/${deliveryBucket}/${path}`,
          path,
        );
        if (!response) return null;
        const data: unknown = await response.json();
        if (!isObject(data) || data.name !== path) {
          throw new Error(`配信済み画像のメタデータが不正です。 ${path}`);
        }
        const hash = isObject(data.metadata)
          ? data.metadata[hashMetadataKey]
          : null;
        if (typeof hash === "string" && sha256Pattern.test(hash)) return hash;
      }
      const image = await readImage(deliveryBucket, path);
      return image ? sha256(image) : null;
    },
    async changeReplacementLock(
      action: "acquire" | "release",
      cuveeID: string,
      operationID: string,
    ): Promise<boolean> {
      const response = await send(
        `/rest/v1/rpc/${action}_catalog_image_replacement_lock`,
        `差し替えロック ${cuveeID} (${operationID})`,
        {
          method: "POST",
          body: JSON.stringify({
            p_cuvee_id: cuveeID,
            p_operation_id: operationID,
          }),
          headers: { "content-type": "application/json" },
        },
      );
      const result: unknown = await response.json().catch(() => null);
      if (!response.ok || typeof result !== "boolean") {
        throw new Error(
          `差し替えロックの状態を確認できません (HTTP ${response.status})。 ${cuveeID} (${operationID})`,
        );
      }
      if (action === "release" && !result) {
        throw new Error(
          `差し替えロックを解除できません。 ${cuveeID} (${operationID})`,
        );
      }
      return result;
    },
    uploadImage(
      path: string,
      data: Uint8Array<ArrayBuffer>,
      hash: string,
      method: "POST" | "PUT" = "POST",
    ): Promise<Response> {
      return send(
        `/storage/v1/object/${deliveryBucket}/${path}`,
        path,
        {
          method,
          body: data,
          headers: {
            "content-type": "image/png",
            "x-upsert": "false",
            "x-metadata": btoa(JSON.stringify({ [hashMetadataKey]: hash })),
          },
        },
      );
    },
  };
}

async function sourceImage(
  draft: ReturnType<typeof connect>,
  image: DraftImage,
) {
  const data = await draft.readImage(draftBucket, image.objectPath);
  if (!data) {
    throw new Error(`下書き画像が見つかりません。 ${image.objectPath}`);
  }
  const dimensions = pngDimensions(data);
  if (!dimensions) {
    throw new Error(
      `下書き画像がPNGとして読み取れません。 ${image.objectPath}`,
    );
  }
  if (
    (image.width !== undefined && image.width !== dimensions.width) ||
    (image.height !== undefined && image.height !== dimensions.height) ||
    (image.bytes !== undefined && image.bytes !== data.byteLength)
  ) {
    throw new Error(
      `下書き画像の画素数または容量が異なります。 ${image.objectPath}`,
    );
  }
  const hash = await sha256(data);
  if (image.sha256 !== undefined && image.sha256 !== hash) {
    throw new Error(`下書き画像のSHA-256が異なります。 ${image.objectPath}`);
  }
  return { data, hash };
}

function pngDimensions(data: Uint8Array<ArrayBuffer>) {
  if (
    data.length < 45 ||
    !pngSignature.every((byte, index) => data[index] === byte)
  ) {
    return null;
  }
  const chunks = new DataView(data.buffer, data.byteOffset, data.byteLength);
  const ihdr = 0x49484452;
  const idat = 0x49444154;
  const iend = 0x49454e44;
  if (chunks.getUint32(8) !== 13 || chunks.getUint32(12) !== ihdr) return null;
  const width = chunks.getUint32(16);
  const height = chunks.getUint32(20);
  if (!width || !height) return null;

  let hasImageData = false;
  for (let offset = 33; offset + 12 <= data.length;) {
    const length = chunks.getUint32(offset);
    const name = chunks.getUint32(offset + 4);
    offset += length + 12;
    if (offset > data.length) return null;
    if (name === idat) hasImageData = true;
    if (name === iend) {
      return hasImageData && length === 0 && offset === data.length
        ? { width, height }
        : null;
    }
  }
  return null;
}

async function sha256(data: Uint8Array<ArrayBuffer>): Promise<string> {
  const hash = new Uint8Array(await crypto.subtle.digest("SHA-256", data));
  return hash.toHex();
}

async function main(args: string[]) {
  const usage =
    "使い方: deno run [権限] supabase/operations/publish_catalog_bottle_images.ts <manifest.json> [--replace <現在のSHA-256>] [--apply] | --configure-target";
  if (args.length === 1 && ["-h", "--help"].includes(args[0])) {
    console.log(usage);
    return;
  }
  const project = (kind: "DRAFT" | "TARGET"): Project => {
    const url = Deno.env.get(`VINOSTORIA_${kind}_API_URL`);
    const key = Deno.env.get(`VINOSTORIA_${kind}_SERVICE_KEY`);
    if (!url || !key) {
      throw new Error(
        `VINOSTORIA_${kind}_API_URL と VINOSTORIA_${kind}_SERVICE_KEY を設定してください。`,
      );
    }
    return { url, key };
  };
  if (args.length === 1 && args[0] === "--configure-target") {
    const result = await configureCatalogImageBucket(project("TARGET"));
    console.log(JSON.stringify({ bucket: deliveryBucket, result }));
    return;
  }
  const [path, ...flags] = args;
  const apply = flags.at(-1) === "--apply";
  const replacement = apply ? flags.slice(0, -1) : flags;
  const [flag, replace] = replacement;
  if (
    !path || path.startsWith("-") ||
    (replacement.length !== 0 &&
      (replacement.length !== 2 || flag !== "--replace" ||
        !sha256Pattern.test(replace)))
  ) {
    throw new Error(usage);
  }
  let input: unknown;
  try {
    input = JSON.parse(await Deno.readTextFile(path));
  } catch {
    throw new Error("マニフェストをJSONとして読み込めません。");
  }
  const images = await publishCatalogBottleImages(parseManifest(input), {
    draft: project("DRAFT"),
    target: project("TARGET"),
    apply,
    replace,
  });
  console.log(
    JSON.stringify({ mode: apply ? "apply" : "dry-run", images }, null, 2),
  );
}

if (import.meta.main) {
  try {
    await main(Deno.args);
  } catch (error) {
    console.error(
      error instanceof Error
        ? error.message
        : "画像の配信処理が中断されました。",
    );
    Deno.exitCode = 1;
  }
}
