#!/usr/bin/env node
// Extracts the i18n dictionaries from the original asmr-vsc TypeScript sources
// into JSON resources bundled with the Swift app.
//
// Usage: node Scripts/extract-locales.mjs <asmr-vsc-root> <output-dir>
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { createRequire } from "node:module";

const sourceRoot = process.argv[2];
const outDir = process.argv[3];
if (!sourceRoot || !outDir) {
  console.error("usage: extract-locales.mjs <asmr-vsc-root> <output-dir>");
  process.exit(1);
}

const require = createRequire(import.meta.url);
const esbuild = require(path.join(sourceRoot, "node_modules", "esbuild"));

const locales = { en: "en", ja: "ja", "zh-tw": "zh-tw" };
fs.mkdirSync(outDir, { recursive: true });

for (const [id, file] of Object.entries(locales)) {
  const entry = path.join(sourceRoot, "shared", "locales", `${file}.ts`);
  const result = esbuild.buildSync({
    entryPoints: [entry],
    bundle: true,
    format: "cjs",
    platform: "node",
    write: false,
    logLevel: "silent",
  });
  const code = result.outputFiles[0].text;
  const tmp = path.join(os.tmpdir(), `asmr-locale-${id}-${process.pid}.cjs`);
  fs.writeFileSync(tmp, code);
  const mod = require(tmp);
  fs.rmSync(tmp, { force: true });
  const dictionary = mod.en ?? mod.ja ?? mod.zhTw ?? {};
  fs.writeFileSync(
    path.join(outDir, `${id}.json`),
    `${JSON.stringify(dictionary, null, 2)}\n`,
  );
  console.log(`${id}: ${Object.keys(dictionary).length} entries`);
}
