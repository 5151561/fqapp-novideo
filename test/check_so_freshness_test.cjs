// Existing regressions for direct checked-in core consumption.
// Run with: node --test test/check_so_freshness_test.cjs
'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const {
  parseArgs,
  resolveCore,
  stageAndroid,
} = require('../scripts/prepare_core.cjs');

function fixture(run) {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'core-release-'));
  const directory = path.join(root, 'prebuilt', 'core');
  fs.mkdirSync(directory, { recursive: true });
  const appVersion = '1.0.207+212';
  fs.writeFileSync(path.join(root, 'pubspec.yaml'), `version: ${appVersion}\n`);
  const core = resolveCore(root);
  for (const { platform, file } of core.artifacts) {
    fs.writeFileSync(path.join(directory, file), platform);
  }
  try {
    run({ root, directory, core, appVersion });
  } finally {
    fs.rmSync(root, { recursive: true, force: true });
  }
}

test('the single library path is resolved without sidecar files', () =>
  fixture(({ directory, core }) => {
    assert.equal(core.artifacts.length, 1);
    assert.equal(fs.readdirSync(directory).length, 1);
    assert.ok(!fs.existsSync(path.join(directory, 'manifest.json')));
    assert.ok(!fs.existsSync(path.join(directory, 'SHA256SUMS')));
  }));

test('Android staging copies current library bytes directly', () =>
  fixture(({ root, directory, core }) => {
    const bytes = Buffer.from('replacement library');
    fs.writeFileSync(path.join(directory, core.artifacts[0].file), bytes);
    stageAndroid(root, core);
    assert.deepEqual(
      fs.readFileSync(
        path.join(
          root,
          'android/app/src/main/jniLibs/arm64-v8a/libfqapi_core.so',
        ),
      ),
      bytes,
    );
  }));

test('unrelated sidecar contents do not intercept direct staging', () =>
  fixture(({ root, directory, core }) => {
    fs.writeFileSync(path.join(directory, 'manifest.json'), 'obsolete');
    fs.writeFileSync(path.join(directory, 'SHA256SUMS'), 'obsolete');
    stageAndroid(root, resolveCore(root));
    assert.deepEqual(
      fs.readFileSync(
        path.join(
          root,
          'android/app/src/main/jniLibs/arm64-v8a/libfqapi_core.so',
        ),
      ),
      fs.readFileSync(path.join(directory, core.artifacts[0].file)),
    );
  }));

test('library filenames follow the unchanged App version', () =>
  fixture(({ core, appVersion }) => {
    assert.equal(core.appVersion, appVersion);
    for (const artifact of core.artifacts) {
      assert.ok(artifact.file.startsWith(`fqapi_core-${appVersion}-`));
    }
  }));

test('a missing Android input fails the actual copy', () =>
  fixture(({ root, directory, core }) => {
    fs.unlinkSync(path.join(directory, core.artifacts[0].file));
    assert.throws(() => stageAndroid(root, core), /ENOENT/);
  }));

test('obsolete freshness and checksum options are not supported', () => {
  for (const args of [
    ['--allow-missing'],
    ['--since', 'HEAD'],
    ['core.so'],
    ['--expect-sha256', '0'.repeat(64)],
  ]) {
    assert.throws(() => parseArgs(args), /unknown option/);
  }
});

test('the platform mapping is Android arm64 only', () =>
  fixture(({ core, appVersion }) => {
    assert.deepEqual(core.artifacts, [
      {
        platform: 'android-arm64',
        file: `fqapi_core-${appVersion}-android-arm64.so`,
      },
    ]);
  }));

test('staging is the only operation and host resolution is gone', () => {
  assert.deepEqual(parseArgs([]), { stageAndroid: false });
  assert.deepEqual(parseArgs(['--stage-android']), { stageAndroid: true });
  assert.throws(() => parseArgs(['--host-library']), /unknown option/);
  assert.equal(require('../scripts/prepare_core.cjs').hostLibrary, undefined);
});

test('unknown options are refused instead of silently ignored', () => {
  assert.throws(() => parseArgs(['--force']), /unknown option/);
});

test('the App version is required to select filenames', () =>
  fixture(({ root }) => {
    fs.writeFileSync(path.join(root, 'pubspec.yaml'), 'name: fqapp\n');
    assert.throws(() => resolveCore(root), /missing App version/);
  }));

test('Android staging writes arm64-v8a and no other ABI directory', () =>
  fixture(({ root, core }) => {
    stageAndroid(root, core);
    const jniLibs = path.join(root, 'android/app/src/main/jniLibs');
    assert.deepEqual(fs.readdirSync(jniLibs), ['arm64-v8a']);
    assert.equal(
      fs.readFileSync(
        path.join(jniLibs, 'arm64-v8a', 'libfqapi_core.so'),
        'utf8',
      ),
      'android-arm64',
    );
  }));
