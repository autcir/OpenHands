#!/usr/bin/env node
/**
 * EROS Dev Studio - license inventory of the npm dependency tree.
 *
 * Reads package-lock.json (no network, no node_modules walk) and groups the
 * resolved packages by declared license, separating runtime from dev-only.
 *
 * Usage:
 *   node eros/scripts/license-inventory.mjs [repo-root] > eros/evidence/license-inventory.json
 */

import fs from 'node:fs';
import path from 'node:path';

const root = path.resolve(process.argv[2] ?? '.');
const lock = JSON.parse(fs.readFileSync(path.join(root, 'package-lock.json'), 'utf8'));

const PERMISSIVE = [
  /^MIT$/,
  /^ISC$/,
  /^0BSD$/,
  /^BSD-2-Clause$/,
  /^BSD-3-Clause$/,
  /^Apache-2.0$/,
  /^Unlicense$/,
  /^CC0-1.0$/,
  /^BlueOak-1.0.0$/,
  /^Python-2.0$/,
  /^WTFPL$/,
  /^Zlib$/,
];

const isPermissive = license => PERMISSIVE.some(re => re.test(license));

const byLicense = new Map();
const flags = [];
const missing = [];

for (const [name, meta] of Object.entries(lock.packages)) {
  if (!name) continue;
  const pkgName = name.replace(/^.*node_modules\//, '');
  const license = meta.license ?? null;
  const dev = meta.dev === true;

  if (!license) {
    missing.push({ package: pkgName, version: meta.version, dev });
    continue;
  }

  const key = `${license}${dev ? ' (dev)' : ''}`;
  byLicense.set(key, (byLicense.get(key) ?? 0) + 1);

  if (!isPermissive(license)) {
    flags.push({ package: pkgName, version: meta.version, license, dev });
  }
}

const sorted = [...byLicense.entries()].sort((a, b) => b[1] - a[1]);

const out = {
  schema: 'eros.license-inventory/1',
  generatedAt: new Date().toISOString(),
  source: 'package-lock.json',
  totals: {
    packages: Object.keys(lock.packages).length - 1,
    withLicense: Object.keys(lock.packages).length - 1 - missing.length,
    withoutLicense: missing.length,
    nonPermissive: flags.length,
  },
  byLicense: Object.fromEntries(sorted),
  nonPermissive: flags.sort((a, b) => a.package.localeCompare(b.package)),
  missingLicense: missing.sort((a, b) => a.package.localeCompare(b.package)),
};

process.stdout.write(`${JSON.stringify(out, null, 2)}\n`);
