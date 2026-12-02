#!/usr/bin/env node
'use strict';

// Verify the checked-in release bytes rather than file timestamps. This entry
// point is shared by local builds and CI; it never fetches a private release.
const fs = require('node:fs');
const crypto = require('node:crypto');
const path = require('node:path');

const targets = {
  'android-arm64': ['aarch64-linux-android', 'so'],
  'android-armv7': ['armv7-linux-androideabi', 'so'],
  'windows-x64': ['x86_64-pc-windows-msvc', 'dll'],
  'linux-x86_64': ['x86_64-unknown-linux-gnu', 'so'],
  'macos-arm64': ['aarch64-apple-darwin', 'dylib'],
  'macos-x86_64': ['x86_64-apple-darwin', 'dylib'],
};

function parseArgs(argv) {
  const options = { stageAndroid: false, hostLibrary: false };
  for (const arg of argv) {
    if (arg === '--stage-android') options.stageAndroid = true;
    else if (arg === '--host-library') options.hostLibrary = true;
    else throw new Error(`unknown option: ${arg}`);
  }
  if (options.stageAndroid && options.hostLibrary) {
    throw new Error('--stage-android and --host-library cannot be combined');
  }
  return options;
}

function sha256File(file) {
  return crypto
    .createHash('sha256')
    .update(fs.readFileSync(file))
    .digest('hex');
}

function checkHash({ actualSha256, expectSha256 }) {
  return {
    ok:
      /^[0-9a-f]{64}$/.test(expectSha256 || '') &&
      actualSha256 === expectSha256,
    reason:
      actualSha256 === expectSha256 && expectSha256
        ? 'library content hash matches the release manifest'
        : 'library missing or content hash does not match the release manifest',
  };
}

function parseSums(source) {
  const sums = new Map();
  for (const line of source.trim().split(/\r?\n/)) {
    const match = /^([0-9a-f]{64})  ([A-Za-z0-9_.+-]+)$/.exec(line);
    if (!match || sums.has(match[2]))
      throw new Error('invalid or duplicate SHA256SUMS entry');
    sums.set(match[2], match[1]);
  }
  return sums;
}

function validateManifest(manifest, appVersion, frbVersion, sums) {
  if (
    manifest.schema !== 1 ||
    manifest.app_version !== appVersion ||
    manifest.tag !== `core-v${appVersion}` ||
    manifest.frb_version !== frbVersion ||
    !/^[0-9a-f]{40}$/.test(manifest.core_commit || '') ||
    !/^[0-9a-f]{40}$/.test(manifest.app_commit || '') ||
    !/^[0-9a-f]{40}$/.test(manifest.rust_tree || '')
  ) {
    throw new Error(
      'core manifest provenance, App version or FRB version mismatch',
    );
  }
  if (
    !Array.isArray(manifest.artifacts) ||
    manifest.artifacts.length !== 6 ||
    sums.size !== 6
  ) {
    throw new Error(
      'exactly six core artifacts and SHA256SUMS entries are required',
    );
  }
  const seen = new Set();
  for (const artifact of manifest.artifacts) {
    const target = targets[artifact.platform];
    if (!target || seen.has(artifact.platform))
      throw new Error('unknown or duplicate core platform');
    seen.add(artifact.platform);
    const file = `fqapi_core-${appVersion}-${artifact.platform}.${target[1]}`;
    if (
      artifact.file !== file ||
      artifact.target !== target[0] ||
      artifact.app_version !== appVersion ||
      artifact.core_commit !== manifest.core_commit ||
      artifact.rust_tree !== manifest.rust_tree ||
      !Number.isSafeInteger(artifact.bytes) ||
      artifact.bytes <= 0 ||
      !/^[0-9a-f]{64}$/.test(artifact.sha256 || '') ||
      sums.get(file) !== artifact.sha256
    ) {
      throw new Error(`invalid core artifact metadata: ${artifact.platform}`);
    }
  }
  return manifest.artifacts;
}

function verifyRelease(root) {
  const directory = path.join(root, 'prebuilt', 'core');
  const pubspec = fs.readFileSync(path.join(root, 'pubspec.yaml'), 'utf8');
  const appVersion = /^version:\s*(\S+)\s*$/m.exec(pubspec)?.[1];
  const frbVersion = /^\s+flutter_rust_bridge:\s*['"]?([0-9.]+)['"]?\s*$/m.exec(
    pubspec,
  )?.[1];
  if (!appVersion || !frbVersion)
    throw new Error('missing App or FRB version in pubspec.yaml');
  const manifest = JSON.parse(
    fs.readFileSync(path.join(directory, 'manifest.json'), 'utf8'),
  );
  const sums = parseSums(
    fs.readFileSync(path.join(directory, 'SHA256SUMS'), 'utf8'),
  );
  const artifacts = validateManifest(manifest, appVersion, frbVersion, sums);
  for (const artifact of artifacts) {
    const file = path.join(directory, artifact.file);
    if (
      !fs.existsSync(file) ||
      fs.statSync(file).size !== artifact.bytes ||
      !checkHash({
        actualSha256: sha256File(file),
        expectSha256: artifact.sha256,
      }).ok
    ) {
      throw new Error(
        `core artifact missing, truncated or SHA256 mismatch: ${artifact.file}`,
      );
    }
  }
  return { directory, manifest, artifacts };
}

function stageAndroid(root, release) {
  for (const [platform, abi] of [
    ['android-arm64', 'arm64-v8a'],
    ['android-armv7', 'armeabi-v7a'],
  ]) {
    const artifact = release.artifacts.find(
      (item) => item.platform === platform,
    );
    const directory = path.join(
      root,
      'android',
      'app',
      'src',
      'main',
      'jniLibs',
      abi,
    );
    fs.mkdirSync(directory, { recursive: true });
    const destination = path.join(directory, 'libfqapi_core.so');
    fs.copyFileSync(path.join(release.directory, artifact.file), destination);
    if (sha256File(destination) !== artifact.sha256)
      throw new Error(`staged core mismatch: ${abi}`);
  }
}

function hostLibrary(
  release,
  platform = process.platform,
  arch = process.arch,
) {
  const name = {
    win32: { x64: 'windows-x64' },
    linux: { x64: 'linux-x86_64' },
    darwin: { arm64: 'macos-arm64', x64: 'macos-x86_64' },
  }[platform]?.[arch];
  if (!name) throw new Error(`no checked-in core for ${platform}/${arch}`);
  return path.join(
    release.directory,
    release.artifacts.find((item) => item.platform === name).file,
  );
}

function main(argv) {
  const options = parseArgs(argv);
  const root = path.resolve(__dirname, '..');
  const release = verifyRelease(root);
  if (options.stageAndroid) stageAndroid(root, release);
  if (options.hostLibrary) process.stdout.write(`${hostLibrary(release)}\n`);
  else
    console.log(
      JSON.stringify(
        {
          app_version: release.manifest.app_version,
          core_commit: release.manifest.core_commit,
          artifacts: release.artifacts.map(
            ({ platform, file, bytes, sha256 }) => ({
              platform,
              file,
              bytes,
              sha256,
            }),
          ),
          staged_android: options.stageAndroid,
        },
        null,
        2,
      ),
    );
}

if (require.main === module) {
  try {
    main(process.argv.slice(2));
  } catch (error) {
    console.error(`core verification failed: ${error.message}`);
    process.exitCode = 1;
  }
}
module.exports = {
  parseArgs,
  sha256File,
  checkHash,
  parseSums,
  validateManifest,
  verifyRelease,
  stageAndroid,
  hostLibrary,
};
