#!/usr/bin/env node
// Rewrite one pin in a ci/upstream.lock file.
// Usage: node bump-lock.mjs <lockfile> <dep> <sha-or-tag>
// Exits 1 when the dep has no pin, 0 on success (idempotent).
import { readFileSync, writeFileSync } from 'node:fs';

const [lock, dep, sha] = process.argv.slice(2);
if (!lock || !dep || !sha) {
  console.error('usage: bump-lock.mjs <lockfile> <dep> <sha-or-tag>');
  process.exit(2);
}
const before = readFileSync(lock, 'utf8');
const escaped = dep.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
const re = new RegExp(`^${escaped}=.*$`, 'm');
if (!re.test(before)) {
  console.error(`no pin for ${dep} in ${lock}`);
  process.exit(1);
}
const after = before.replace(re, `${dep}=${sha}`);
writeFileSync(lock, after);
console.log(`bumped ${dep} -> ${sha}`);
