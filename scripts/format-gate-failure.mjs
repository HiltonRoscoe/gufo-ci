#!/usr/bin/env node
// Extract a concise, agent-ready structured failure summary from a Maven gate log.
// Usage:
//   node scripts/format-gate-failure.mjs <gate-output.log> [--dep gufo-harness] [--sha abcdef1234] [--run-url https://...]
import { readFileSync } from 'node:fs';

const args = process.argv.slice(2);
const logPath = args[0];
if (!logPath) {
  console.error('usage: format-gate-failure.mjs <log-path> [--dep <name>] [--sha <sha>] [--run-url <url>]');
  process.exit(2);
}

let dep = '';
let sha = '';
let runUrl = '';
for (let i = 1; i < args.length; i++) {
  if (args[i] === '--dep' && args[i + 1]) dep = args[++i];
  else if (args[i] === '--sha' && args[i + 1]) sha = args[++i];
  else if (args[i] === '--run-url' && args[i + 1]) runUrl = args[++i];
}

const raw = readFileSync(logPath, 'utf8');
const lines = raw.split(/\r?\n/);

// Extract unique "=== GATE RESULT: FAIL ===" blocks up to the stack trace / next section.
const gateBlocks = [];
const seenBlocks = new Set();
for (let i = 0; i < lines.length; i++) {
  const idx = lines[i].indexOf('=== GATE RESULT: FAIL ===');
  if (idx >= 0) {
    const block = [lines[i].slice(idx).trim()];
    for (let j = i + 1; j < lines.length; j++) {
      const l = lines[j];
      if (/^\s*==>\s*expected:/.test(l) || /^\s*at\s+/.test(l) || l.startsWith('[INFO] Running ') || l.includes('=== GATE RESULT:')) {
        break;
      }
      block.push(l);
      i = j;
    }
    let failing = false;
    const failures = block.slice(1).filter((l) => {
      const result = l.match(/^\s*\S.*:\s*(PASS|FAIL)\b/);
      if (result) failing = result[1] === 'FAIL';
      else if (/^\s*---/.test(l)) failing = false;
      return failing;
    });
    const text = [block[0], ...(failures.length > 0 ? failures : block.slice(1))]
      .slice(0, 40).join('\n').trim();
    if (!seenBlocks.has(text)) {
      seenBlocks.add(text);
      gateBlocks.push(text);
    }
  }
}

// Extract failing JUnit / Maven error lines as fallback when no GateResult block appeared.
const errorLines = lines
  .filter((l) => l.startsWith('[ERROR]'))
  .filter((l) => !l.includes('To see the full stack trace') && !l.includes('Re-run Maven') && !l.includes('For more information') && !l.includes('[Help 1]'))
  .slice(0, 40);

// Extract distinct UseRulesAudit / ReferenceAudit rule tags like [powertype], [particular], etc.
const ruleTags = new Set();
for (const m of raw.matchAll(/\[(particular|stereotype|quality|process|object-kind|powertype|owner|alignsWith|edition)\]/g)) {
  ruleTags.add(m[1]);
}

const out = [];
out.push('<!-- gufo-ci-gate-red -->');
out.push('## Gate Remediation Required');
out.push('');
if (dep && sha) {
  out.push(`- **Trigger:** \`${dep}@${sha.slice(0, 10)}\``);
}
if (runUrl) {
  out.push(`- **Workflow run:** ${runUrl}`);
}
if (ruleTags.size > 0) {
  out.push(`- **Violated rule tags:** ${[...ruleTags].sort().map((t) => `\`[${t}]\``).join(', ')}`);
}
out.push('- **Canonical skills synced:** `skills/ontology-inconsistency-triage/SKILL.md`, `skills/ontologize-spec/SKILL.md`, `skills/eventb-spec-reading/SKILL.md`');
out.push('');
out.push('### Failure Report');
out.push('');
if (gateBlocks.length > 0) {
  out.push('```text');
  out.push(gateBlocks.join('\n\n'));
  out.push('```');
} else if (errorLines.length > 0) {
  out.push('```text');
  out.push(errorLines.join('\n'));
  out.push('```');
} else {
  out.push('```text');
  out.push(lines.slice(-40).join('\n'));
  out.push('```');
}
out.push('');
out.push('### Agent Instructions');
out.push('');
out.push('1. Read `skills/ontology-inconsistency-triage/SKILL.md` and classify each failure (Class 1 mechanical fix vs. Class 2 spec ambiguity vs. Class 3 expressivity/policy decision).');
out.push('2. Apply fixes strictly conforming to `skills/ontologize-spec/SKILL.md` and `gufo-harness/docs/gufo-use-rules.md`. Stop and report if any failure is Class 2 or Class 3.');
out.push('3. Verify locally with `sh ./mvnw -B -ntp test` and push to this branch.');
out.push('');

process.stdout.write(out.join('\n'));
