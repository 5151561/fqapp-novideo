// Guards for the precompiled core integration and retained shell build gates.
// Run with: node --test test/build_rust_backend_scripts_test.cjs

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const { spawnSync } = require('node:child_process');

const appDir = path.resolve(__dirname, '..');
const scriptsDir = path.join(appDir, 'scripts');

function readScript(name) {
  return fs.readFileSync(path.join(scriptsDir, name), 'utf8');
}

test('source-core build entry points are retired on every platform', () => {
  for (const name of [
    'build_rust_backend.ps1',
    'build_rust_backend.sh',
    'build_rust_ios.sh',
    'build_backend.ps1',
    'build_backend.sh',
  ]) {
    assert.ok(
      !fs.existsSync(path.join(scriptsDir, name)),
      `${name} must remain retired`,
    );
  }
  assert.ok(fs.existsSync(path.join(scriptsDir, 'prepare_core.cjs')));
});

test('the App dependency and generated Dart bridge pin the same FRB version', () => {
  const pubspec = fs.readFileSync(path.join(appDir, 'pubspec.yaml'), 'utf8');
  const dependency = /^\s+flutter_rust_bridge:\s*([0-9.]+)\s*$/m.exec(pubspec);
  assert.ok(dependency, 'pubspec must pin the exact FRB runtime version');
  const generated = fs.readFileSync(
    path.join(appDir, 'lib/src/rust/frb_generated.dart'),
    'utf8',
  );
  assert.ok(
    generated.includes(`String get codegenVersion => '${dependency[1]}'`),
  );
});

test('Android staging is arm64-v8a only and keeps the 16 KiB alignment gate', () => {
  const guard = readScript('prepare_core.cjs');
  for (const token of [
    'android-arm64',
    'libfqapi_core.so',
    'jniLibs',
    'arm64-v8a',
  ])
    assert.ok(guard.includes(token), token);
  assert.ok(!/armv7|armeabi|windows|linux|macos|ios/.test(guard));
  const workflow = fs.readFileSync(
    path.join(appDir, '.github/workflows/android-apk.yml'),
    'utf8',
  );
  assert.ok(workflow.includes("NDK_VERSION: '28.2.13676358'"));
  assert.ok(workflow.includes('node scripts/check_native_alignment.cjs "$so"'));
  assert.ok(
    workflow.indexOf('prepare_core.cjs --stage-android') <
      workflow.indexOf('node scripts/check_native_alignment.cjs "$so"'),
  );
});

test('the APK workflow builds, verifies and publishes arm64-v8a only', () => {
  const workflow = fs.readFileSync(
    path.join(appDir, '.github/workflows/android-apk.yml'),
    'utf8',
  );
  const commands = workflow
    .split('\n')
    .filter((line) => !line.trimStart().startsWith('#'))
    .join('\n');
  assert.ok(commands.includes('node scripts/prepare_core.cjs --stage-android'));
  assert.ok(
    commands.includes(
      'flutter build apk --release --target-platform android-arm64\n',
    ),
  );
  // abiFilters and ABI splits cannot be combined; the single APK is renamed.
  assert.ok(!commands.includes('--split-per-abi'));
  assert.ok(commands.includes('--abi "$abi"'));
  assert.ok(commands.includes('app-arm64-v8a-release.apk'));
  assert.ok(!/armeabi|armv7|android-arm,/i.test(commands));
  const gradle = fs.readFileSync(
    path.join(appDir, 'android/app/build.gradle.kts'),
    'utf8',
  );
  assert.ok(gradle.includes('abiFilters += listOf("arm64-v8a")'));
  assert.ok(!/armeabi|x86/.test(gradle));
});

test('Android is the only platform with a build workflow or runner project', () => {
  const workflows = fs.readdirSync(path.join(appDir, '.github/workflows'));
  for (const name of [
    'windows.yml',
    'linux.yml',
    'macos.yml',
    'ios.yml',
    'native-crypto.yml',
  ])
    assert.ok(!workflows.includes(name), `${name} must stay removed`);
  for (const directory of ['ios', 'macos', 'windows', 'linux', 'web', 'native'])
    assert.ok(
      !fs.existsSync(path.join(appDir, directory)),
      `${directory}/ must stay removed`,
    );
  assert.deepEqual(fs.readdirSync(path.join(appDir, 'prebuilt/core')).length, 1);
  const release = fs.readFileSync(
    path.join(appDir, '.github/workflows/release.yml'),
    'utf8',
  );
  assert.ok(release.includes("workflows: ['Android APK']"));
  assert.ok(!/windows|linux|ios|armeabi/i.test(release));
});

