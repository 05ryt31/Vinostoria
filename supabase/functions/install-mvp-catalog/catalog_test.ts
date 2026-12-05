import assert from "node:assert/strict";
import initial from "./catalog.json" with { type: "json" };
import expansion from "./catalog-expansion.json" with { type: "json" };
import diWine from "./catalog-di-wine.json" with { type: "json" };
import diWineImages from "../../../docs/catalog-di-wine-images.json" with {
  type: "json",
};

type CatalogEntry = Pick<
  typeof expansion.entries[number],
  "producerSlug" | "producer" | "producerJa" | "slug" | "name" | "nameJa"
>;

type InitialCatalogEntry = CatalogEntry & {
  vintage?: number | null;
  isNonVintage?: boolean;
};

function normalizedName(name: string): string {
  return name.normalize("NFKD")
    .replace(/(\p{Script=Latin})\p{M}+/gu, "$1")
    .normalize("NFC")
    .toLowerCase()
    .replace(/[^\p{L}\p{N}]/gu, "");
}

function checkCatalogNames(entries: readonly CatalogEntry[]): void {
  const owners = new Map<string, string>();
  function claim(
    kind: "producer" | "cuvée",
    scope: string,
    name: string,
    id: string,
  ) {
    const key = `${kind}/${scope}/${normalizedName(name)}`;
    const previous = owners.get(key);
    assert(
      previous === undefined || previous === id,
      `Duplicate ${kind} name ${JSON.stringify(name)}: ${previous} and ${id}`,
    );
    owners.set(key, id);
  }

  for (const entry of entries) {
    const cuvee = `${entry.producerSlug}/${entry.slug}`;
    for (const name of [entry.producer, entry.producerJa]) {
      claim("producer", "", name, entry.producerSlug);
    }
    for (const name of [entry.name, entry.nameJa]) {
      claim("cuvée", entry.producerSlug, name, cuvee);
    }
  }
}

function checkCatalogIdentities(
  initialEntries: readonly InitialCatalogEntry[],
  expansionEntries: readonly CatalogEntry[],
): void {
  const initialCuvees = new Set<string>();
  const initialVintages = new Set<string>();
  const expandedCuvees = new Set<string>();

  for (const entry of initialEntries) {
    const cuvee = `${entry.producerSlug}/${entry.slug}`;
    const vintage = entry.isNonVintage ? "NV" : entry.vintage ?? "unknown";
    const row = `${cuvee}/${vintage}`;
    assert(!initialVintages.has(row), `Duplicate vintage: ${row}`);
    initialVintages.add(row);
    initialCuvees.add(cuvee);
  }

  for (const entry of expansionEntries) {
    const cuvee = `${entry.producerSlug}/${entry.slug}`;
    assert(
      !initialCuvees.has(cuvee) && !expandedCuvees.has(cuvee),
      `Duplicate cuvée: ${cuvee}`,
    );
    expandedCuvees.add(cuvee);
  }
  checkCatalogNames([...initialEntries, ...expansionEntries]);
}

const sample = {
  producerSlug: "example-domain",
  producer: "Domaine d’Été",
  producerJa: "ドメーヌ・デテ",
  slug: "reserve-rouge",
  name: "Réserve Rouge",
  nameJa: "レゼルヴ・ルージュ",
} satisfies CatalogEntry;

Deno.test("catalog does not repeat cuvée identities across the import files", () => {
  checkCatalogIdentities(initial, [...expansion.entries, ...diWine.entries]);
});

Deno.test("D-I Wine assets match their cuvée, vintage and permission records", () => {
  assert.deepEqual(
    diWineImages.files.map((file) =>
      [file.producerSlug, file.cuveeSlug, file.vintage].join("/")
    ).sort(),
    diWine.entries.map((entry) =>
      [entry.producerSlug, entry.slug, entry.vintage].join("/")
    ).sort(),
  );
  for (const file of diWineImages.files) {
    const source = new URL(file.sourceUrl);
    assert.equal(source.origin, "https://files.d-i.wine");
    assert.equal(file.usagePermission.appDisplayAllowed, true);
    assert.equal(file.usagePermission.cutoutAllowed, true);
    assert.equal(file.usagePermission.rightsHolder, "D-I Wine (d-i.wine)");
    assert.match(file.sha256, /^[0-9a-f]{64}$/);
  }
});

Deno.test("catalog identity accepts distinct vintages of one initial cuvée", () => {
  checkCatalogIdentities(
    [
      { ...sample, vintage: 2023 },
      { ...sample, vintage: 2024 },
      { ...sample, isNonVintage: true },
      sample,
    ],
    [],
  );
  assert.throws(
    () => checkCatalogIdentities([sample, { ...sample, vintage: null }], []),
    /Duplicate vintage/,
  );
  assert.throws(
    () => checkCatalogIdentities([{ ...sample, vintage: 2023 }], [sample]),
    /Duplicate cuvée/,
  );
});

Deno.test("catalog identity rejects the same producer under a different slug", () => {
  assert.throws(
    () =>
      checkCatalogIdentities([{ ...sample, vintage: 2023 }], [{
        ...sample,
        producerSlug: "domaine-d-ete",
        producer: "Domaine D'Ete",
      }]),
    /Duplicate producer name.*example-domain.*domaine-d-ete/,
  );
});

Deno.test("catalog identity rejects punctuation and accent variants of a cuvée", () => {
  assert.throws(
    () =>
      checkCatalogIdentities([{ ...sample, vintage: 2023 }], [{
        ...sample,
        slug: "red-reserve",
        name: "RESERVE-ROUGE",
      }]),
    /Duplicate cuvée name.*reserve-rouge.*red-reserve/,
  );
});

Deno.test("catalog identity rejects punctuation variants in Japanese labels", () => {
  assert.throws(
    () =>
      checkCatalogIdentities([{ ...sample, vintage: 2023 }], [{
        ...sample,
        slug: "red-reserve",
        name: "Red Reserve",
        nameJa: "レゼルヴ ルージュ",
      }]),
    /Duplicate cuvée name.*reserve-rouge.*red-reserve/,
  );
});
