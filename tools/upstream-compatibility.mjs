import assert from 'node:assert/strict';

// The field adapter undoes this generator's scenario-skill x1.2 convention.
// A data-only update is unsafe if the producer changes that convention, even
// when every runtime TypeScript file remains identical.
// The ordinary exported JSON omits cooldowns, so a master-DB-only timing change
// must also block a data-only update even when the visible definitions match.
// Since November 2026 the producer publishes a master fingerprint instead of
// the database itself. Pin the ingest and merge routines as well as that digest.
export const masterSnapshotPath='umalator-global/global-master-snapshot.json';
export const requiredCompatibilityGuards=Object.freeze([
  'uma-skill-tools/tools/make_skill_data.pl','tools/ingest-master-mdb.mjs',
  'tools/lib/global-master.mjs','tools/lib/skill-data-rules.mjs','tools/lib/global-data-sync.mjs',
  'tools/lib/master-db.mjs','tools/sync-upstream-data.mjs',masterSnapshotPath,
]);
export function compatibilityGuards(manifest) {
  const guards=manifest.compatibility_guards;
  assert.ok(Array.isArray(guards),'Missing upstream data-encoding compatibility guards');
  assert.deepEqual(guards.map(g=>g.path).sort(),[...requiredCompatibilityGuards].sort(),'Unexpected compatibility guard paths');
  for(const guard of guards) {
    assert.match(guard.git_blob_sha,/^[0-9a-f]{40}$/,'Invalid compatibility Git blob hash');
    assert.match(guard.sha256,/^[0-9a-f]{64}$/,'Invalid compatibility SHA-256');
    assert.ok(Number.isSafeInteger(guard.bytes)&&guard.bytes>0&&guard.bytes<20*1024*1024,'Invalid compatibility file size');
  }
  return guards;
}
export function assertCompatibleEncoding(current,candidate) {
  assert.deepEqual(compatibilityGuards(candidate),compatibilityGuards(current),
    'Upstream data encoding or master cooldown data changed. Review the generator and field timing before applying this snapshot.');
}
