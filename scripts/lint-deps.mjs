#!/usr/bin/env node
// Check deps.yaml for cycles, and (when sibling repositories are present)
// verify it stays consistent with each repository's ci/upstream.lock.
// Run from the gufo-ci repository root: node scripts/lint-deps.mjs
import { readFileSync, existsSync } from 'node:fs';

const text = readFileSync('deps.yaml', 'utf8');
const deps = {};
for (const m of text.matchAll(/^([A-Za-z0-9.\-]+):\s*\[([^\]]*)\]/gm)) {
  deps[m[1]] = m[2].split(',').map(s => s.trim()).filter(Boolean);
}

// Cycle detection (DFS, iterative coloring).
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
  if (visit(node, [])) break;
}
if (cycle) {
  console.error(`cycle detected: ${cycle.join(' -> ')}`);
  process.exit(1);
}
console.log(`deps.yaml is acyclic (${Object.keys(deps).length} entries).`);

// Cross-check against sibling ci/upstream.lock files when they exist.
const siblings = Object.keys(deps)
  .concat(...Object.values(deps))
  .filter((v, i, a) => a.indexOf(v) === i);
let checked = 0;
for (const repo of siblings) {
  const lock = `../${repo}/ci/upstream.lock`;
  if (!existsSync(lock)) continue;
  const pins = new Set();
  for (const line of readFileSync(lock, 'utf8').split(/\r?\n/)) {
    const m = line.match(/^([A-Za-z0-9.\-]+)=/);
    if (m) pins.add(m[1]);
  }
  for (const pin of pins) {
    if (!(deps[pin] ?? []).includes(repo)) {
      console.error(`inconsistent: ${repo} pins ${pin}, but deps.yaml does not list ${repo} under ${pin}`);
      process.exitCode = 1;
    }
  }
  checked++;
}
if (checked > 0) console.log(`Cross-checked ${checked} sibling upstream.lock files.`);
else console.log('No sibling repositories found locally; skipped the lock cross-check.');
