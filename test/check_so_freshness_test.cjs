// Guards for the checked-in precompiled release contract.
// Run with: node --test test/check_so_freshness_test.cjs
'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const {
  parseArgs,
  sha256File,
  checkHash,
  parseSums,
  validateManifest,
  verifyRelease,
  stageAndroid,
  hostLibrary,
} = require('../scripts/check_so_freshness.cjs');

function fixture(run) {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'core-release-'));
  const directory = path.join(root, 'prebuilt', 'core');
  fs.mkdirSync(directory, { recursive: true });
  const appVersion = '1.0.207+212';
  const frbVersion = '2.13.0';
  const manifest = {
    schema: 1,
    app_version: appVersion,
    frb_version: frbVersion,
    tag: `core-v${appVersion}`,
    core_commit: 'a'.repeat(40),
    app_commit: 'b'.repeat(40),
    rust_tree: 'c'.repeat(40),
    artifacts: [],
  };
  for (const [platform, target, extension] of [
    ['android-arm64', 'aarch64-linux-android', 'so'],
    ['android-armv7', 'armv7-linux-androideabi', 'so'],
    ['windows-x64', 'x86_64-pc-windows-msvc', 'dll'],
    ['linux-x86_64', 'x86_64-unknown-linux-gnu', 'so'],
    ['macos-arm64', 'aarch64-apple-darwin', 'dylib'],
    ['macos-x86_64', 'x86_64-apple-darwin', 'dylib'],
  ]) {
    const file = `fqapi_core-${appVersion}-${platform}.${extension}`;
    fs.writeFileSync(path.join(directory, file), platform);
    manifest.artifacts.push({
      platform,
      target,
      file,
      bytes: Buffer.byteLength(platform),
      sha256: sha256File(path.join(directory, file)),
      app_version: appVersion,
      core_commit: manifest.core_commit,
      rust_tree: manifest.rust_tree,
    });
  }
  const sums = new Map(
    manifest.artifacts.map((item) => [item.file, item.sha256]),
  );
  fs.writeFileSync(
    path.join(root, 'pubspec.yaml'),
    `version: ${appVersion}\ndependencies:\n  flutter_rust_bridge: ${frbVersion}\n`,
  );
  fs.writeFileSync(
    path.join(directory, 'manifest.json'),
    JSON.stringify(manifest),
  );
  fs.writeFileSync(
    path.join(directory, 'SHA256SUMS'),
    [...sums].map(([file, hash]) => `${hash}  ${file}\n`).join(''),
  );
  try {
    run({ root, directory, manifest, appVersion, frbVersion, sums });
  } finally {
    fs.rmSync(root, { recursive: true, force: true });
  }
}

test('the complete release verifies all six libraries', () =>
  fixture(({ root }) => {
    assert.equal(verifyRelease(root).artifacts.length, 6);
  }));

test('changed library bytes are rejected even when its size is unchanged', () =>
  fixture(({ root, directory, manifest }) => {
    const item = manifest.artifacts[0];
    fs.writeFileSync(path.join(directory, item.file), 'x'.repeat(item.bytes));
    assert.throws(() => verifyRelease(root), /SHA256 mismatch/);
  }));

test('artifact size, hash and provenance must agree with the manifest and sums', () =>
  fixture(({ manifest, appVersion, frbVersion, sums }) => {
    for (const [field, value] of [
      ['bytes', 0],
      ['sha256', '0'.repeat(64)],
      ['core_commit', 'd'.repeat(40)],
      ['rust_tree', 'e'.repeat(40)],
      ['target', 'wrong-target'],
      ['file', '../core.so'],
    ]) {
      const copy = structuredClone(manifest);
      copy.artifacts[0][field] = value;
      assert.throws(
        () => validateManifest(copy, appVersion, frbVersion, sums),
        /metadata/,
      );
    }
  }));