test('the APK workflow consumes the checked-in binary without private access or Rust', () => {
  const workflow = fs.readFileSync(
    path.join(appDir, '.github/workflows', 'android-apk.yml'),
    'utf8',
  );
  assert.ok(workflow.includes('prebuilt/core/**'));
  assert.ok(
    !/prebuilt\/core\/(?:manifest\.json|SHA256SUMS)|Verify all checked-in core release artifacts/.test(
      workflow,
    ),
  );
  assert.ok(
    !/dtolnay\/|Swatinem\/|cargo (?:build|test|fetch|install|clippy)|rustc --|scripts\/build_rust_backend|flutter_rust_bridge_codegen/.test(
      workflow,
    ),
  );
  assert.ok(
    !/repository:\s*ch6vip\/novel-core|gh release download|GH_TOKEN|CORE_TOKEN/.test(
      workflow,
    ),
  );
  assert.ok(!fs.existsSync(path.join(appDir, 'assets/bin')));
  assert.ok(
    !fs
      .readFileSync(path.join(appDir, 'pubspec.yaml'), 'utf8')
      .includes('assets/bin/'),
  );
});

test('the APK verifier expects the arm64 Rust core and no removed media library', () => {
  const verifier = fs.readFileSync(
    path.join(appDir, 'scripts', 'verify_android_apk.py'),
    'utf8',
  );
  assert.ok(verifier.includes('lib/arm64-v8a/libfqapi_core.so'));
  assert.ok(!/armeabi|libshortplay_crypto|libbvc2transcode/.test(verifier));
});

test('APK unsigned classification accepts Gradle output and rejects damaged signatures', () => {
  const python = process.platform === 'win32' ? 'python' : 'python3';
  const result = spawnSync(
    python,
    [
      '-m',
      'unittest',
      'discover',
      '-s',
      'test',
      '-p',
      'verify_android_apk_test.py',
      '-v',
    ],
    {
      cwd: appDir,
      encoding: 'utf8',
      timeout: 30000,
    },
  );
  assert.equal(result.status, 0, `${result.stdout}\n${result.stderr}`);
});

test('Android preparation directly copies checked-in libraries without a manifest gate', () => {
  const guard = readScript('prepare_core.cjs');
  assert.ok(guard.includes('fs.copyFileSync('));
  assert.ok(guard.includes('pubspec.yaml'));
  assert.ok(!/SHA256SUMS|manifest\.json|sha256|createHash/.test(guard));
  assert.ok(!/git log|mtimeMs|allowMissing|sinceRef/.test(guard));
});

test('the APK workflow fetches tags before the version-monotonicity gate', () => {
  // The gate reads `git tag --list 'v*'`, and actions/checkout defaults to
  // `--depth=1 --no-tags`, which makes that list empty. An empty list is not a
  // failure: the gate then compares against nothing and passes. So the tags
  // must be fetched explicitly, and `fetch-tags: true` is NOT enough -- it
  // still runs under --depth=1, which resolves only tags reachable from the
  // fetched tip (verified: 0 tags after a depth-1 --no-tags clone, 8 after
  // `git fetch --tags`).
  const workflow = fs.readFileSync(
    path.join(appDir, '.github', 'workflows', 'android-apk.yml'),
    'utf8',
  );
  // Search the parsed step commands, not the raw file: the comment above the
  // step also mentions `git fetch --tags`, so a substring match on the whole
  // document would still pass after the step itself was deleted.
  const commands = workflow
    .split('\n')
    .filter((line) => !line.trimStart().startsWith('#'))
    .join('\n');
  assert.ok(
    commands.includes('git fetch --tags'),
    'the APK workflow must fetch tags; without it the monotonicity gate is dead',
  );
  assert.ok(
    commands.indexOf('git fetch --tags') < commands.indexOf('highest_tag='),
    'tags must be fetched before the gate reads git tag --list',
  );
});

test('the APK workflow shares the Dart gate with a parallel job', () => {
  // flutter test is the single largest step of the run. It needs only the
  // Flutter SDK, so serialising it behind the NDK/Gradle setup wasted
  // wall-clock time. It must stay a FULL run, not a reduced suite.
  const workflow = fs.readFileSync(
    path.join(appDir, '.github', 'workflows', 'android-apk.yml'),
    'utf8',
  );
  assert.ok(
    /^\s{2}dart-gate:/m.test(workflow),
    'the Dart gate must be its own job so it can run in parallel with apk',
  );
  assert.ok(
    /flutter test --no-pub --concurrency=4 --reporter compact/.test(workflow),
    'the Dart gate must run the full suite on all four cores',
  );
  assert.ok(
    !/flutter analyze --no-pub\n\s+flutter test/.test(workflow),
    'analyze and test must not run inside the apk job again',
  );
});

