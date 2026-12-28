// @desc: Cache https schema urls (stdin) and everything they $ref under the directory given
const fs = require("fs");
const path = require("path");

const dir = process.argv[2];
const seen = new Set();

const load = async (url) => {
  if (seen.has(url) || !url.startsWith("https://")) return;
  seen.add(url);
  const file = path.join(dir, encodeURIComponent(url));
  if (!fs.existsSync(file)) {
    const response = await fetch(url, { signal: AbortSignal.timeout(5000) });
    if (!response.ok) throw new Error(response.status);
    const partial = `${file}.${process.pid}`;
    fs.writeFileSync(partial, await response.text());
    fs.renameSync(partial, file);
  }
  const refs = fs.readFileSync(file, "utf8").matchAll(/"\$ref":\s*"([^"#]+)/g);
  await loadAll([...refs].map(([, ref]) => new URL(ref, url).href));
};

const loadAll = (urls) =>
  Promise.all(urls.map((url) => load(url).catch((e) => console.error(`yaml-schemas: ${url}: ${e.cause?.code ?? e.message}`))));

loadAll(fs.readFileSync(0, "utf8").split("\n").filter(Boolean));
