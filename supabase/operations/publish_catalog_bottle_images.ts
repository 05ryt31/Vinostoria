const draftBucket = "catalog-image-drafts";
const deliveryBucket = "catalog-images";
const maxImageBytes = 4_000_000;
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
};

type Manifest = { files: DraftImage[] };
type Project = { url: string; key: string };
type Options = {
  draft: Project;
  target: Project;
  apply?: boolean;
  fetch?: typeof fetch;
};

type PlannedImage = {
  producerSlug: string;
  cuveeSlug: string;
  draftObjectPath: string;
  targetObjectPath: string;
  sha256: string;
  action: "upload" | "uploaded" | "unchanged";
};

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

    paths.add(objectPath);
    return {
      producerSlug: file.producerSlug,
      cuveeSlug: file.cuveeSlug,
      objectPath,
      sha256: file.sha256,
      width,
      height,
      bytes,
    };
  });

  return { files };
}

export async function publishCatalogBottleImages(
  manifest: Manifest,
  options: Options,
): Promise<PlannedImage[]> {
  const request = options.fetch ?? fetch;
  const draft = connect(options.draft, request, "下書き");
  const target = connect(options.target, request, "配信先");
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
    const existing = await target.readImage(deliveryBucket, targetObjectPath);
    if (existing && (await sha256(existing)) !== hash) {
      throw new Error(`配信済み画像のSHA-256が異なります。 ${key}`);
    }

    plan.push({
      producerSlug: file.producerSlug,
      cuveeSlug: file.cuveeSlug,
      draftObjectPath: file.objectPath,
      targetObjectPath,
      sha256: hash,
      action: existing ? "unchanged" : "upload",
    });
  }

  if (!options.apply) return plan;

  for (const [index, item] of plan.entries()) {
    if (item.action !== "upload") continue;
    const { data, hash } = await sourceImage(draft, manifest.files[index]);
    if (hash !== item.sha256) {
      throw new Error(`事前確認後に下書き画像が変わりました。 ${keyFor(item)}`);
    }
    const response = await target.uploadImage(
      item.targetObjectPath,
      data,
    );
    if (!response.ok) {
      const concurrentCopy = response.status === 400 || response.status === 409
        ? await target.readImage(deliveryBucket, item.targetObjectPath)
        : null;
      if (concurrentCopy && (await sha256(concurrentCopy)) === item.sha256) {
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

function isObject(input: unknown): input is Record<string, unknown> {
  return typeof input === "object" && input !== null && !Array.isArray(input);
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
    params?: URLSearchParams,
    body?: Uint8Array<ArrayBuffer>,
  ): Promise<Response> {
    const url = new URL(path, baseURL);
    if (params) url.search = params.toString();
    const requestHeaders = new Headers(headers);
    if (body) {
      requestHeaders.set("content-type", "image/png");
      requestHeaders.set("x-upsert", "false");
    }
    try {
      return await request(url, {
        method: body ? "POST" : "GET",
        headers: requestHeaders,
        body,
        redirect: "error",
      });
    } catch {
      throw new Error(`${label}のSupabase APIに接続できません。 ${action}`);
    }
  }

  return {
    async findID(
      table: "producers" | "wine_cuvees",
      filters: Record<string, string>,
      description: string,
    ): Promise<string> {
      const params = new URLSearchParams({ select: "id", limit: "2" });
      for (const [name, value] of Object.entries(filters)) {
        params.set(name, `eq.${value}`);
      }
      const response = await send(`/rest/v1/${table}`, description, params);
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
    async readImage(
      bucket: string,
      path: string,
    ): Promise<Uint8Array<ArrayBuffer> | null> {
      const response = await send(
        `/storage/v1/object/authenticated/${bucket}/${path}`,
        path,
      );
      if (!response.ok) {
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
      if (Number(response.headers.get("content-length")) > maxImageBytes) {
        throw new Error(`配信用バケットの容量上限を超えています。 ${path}`);
      }
      const data = new Uint8Array(await response.arrayBuffer());
      if (data.byteLength > maxImageBytes) {
        throw new Error(`配信用バケットの容量上限を超えています。 ${path}`);
      }
      return data;
    },
    uploadImage(
      path: string,
      data: Uint8Array<ArrayBuffer>,
    ): Promise<Response> {
      return send(
        `/storage/v1/object/${deliveryBucket}/${path}`,
        path,
        undefined,
        data,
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
    "使い方: deno run [権限] supabase/operations/publish_catalog_bottle_images.ts <manifest.json> [--apply]";
  if (args.length === 1 && ["-h", "--help"].includes(args[0])) {
    console.log(usage);
    return;
  }
  const [path, flag] = args;
  if (
    !path || path.startsWith("-") || args.length > 2 ||
    (flag && flag !== "--apply")
  ) {
    throw new Error(usage);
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
  let input: unknown;
  try {
    input = JSON.parse(await Deno.readTextFile(path));
  } catch {
    throw new Error("マニフェストをJSONとして読み込めません。");
  }
  const apply = flag === "--apply";
  const images = await publishCatalogBottleImages(parseManifest(input), {
    draft: project("DRAFT"),
    target: project("TARGET"),
    apply,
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
