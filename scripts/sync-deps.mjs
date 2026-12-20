#!/usr/bin/env node
// Regenerate deps.yaml from every non-archived HiltonRoscoe/gufo-* repository's
// root ci/upstream.lock via the GitHub REST API, and verify the resulting graph
// is acyclic.
//
// Usage:
//   GH_TOKEN=... node scripts/sync-deps.mjs [--org HiltonRoscoe] [--out deps.yaml] [--dry-run]
import { writeFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';

const args = process.argv.slice(2);
let org = 'HiltonRoscoe';
let outPath = 'deps.yaml';
let dryRun = false;

for (let i = 0; i < args.length; i++) {
  if (args[i] === '--org' && args[i + 1]) org = args[++i];
  else if (args[i] === '--out' && args[i + 1]) outPath = args[++i];
  else if (args[i] === '--dry-run') dryRun = true;
}

function getToken() {
  if (process.env.GUFO_TOKEN) return process.env.GUFO_TOKEN.trim();
  if (process.env.GH_TOKEN) return process.env.GH_TOKEN.trim();
  if (process.env.GITHUB_TOKEN) return process.env.GITHUB_TOKEN.trim();
  try {
    return execFileSync('gh', ['auth', 'token'], { encoding: 'utf8' }).trim();
  } catch {
    throw new Error('Set GUFO_TOKEN, GH_TOKEN, or authenticate with gh.');
  }
}

const token = getToken();
const headers = {
  Authorization: `Bearer ${token}`,
  Accept: 'application/vnd.github+json',
  'X-GitHub-Api-Version': '2022-11-28',
  'User-Agent': 'gufo-ci-sync-deps',
};

async function fetchJson(url) {
  const res = await fetch(url, { headers });
  if (res.status === 404 && url.endsWith('/contents/ci/upstream.lock')) return null;
  if (!res.ok) {
    throw new Error(`HTTP ${res.status} for ${url}: ${await res.text()}`);
  }
  return res.json();
}

async function listGufoRepos() {
  const repos = [];
  for (let page = 1; ; page++) {
    const batch = await fetchJson(
      `https://api.github.com/orgs/${org}/repos?per_page=100&page=${page}&type=all`
    );
    if (!batch || batch.length === 0) break;
    for (const r of batch) {
      if (!r.archived && r.name.startsWith('gufo-')) {
        repos.push(r.name);
      }
    }
    if (batch.length < 100) break;
  }
  return repos.sort();
}

async function readUpstreamLock(repo) {
  const data = await fetchJson(
    `https://api.github.com/repos/${org}/${repo}/contents/ci/upstream.lock`
  );
  if (!data || !data.content) return [];
  const text = Buffer.from(data.content, 'base64').toString('utf8');
  const pins = [];
  for (const raw of text.split(/\r?\n/)) {
    const line = raw.trim();
    if (!line || line.startsWith('#')) continue;
    const eq = line.indexOf('=');
    if (eq <= 0) continue;
    const dep = line.slice(0, eq).trim();
    if (dep) pins.push(dep);
  }
  return pins;
}

function detectCycle(deps) {
  const state = {};
  let cycle = null;
  function visit(node, stack) {
    if (state[node] === 1) {
      cycle = [...stack.slice(stack.indexOf(node)), node];
      return true;
    }
    if (state[node] === 2) return false;
    state[node] = 1;
    stack.push(node);
    for (const next of deps[node] ?? []) {
      if (visit(next, stack)) return true;
    }
    stack.pop();
    state[node] = 2;
    return false;
  }
  for (const node of Object.keys(deps)) {
    if (visit(node, [])) return cycle;
  }
  return null;
}

async function main() {
  const repos = await listGufoRepos();
  console.log(`Found ${repos.length} non-archived ${org}/gufo-* repositories.`);

  const depMap = new Map();
  let lockCount = 0;

  // Fetch locks with modest concurrency to stay friendly to GitHub rate limits.
  const concurrency = 10;
  for (let i = 0; i < repos.length; i += concurrency) {
    const slice = repos.slice(i, i + concurrency);
    const results = await Promise.all(
      slice.map(async (repo) => ({ repo, pins: await readUpstreamLock(repo) }))
    );
    for (const { repo, pins } of results) {
      if (pins.length === 0) continue;
      lockCount++;
      for (const dep of pins) {
        if (!depMap.has(dep)) depMap.set(dep, new Set());
        depMap.get(dep).add(repo);
      }
    }
  }

  // Topological-ish stable ordering: core infra first, then alphabetical.
  const coreOrder = [
    'gufo-citation',
    'gufo-coverage',
    'gufo-harness',
    'gufo-markup',
  ];
  const sortedKeys = [...depMap.keys()].sort((a, b) => {
    const ia = coreOrder.indexOf(a);
    const ib = coreOrder.indexOf(b);
    if (ia !== -1 && ib !== -1) return ia - ib;
    if (ia !== -1) return -1;
    if (ib !== -1) return 1;
    return a.localeCompare(b);
  });

  const depsObj = {};
  const lines = [
    '# gufo-* family dependency graph — direct dependents per repository.',
    '# Single source of truth for cascade fan-out (gufo-notify workflow).',
    '# Generated from each repository\'s root ci/upstream.lock via: node scripts/sync-deps.mjs',
    '# The archetype template lock is not a repository and is not included.',
    '# The graph must stay acyclic.',
    '# Verify with: node scripts/lint-deps.mjs',
    '',
  ];

  for (const key of sortedKeys) {
    const dependents = [...depMap.get(key)].sort();
    depsObj[key] = dependents;
    lines.push(`${key}: [${dependents.join(', ')}]`);
  }
  lines.push('');

  const cycle = detectCycle(depsObj);
  if (cycle) {
    console.error(`Cycle detected: ${cycle.join(' -> ')}`);
    process.exit(1);
  }

  const output = lines.join('\n');
  console.log(
    `Built acyclic graph: ${sortedKeys.length} upstream entries across ${lockCount} repositories with ci/upstream.lock.`
  );
  if (dryRun) {
    process.stdout.write(output);
  } else {
    writeFileSync(outPath, output, 'utf8');
    console.log(`Wrote ${outPath}.`);
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
