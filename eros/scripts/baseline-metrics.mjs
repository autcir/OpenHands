#!/usr/bin/env node
/**
 * EROS Dev Studio - baseline metrics of the upstream fork.
 *
 * Read-only. Walks the tracked files of the repository and emits a JSON
 * snapshot: file counts, lines of code per area, routes, tests, markers,
 * dependency counts and the biggest files.
 *
 * Usage:
 *   node eros/scripts/baseline-metrics.mjs [repo-root] > eros/evidence/<name>.json
 */

import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';

const root = path.resolve(process.argv[2] ?? '.');

const LOC_EXT = new Set([
  'ts',
  'tsx',
  'js',
  'mjs',
  'cjs',
  'json',
  'md',
  'mdx',
  'yml',
  'yaml',
  'sh',
  'css',
  'html',
  'py',
  'toml',
  'sql',
  'svg',
  'txt',
]);

const BINARY_EXT = new Set([
  'png',
  'jpg',
  'jpeg',
  'gif',
  'webp',
  'ico',
  'icns',
  'woff',
  'woff2',
  'ttf',
  'otf',
  'mp4',
  'webm',
  'mov',
  'pdf',
  'zip',
  'gz',
  'tgz',
  'wasm',
  'jar',
  'bin',
]);

function git(args) {
  return execFileSync('git', args, { cwd: root, encoding: 'utf8' });
}

function extOf(file) {
  const base = path.basename(file);
  const idx = base.lastIndexOf('.');
  return idx <= 0 ? '' : base.slice(idx + 1).toLowerCase();
}

function topArea(file) {
  const parts = file.split('/');
  if (parts.length === 1) return '<root>';
  if (parts[0] === 'src') return `src/${parts[1] ?? ''}`;
  if (parts[0] === 'tests') return `tests/${parts[1] ?? ''}`;
  return parts[0];
}

function bump(bag, key, files, lines) {
  bag[key] ??= { files: 0, lines: 0 };
  bag[key].files += files;
  bag[key].lines += lines;
}

const files = git(['ls-files', '-z']).split('\0').filter(Boolean);

const byExtension = {};
const byArea = {};
const byAreaTs = {};
const biggest = [];
const markers = { todo: 0, fixme: 0, hack: 0, tsIgnore: 0, eslintDisable: 0 };
const tests = { unit: [], e2e: [] };
let totalLines = 0;

for (const file of files) {
  const abs = path.join(root, file);
  const ext = extOf(file);
  let size = 0;
  try {
    size = fs.statSync(abs).size;
  } catch {
    continue;
  }

  let lines = 0;
  const text = LOC_EXT.has(ext) && !BINARY_EXT.has(ext);
  if (text) {
    try {
      const content = fs.readFileSync(abs, 'utf8');
      for (let i = 0; i < content.length; i += 1) if (content.charCodeAt(i) === 10) lines += 1;
      if (content.length && content.charCodeAt(content.length - 1) !== 10) lines += 1;

      if (ext === 'ts' || ext === 'tsx' || ext === 'js' || ext === 'mjs' || ext === 'cjs') {
        markers.todo += (content.match(/\bTODO\b/g) ?? []).length;
        markers.fixme += (content.match(/\bFIXME\b/g) ?? []).length;
        markers.hack += (content.match(/\bHACK\b/g) ?? []).length;
        markers.tsIgnore += (content.match(/@ts-ignore|@ts-expect-error/g) ?? []).length;
        markers.eslintDisable += (content.match(/eslint-disable/g) ?? []).length;
      }
    } catch {
      lines = 0;
    }
  }

  bump(byExtension, ext || '<none>', 1, lines);
  bump(byArea, topArea(file), 1, lines);
  if (ext === 'ts' || ext === 'tsx') bump(byAreaTs, topArea(file), 1, lines);
  totalLines += lines;

  if (/\.(test|spec)\.[cm]?[tj]sx?$/.test(file)) tests.unit.push(file);
  else if (file.startsWith('tests/e2e/')) tests.e2e.push(file);

  biggest.push({ file, bytes: size, lines });
}

biggest.sort((a, b) => b.bytes - a.bytes);

const routes = files
  .filter(f => f.startsWith('src/routes/') && /\.tsx?$/.test(f))
  .map(f => ({ route: path.basename(f).replace(/\.tsx?$/, ''), lines: biggest.find(b => b.file === f)?.lines ?? 0 }))
  .sort((a, b) => a.route.localeCompare(b.route));

const pkg = JSON.parse(fs.readFileSync(path.join(root, 'package.json'), 'utf8'));
const lock = JSON.parse(fs.readFileSync(path.join(root, 'package-lock.json'), 'utf8'));

const snapshot = {
  schema: 'eros.baseline-metrics/1',
  generatedAt: new Date().toISOString(),
  upstream: {
    repo: 'OpenHands/OpenHands',
    package: pkg.name,
    version: pkg.version,
    commit: git(['rev-parse', 'HEAD']).trim(),
    commitDate: git(['log', '-1', '--format=%cI']).trim(),
    commitSubject: git(['log', '-1', '--format=%s']).trim(),
    shallow: fs.existsSync(path.join(root, '.git/shallow')),
  },
  totals: {
    trackedFiles: files.length,
    textLines: totalLines,
    directories: new Set(files.map(f => path.dirname(f))).size,
  },
  byExtension: Object.fromEntries(Object.entries(byExtension).sort((a, b) => b[1].files - a[1].files)),
  byArea: Object.fromEntries(Object.entries(byArea).sort((a, b) => b[1].lines - a[1].lines)),
  tsLinesByArea: Object.fromEntries(Object.entries(byAreaTs).sort((a, b) => b[1].lines - a[1].lines)),
  routes: { count: routes.length, items: routes },
  tests: {
    unitFiles: tests.unit.length,
    e2eFiles: tests.e2e.length,
    unitLines: tests.unit.reduce((sum, f) => sum + (biggest.find(b => b.file === f)?.lines ?? 0), 0),
    e2eLines: tests.e2e.reduce((sum, f) => sum + (biggest.find(b => b.file === f)?.lines ?? 0), 0),
  },
  markers,
  dependencies: {
    runtime: Object.keys(pkg.dependencies ?? {}).length,
    dev: Object.keys(pkg.devDependencies ?? {}).length,
    optional: Object.keys(pkg.optionalDependencies ?? {}).length,
    lockfilePackages: Object.keys(lock.packages ?? {}).length,
    engines: pkg.engines ?? {},
    packageManager: pkg.packageManager ?? null,
    pinnedExact: Object.values(pkg.dependencies ?? {}).every(v => /^\d+\.\d+\.\d+/.test(v)),
  },
  biggestFiles: biggest.slice(0, 25),
};

process.stdout.write(`${JSON.stringify(snapshot, null, 2)}\n`);
