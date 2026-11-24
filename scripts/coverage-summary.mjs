#!/usr/bin/env node
// Summarize a coverage registry (ontology/coverage.ttl) as markdown.
// Best-effort: counts cov:status literals and cov:owningPhase values.
// Usage: node coverage-summary.mjs <coverage.ttl>
import { readFileSync } from 'node:fs';

const file = process.argv[2];
if (!file) {
  console.error('usage: coverage-summary.mjs <coverage.ttl>');
  process.exit(2);
}
const text = readFileSync(file, 'utf8');

const statuses = new Map();
for (const m of text.matchAll(/cov:status\s+"([^"]+)"/g)) {
  statuses.set(m[1], (statuses.get(m[1]) ?? 0) + 1);
}
const phases = new Map();
for (const m of text.matchAll(/cov:owningPhase\s+"([^"]+)"/g)) {
  phases.set(m[1], (phases.get(m[1]) ?? 0) + 1);
}
const total = [...statuses.values()].reduce((a, b) => a + b, 0);

const lines = [];
if (total === 0) {
  lines.push('No `cov:status` entries found (different registry vocabulary?).');
} else {
  lines.push('| Status | Leaves |');
  lines.push('|---|---|');
  for (const [s, n] of [...statuses.entries()].sort()) lines.push(`| ${s} | ${n} |`);
  lines.push(`| **total** | ${total} |`);
  if (phases.size > 0) {
    lines.push('');
    lines.push(
      'Leaves per phase: ' +
        [...phases.entries()].sort().map(([p, n]) => `${p}=${n}`).join(', ')
    );
  }
}
console.log(lines.join('\n'));
