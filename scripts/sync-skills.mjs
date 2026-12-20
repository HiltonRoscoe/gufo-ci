#!/usr/bin/env node
// Sync canonical agent skills from HiltonRoscoe/gufo-spec-archetype into a
// downstream repository's skills/ directory.
//
// Usage:
//   GUFO_TOKEN=... node scripts/sync-skills.mjs [--target skills] [--ref main] [--repo HiltonRoscoe/gufo-spec-archetype]
import { mkdirSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { execFileSync } from 'node:child_process';

const args = process.argv.slice(2);
let sourceRepo = 'HiltonRoscoe/gufo-spec-archetype';
let ref = 'main';
let targetDir = 'skills';
const sourcePrefix = 'src/main/resources/archetype-resources/skills/';

for (let i = 0; i < args.length; i++) {
  if (args[i] === '--repo' && args[i + 1]) sourceRepo = args[++i];
  else if (args[i] === '--ref' && args[i + 1]) ref = args[++i];
  else if (args[i] === '--target' && args[i + 1]) targetDir = args[++i];
}

function getToken() {
  if (process.env.GUFO_TOKEN) return process.env.GUFO_TOKEN.trim();
  if (process.env.GH_TOKEN) return process.env.GH_TOKEN.trim();
  if (process.env.GITHUB_TOKEN) return process.env.GITHUB_TOKEN.trim();
  try {
    return execFileSync('gh', ['auth', 'token'], { encoding: 'utf8' }).trim();
  } catch {
    return '';
  }
}

const token = getToken();
const headers = {
  Accept: 'application/vnd.github+json',
  'X-GitHub-Api-Version': '2022-11-28',
  'User-Agent': 'gufo-ci-sync-skills',
};
if (token) headers.Authorization = `Bearer ${token}`;

async function fetchJson(url) {
  const res = await fetch(url, { headers });
  if (!res.ok) {
    throw new Error(`HTTP ${res.status} for ${url}: ${await res.text()}`);
  }
  return res.json();
}

async function main() {
  const treeData = await fetchJson(
    `https://api.github.com/repos/${sourceRepo}/git/trees/${encodeURIComponent(ref)}?recursive=1`
  );
  const files = (treeData.tree ?? []).filter(
    (entry) => entry.type === 'blob' && entry.path.startsWith(sourcePrefix)
  );
  if (files.length === 0) {
    throw new Error(`No skill files found under ${sourcePrefix} at ${sourceRepo}@${ref}`);
  }

  for (const file of files) {
    const relPath = file.path.slice(sourcePrefix.length);
    const destPath = join(targetDir, relPath);
    const blob = await fetchJson(
      `https://api.github.com/repos/${sourceRepo}/git/blobs/${file.sha}`
    );
    const content = Buffer.from(blob.content, 'base64');
    mkdirSync(dirname(destPath), { recursive: true });
    writeFileSync(destPath, content);
    console.log(`Synced ${destPath} from ${sourceRepo}@${ref}`);
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
