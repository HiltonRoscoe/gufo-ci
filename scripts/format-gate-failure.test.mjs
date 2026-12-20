import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';

function format(log, args = []) {
  const dir = mkdtempSync(join(tmpdir(), 'format-gate-failure-'));
  try {
    const path = join(dir, 'gate-output.log');
    writeFileSync(path, log);
    const result = spawnSync(process.execPath, [
      new URL('./format-gate-failure.mjs', import.meta.url).pathname, path, ...args,
    ], { encoding: 'utf8' });
    assert.equal(result.status, 0, result.stderr);
    return result.stdout;
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

test('retains late coverage and reference failures after many passing questions', () => {
  const report = [
    '=== GATE RESULT: FAIL ===',
    '  OWL 2 DL Profile: PASS',
    '  HermiT: PASS (consistent=true, coherent=true)',
    '  SHACL (gUFO shapes): PASS (conforms)',
    '  gUFO use rules: PASS',
    '  --- Competency Questions ---',
    ...Array.from({ length: 50 }, (_, i) => `  CQ[q${i}]: PASS (expected=1, actual=1)`),
    '  Coverage: FAIL (1 missing: [4.1])',
    '  Reference procedure: FAIL (1 violations)',
    '  [owner] missing owner',
  ].join('\n');
  const output = format(`${report}\n    at example.Test.run(Test.java:1)\n${report}`);
  assert.match(output, /Coverage: FAIL \(1 missing: \[4\.1\]\)/);
  assert.match(output, /Reference procedure: FAIL \(1 violations\)\n  \[owner\] missing owner/);
  assert.doesNotMatch(output, /CQ\[q0\]: PASS|at example/);
  assert.equal(output.match(/=== GATE RESULT: FAIL ===/g).length, 1);
});

test('keeps failing check details but excludes passing sections', () => {
  const output = format([
    '=== GATE RESULT: FAIL ===',
    '  SHACL (gUFO shapes): FAIL (1 violations)',
    '  missing required property',
    '  gUFO use rules: PASS',
    '  --- Competency Questions ---',
    '  CQ[failed]: FAIL (expected=1, actual=0)',
    '  CQ[passed]: PASS (expected=1, actual=1)',
    '  Coverage: PASS (1 in-scope leaves covered)',
    '    ==> expected: <true> but was: <false>',
  ].join('\n'));
  assert.match(output, /SHACL .*: FAIL.*\n  missing required property/);
  assert.match(output, /CQ\[failed\]: FAIL/);
  assert.doesNotMatch(output, /: PASS|==> expected|Competency Questions/);
});

test('separates adjacent gate blocks and limits summaries after extraction', () => {
  const output = format([
    '=== GATE RESULT: FAIL ===',
    ...Array.from({ length: 50 }, (_, i) => `  CQ[q${i}]: FAIL (expected=1, actual=0)`),
    '=== GATE RESULT: FAIL ===',
    '  Coverage: FAIL (1 missing: [4.1])',
  ].join('\n'));
  assert.equal(output.match(/=== GATE RESULT: FAIL ===/g).length, 2);
  assert.match(output, /CQ\[q38\]: FAIL/);
  assert.doesNotMatch(output, /CQ\[q39\]: FAIL/);
  assert.match(output, /Coverage: FAIL/);
});

test('preserves Maven fallback and trigger metadata without a gate block', () => {
  const output = format('[ERROR] Compilation failed\n[ERROR] Re-run Maven with -X', [
    '--dep', 'gufo-harness', '--sha', 'abcdef123456', '--run-url', 'https://example.com/run',
  ]);
  assert.match(output, /\[ERROR\] Compilation failed/);
  assert.doesNotMatch(output, /Re-run Maven/);
  assert.match(output, /gufo-harness@abcdef1234/);
  assert.match(output, /https:\/\/example\.com\/run/);
});