test('the APK workflow cache paths do not use parse-time env expansion', () => {
  // ${{ env.ANDROID_HOME }} is expanded at PARSE time, but ANDROID_HOME is only
  // injected into the job at RUN time by the runner image. The expression
  // therefore resolved to an empty string and the cache path became
  // /ndk/<ver>; actions/cache then refused to save anything ("Path(s)
  // specified in the action for caching do(es) not exist"), so the cache never
  // worked while still costing a step per run. Verified in run 40123765356:
  // `path: /ndk/28.2.13676358`.
  const workflow = fs.readFileSync(
    path.join(appDir, '.github', 'workflows', 'android-apk.yml'),
    'utf8',
  );
  // Strip comments first: the explanatory comment above the cache steps also
  // spells out `${{ env.ANDROID_HOME }}`, and matching the whole document would
  // fail on that even when no step actually uses it.
  const spec = workflow
    .split('\n')
    .filter((line) => !line.trimStart().startsWith('#'))
    .join('\n');
  assert.ok(
    !/\$\{\{\s*env\.ANDROID_HOME\s*\}\}/.test(spec),
    'ANDROID_HOME must not be used in ${{ }}: it is empty at parse time',
  );
  assert.ok(
    spec.includes('/usr/local/lib/android/sdk/ndk/'),
    'the NDK cache must use the documented runner image path',
  );
  assert.ok(
    !/cmake/i.test(spec),
    'no native code is compiled any more; CMake must not be installed or cached',
  );
});

test('the APK job keeps the measured Gradle worker limits', () => {
  // 4 workers was measured on the real 4-vCPU runner and was slower than 2:
  // release APK compile 220s -> 342s, :app:testDebugUnitTest 66s -> 91s.
  const workflow = fs.readFileSync(
    path.join(appDir, '.github', 'workflows', 'android-apk.yml'),
    'utf8',
  );
  assert.ok(
    workflow.includes('-Dorg.gradle.workers.max=2'),
    'workers.max=4 regressed the APK build; keep the measured value of 2',
  );
});

test('workflow path filters are defined once and referenced by anchor', () => {
  // push 和 pull_request 下各抄一份 paths 时，加一条路径要改两处，漏一处就会
  // 变成「PR 跑、master 不跑」，而没有任何测试能发现。现在只在 push 下定义
  // &anchor，pull_request 用 *anchor 引用。
  const cases = [{ file: 'android-apk.yml', anchor: 'app_paths' }];
  for (const { file, anchor } of cases) {
    const workflow = fs.readFileSync(
      path.join(appDir, '.github', 'workflows', file),
      'utf8',
    );
    // 用 split 数出现次数而不是正则：模板字符串里写 \b 会变成退格符。
    const definitions = workflow.split(`paths: &${anchor}`).length - 1;
    assert.equal(
      definitions,
      1,
      `${file} must define paths once as &${anchor}`,
    );
    const references = workflow.split(`paths: *${anchor}`).length - 1;
    assert.equal(
      references,
      1,
      `${file} must reference the same list with *${anchor}`,
    );
    assert.ok(
      workflow.indexOf(`&${anchor}`) < workflow.indexOf(`*${anchor}`),
      `${file} must define &${anchor} before referencing it`,
    );
  }
});

test('the size budget report runs in the Dart gate', () => {
  // 行数预算只读源码，不依赖安卓工具链，留在 dart-gate 里与 APK 构建并行。
  const apk = fs.readFileSync(
    path.join(appDir, '.github', 'workflows', 'android-apk.yml'),
    'utf8',
  );
  const dartGate = apk.slice(apk.lastIndexOf('dart-gate:'));
  assert.ok(
    dartGate.includes('bash scripts/check_line_budget.sh'),
    'the dart-gate job must run scripts/check_line_budget.sh',
  );
});

test('public formatting no longer installs or invokes the Rust toolchain', () => {
  const format = readScript('format_all.cjs');
  assert.ok(format.includes("const languages = ['dart', 'javascript']"));
  assert.ok(!/groups\.rust|cargo|rustfmt|all\|dart\|rust/.test(format));
  const workflow = fs.readFileSync(
    path.join(appDir, '.github/workflows/format.yml'),
    'utf8',
  );
  assert.ok(workflow.includes('format_all.sh --check --language javascript'));
  assert.ok(!/dtolnay\/|rustfmt|--language rust/.test(workflow));
});
