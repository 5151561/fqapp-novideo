#!/usr/bin/env node
'use strict';

// Resolve checked-in binaries for local builds and CI without private access.
const fs = require('node:fs');
const path = require('node:path');

// Android arm64-v8a is the only platform and ABI this App ships.
const targets = {
  'android-arm64': 'so',
};

function parseArgs(argv) {
  const options = { stageAndroid: false };
  for (const arg of argv) {
    if (arg === '--stage-android') options.stageAndroid = true;
    else throw new Error(`unknown option: ${arg}`);
  }
  return options;
}

function resolveCore(root) {
  const pubspec = fs.readFileSync(path.join(root, 'pubspec.yaml'), 'utf8');
  const appVersion = /^version:\s*(\S+)\s*$/m.exec(pubspec)?.[1];
  if (!appVersion) throw new Error('missing App version in pubspec.yaml');
  return {
    directory: path.join(root, 'prebuilt', 'core'),
    appVersion,
    artifacts: Object.entries(targets).map(([platform, extension]) => ({
      platform,
      file: `fqapi_core-${appVersion}-${platform}.${extension}`,
    })),
  };
}

function stageAndroid(root, core) {
  for (const [platform, abi] of [['android-arm64', 'arm64-v8a']]) {
    const artifact = core.artifacts.find((item) => item.platform === platform);
    const directory = path.join(root, 'android/app/src/main/jniLibs', abi);
    fs.mkdirSync(directory, { recursive: true });
    fs.copyFileSync(
      path.join(core.directory, artifact.file),
      path.join(directory, 'libfqapi_core.so'),
    );
  }
}

function main(argv) {
  const options = parseArgs(argv);
  const root = path.resolve(__dirname, '..');
  const core = resolveCore(root);
  if (options.stageAndroid) stageAndroid(root, core);
  console.log(
    JSON.stringify({ ...core, staged_android: options.stageAndroid }, null, 2),
  );
}

if (require.main === module) {
  try {
    main(process.argv.slice(2));
  } catch (error) {
    console.error(`core preparation failed: ${error.message}`);
    process.exitCode = 1;
  }
}
module.exports = { parseArgs, resolveCore, stageAndroid };