test('the App version and FRB binding version must match the release', () =>
  fixture(({ manifest, appVersion, frbVersion, sums }) => {
    assert.throws(
      () => validateManifest(manifest, '1.0.208+213', frbVersion, sums),
      /version mismatch/,
    );
    assert.throws(
      () => validateManifest(manifest, appVersion, '2.14.0', sums),
      /version mismatch/,
    );
    assert.throws(
      () =>
        validateManifest(
          { ...manifest, core_commit: 'bad' },
          appVersion,
          frbVersion,
          sums,
        ),
      /provenance/,
    );
  }));

test('a missing core is always rejected before packaging', () =>
  fixture(({ root, directory, manifest }) => {
    fs.unlinkSync(path.join(directory, manifest.artifacts[0].file));
    assert.throws(() => verifyRelease(root), /missing/);
  }));

test('legacy freshness and allow-missing options cannot bypass content verification', () => {
  for (const args of [
    ['--allow-missing'],
    ['--since', 'HEAD'],
    ['core.so'],
    ['--expect-sha256', '0'.repeat(64)],
  ]) {
    assert.throws(() => parseArgs(args), /unknown option/);
  }
});

test('the platform set must be complete and contain no duplicates', () =>
  fixture(({ manifest, appVersion, frbVersion, sums }) => {
    const incomplete = structuredClone(manifest);
    incomplete.artifacts.pop();
    assert.throws(
      () => validateManifest(incomplete, appVersion, frbVersion, sums),
      /six/,
    );
    const duplicate = structuredClone(manifest);
    duplicate.artifacts[5] = duplicate.artifacts[0];
    assert.throws(
      () => validateManifest(duplicate, appVersion, frbVersion, sums),
      /duplicate/,
    );
  }));

test('staging and host resolution are explicit mutually exclusive operations', () => {
  assert.deepEqual(parseArgs([]), { stageAndroid: false, hostLibrary: false });
  assert.deepEqual(parseArgs(['--stage-android']), {
    stageAndroid: true,
    hostLibrary: false,
  });
  assert.deepEqual(parseArgs(['--host-library']), {
    stageAndroid: false,
    hostLibrary: true,
  });
  assert.throws(
    () => parseArgs(['--stage-android', '--host-library']),
    /cannot be combined/,
  );
});

test('unknown options are refused instead of silently ignored', () => {
  assert.throws(() => parseArgs(['--force']), /unknown option/);
});

test('SHA256SUMS rejects malformed hashes, duplicate files and paths', () => {
  const hash = 'a'.repeat(64);
  assert.equal(parseSums(`${hash}  core.so\n`).get('core.so'), hash);
  for (const source of [
    `bad  core.so`,
    `${hash}  ../core.so`,
    `${hash}  core.so\n${hash}  core.so\n`,
    `${hash} core.so`,
  ]) {
    assert.throws(() => parseSums(source), /invalid or duplicate/);
  }
});

test('content hashes, Android staging and host selection use the verified release', () =>
  fixture(({ root, manifest }) => {
    const release = verifyRelease(root);
    stageAndroid(root, release);
    for (const [platform, abi] of [
      ['android-arm64', 'arm64-v8a'],
      ['android-armv7', 'armeabi-v7a'],
    ]) {
      const expected = manifest.artifacts.find(
        (item) => item.platform === platform,
      );
      const actual = sha256File(
        path.join(
          root,
          'android/app/src/main/jniLibs',
          abi,
          'libfqapi_core.so',
        ),
      );
      assert.equal(
        checkHash({ actualSha256: actual, expectSha256: expected.sha256 }).ok,
        true,
      );
      assert.equal(
        checkHash({ actualSha256: actual, expectSha256: '0'.repeat(64) }).ok,
        false,
      );
    }
    assert.equal(
      checkHash({ actualSha256: null, expectSha256: null }).ok,
      false,
    );
    for (const [platform, arch, releasePlatform] of [
      ['win32', 'x64', 'windows-x64'],
      ['linux', 'x64', 'linux-x86_64'],
      ['darwin', 'arm64', 'macos-arm64'],
      ['darwin', 'x64', 'macos-x86_64'],
    ]) {
      assert.ok(hostLibrary(release, platform, arch).includes(releasePlatform));
    }
    assert.throws(
      () => hostLibrary(release, 'linux', 'arm64'),
      /no checked-in core/,
    );
  }));
