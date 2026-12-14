# Changelog

All notable changes to the shared CI actions are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/).
Consumers (tanh-lib, anira) pin a release tag instead of `@main`; a breaking
change here updates the consumers in the same motion.

## [0.4.4] - 2026-12-14

### Added

- `warm-caches.yml`: rows take `targets` (cmake-build's `TARGETS`: a row builds
  only what the job it warms builds, so the entry holds only that), `setup` (a
  bash command run before the build, e.g. the caller's script that installs the
  packages its configure needs) and `wasm` (build through `cmake-build-wasm`, with
  its default Emscripten unless `emsdk` names another). New input `cache_save`
  (default `auto`): `auto` saves only on a push to the default branch, as before,
  so a scheduled or manual warm run saved nothing; a caller that warms that way
  passes `true` for a run on its default branch.
- `cmake-build`: `LAUNCHER`, how ccache reaches the compiler: `cmake` (the
  default, `CMAKE_<LANG>_COMPILER_LAUNCHER` as before) or `emscripten`
  (`EM_COMPILER_WRAPPER=ccache` for the configure and the build: emcc then runs
  its own clang calls through ccache, the way Emscripten's own CI does).

### Changed

- `cmake-build-wasm` compiles through ccache: its configure and build are now
  `cmake-build`'s (`LAUNCHER: emscripten`, the Emscripten version appended to the
  cache key), so a wasm preset restores its entry from the default branch like a
  native one; a `warm-caches` row with `wasm: true` saves it. New inputs `CACHE`
  and `CACHE_SAVE`, as in `cmake-build`. The configure output also lands in
  `configure.log`, and the build runs with `cmake-build`'s parallelism (the
  runner's core count) instead of `-j`.
- `cmake-build`: the run summary's cache line also gives the cache's size and
  file count, so a warm job's log tells what its entry costs of the repository's
  cache quota.

### Fixed

- `android-ndk`: an NDK it downloads (the image has none of the major version) is
  exported as `ANDROID_NDK_HOME` and `ANDROID_NDK_ROOT`, as its output description
  promised. `nttld/setup-ndk` only puts it on `PATH`, so these went on naming the
  image's default NDK.
- `setup-cpp-build-tools`: `apt-get update` no longer fails the job on a source of
  the runner image that nothing here installs from. anira's
  `Linux-x86_64-tflite-shared` leg died in it with exit 100 on 2026-12-14
  (`packages.microsoft.com ... InRelease 403 Forbidden`, "is no longer signed"),
  the same leg passing on the same commit in another run. The update
  (`setup-cpp-build-tools/apt-update.sh`) is retried twice, then the job goes on
  with a warning when every error names another source; an error of apt.llvm.org
  or of the Ubuntu archive still fails. `cmake-build-wasm` updates through the same
  script when it has to install Ninja, and `coverage.yml` drops its second
  `apt-get update` (the setup's covers apt.llvm.org).
- `build-test.yml`, `build-sanitizer.yml`, `coverage.yml`, `warm-caches.yml`,
  `cmake-build-wasm`: every internal action ref points at `v0.4.4`.

## [0.4.3] - 2026-12-14

### Fixed

- `build-test.yml`, `build-sanitizer.yml`, `coverage.yml`, `warm-caches.yml`:
  every internal action ref points at `v0.4.3`. 0.4.1 and 0.4.2 left them at
  `v0.4.0` (`cmake-test` at `v0.3.15`), so the `result` job of `build-test.yml`
  ran `aggregate-result` without the retry of 0.4.2. The other actions these
  workflows call are unchanged since the refs they had.

### Changed

- `build-test.yml`, `build-sanitizer.yml`, `warm-caches.yml`: the helper jobs
  (`plan`, `result`, `seed_models_cache`) run on `ubuntu-24.04` instead of
  `ubuntu-latest`, like the `runs_on` defaults and `cancel-closed-pr-runs.yml`.
  GitHub moves a `-latest` label to a new image without any change in the
  workflow: `ubuntu-latest` is Ubuntu 26.04 now (no LLVM 20 on apt.llvm.org),
  and `windows-latest` became the Windows Server 2025 image with Visual
  Studio 2026, whose MSVC 14.52 STL refuses Clang < 22, which broke anira's
  Windows clang leg in its merge queue on 2026-12-12. With pinned labels a
  job's image changes only when this repository does. No job here runs a
  `-latest` label any more. **Consumers:** the build legs run on the `os` of
  your own matrix rows (and `runs_on`); pin those too.

## [0.4.2] - 2026-12-08

### Fixed

- `aggregate-result`: a transient error from the GitHub API (a 5xx, a 429, a
  dropped connection) is retried up to four times (2, 4, 8, 16 s) before the
  result fails closed. A single `HTTP 502` while listing the run's jobs failed
  tanh-lib's `build_test result` in the merge queue although the only job that
  had not succeeded was a macOS leg that never got a runner, which
  `TOLERATE_UNSTARTED_LABELS` tolerates. Other errors (a 403, a 404) still fail
  at once.

## [0.4.1] - 2026-12-08

### Added

- `cmake-test-ios-simulator`: `LAUNCH_BINARIES`, the bundles that run in launch
  mode although `MODE` is `spawn`: alone and one after the other, once the
  spawned bundles are done. Two kinds of tests need it. Tests that open audio
  devices: spawned, a second process that talks to the simulator's audio server
  is aborted by AudioToolbox on an RPC timeout (`AURemoteIO`,
  `_ReportRPCTimeout`), which a launched app is not. And timing tests, which are
  late while two other bundles load a three-core runner.

## [0.4.0] - 2026-12-08

### Changed

- `cmake-build`: the compiler cache is ccache on the runner's disk instead of
  sccache on the Actions cache. The cache directory is restored as one cache
  entry when the job starts and saved as one entry when it ends, and only a push
  to the default branch saves it (new inputs `CACHE`, `CACHE_SAVE`,
  `CACHE_KEY_SUFFIX`, `CCACHE_VERSION`, `CCACHE_MAXSIZE`). sccache stored one
  cache entry per compiled object: a few jobs of some hundred objects went past
  the cache service's limits (200 uploads and 1500 downloads a minute per
  repository), its start-up check then failed the whole build with "Server
  startup failed: cache storage failed to read ... ServerBusy", and the entries
  pull requests and merge groups wrote could not be restored by any other run.
  Now a compile never talks to a cache service, and a failed ccache download,
  restore or save is a warning: the build compiles without the cache, or from a
  cold one. `SCCACHE_VERSION` and `SCCACHE_MULTIARCH` are accepted and ignored.
  **Consumers:** the launcher only works with the Ninja and Makefile generators
  (not Visual Studio, not Xcode), every configuration that should hit needs a
  build on the default branch (a row in the `warm-caches` matrix), and no command
  line may carry something that changes with every commit, such as a
  `git describe` string in a `-D`.
- `warm-caches.yml`: rows take `ndk` (an Android NDK version for
  `nttld/setup-ndk`), so Android configurations can be warmed too. The calling
  job should grant `actions: write`, which lets `cmake-build` delete the previous
  generation of each cache entry.
- `build-test.yml`, `build-sanitizer.yml`, `coverage.yml`, `warm-caches.yml`: the
  sccache environment is gone; the `multiarch` matrix field of `build-test.yml`
  is no longer read.
- `setup-cpp-build-tools`: on macOS and for iOS, Homebrew no longer auto-updates
  and installs only what the image lacks (the images ship Ninja); on `macos-26`
  the step took three minutes. On Windows it installs Ninja and LLVM only when
  they are missing (two minutes on `windows-11-arm`). New input `PLATFORM` for jobs without a matrix
  (e.g. `PLATFORM: iOS`), which were set up by the runner OS.
- `cmake-test-ios-simulator`: new `MODE: spawn`, which runs the executable inside
  each test bundle with `simctl spawn` (no install, the exit status is the
  test's) and `JOBS` bundles at once. The default stays `launch`. Either mode now
  waits for the simulator with `simctl bootstatus` and uses the device of
  `IOS_SIMULATOR_UDID` when it is set.

### Added

- `aggregate-result`: the step of a required "result" job. Strict by default
  (every needed job must be `success`). With `TOLERATE_UNSTARTED_LABELS` (a regex
  over runner labels, e.g. `macos`) a job that GitHub cancelled before it started
  because no hosted runner picked it up ("The job was not acquired by Runner of
  type hosted even after multiple attempts") no longer fails the result; it is
  reported as a warning and in the run summary. A job that ran and failed, a job
  cancelled while running, a cancelled run and a skipped needed job still fail,
  and so does any doubt (an API error). For merge queues: a rerun cannot rescue a
  merge group, because the required check has already reported. `build-test.yml`
  takes it as the new input `tolerate_unstarted_labels`.
- `android-ndk`: points `ANDROID_NDK_HOME` at the runner image's own NDK of the
  wanted major version and downloads one (`nttld/setup-ndk`) only when the image
  has none. `warm-caches.yml` uses it for rows with `ndk`.
- `android-emulator-boot`: installs the emulator and a system image, creates an
  AVD and starts it, all in the background. Called before the build,
  `cmake-test-android` then waits for that emulator and runs the tests on it
  instead of downloading and booting one itself; without it nothing changes.
- `ios-simulator-boot`: picks a simulator and starts booting it in the
  background. Called before the build, it moves the cold boot (two to five
  minutes on a hosted runner, until now spent inside the first test bundle's
  install) into the build time.

## [0.3.18] - 2026-11-25

### Added

- `cancel-closed-pr-runs.yml`: a reusable workflow that cancels the runs a pull
  request still has in flight when it is closed or merged (the unfinished
  `pull_request` runs on its head branch, except its own). For consumers whose
  pull-request workflows also run for pull requests into a feature branch: such
  a sub-pull-request is merged while its checks still run, and they would hold
  the runners the run of the merged state needs. The caller is one workflow on
  `pull_request: types: [closed]` that grants `actions: write`; the header
  comment has it in full. Pull requests from forks are skipped, merge-queue
  runs are not touched, and a run that ends between the listing and the cancel
  does not fail the job.

## [0.3.17] - 2026-11-23

### Fixed

- `cmake-build`: installs sccache 0.19.0 instead of the newest release (new
  `SCCACHE_VERSION` input, default `v0.19.0`). sccache 0.20.0, released on
  2026-11-23, retries cache requests the Actions cache rate-limits (200 uploads
  a minute per repository), including the write check at server start; the
  retries outlast the 10 s the server has to start, and every compile of the job
  fails with "sccache: error: Timed out waiting for server startup". With 0.19.0
  a rate-limited start opens the cache read-only for that build and the build
  goes on.

## [0.3.16] - 2026-10-28

### Fixed

- `coverage` workflow: new `runs_on` input, default `ubuntu-24.04` (it ran on
  `ubuntu-latest`). GitHub moved `ubuntu-latest` to Ubuntu 26.04 (resolute),
  for which apt.llvm.org builds LLVM 21 and later but no 20, so the setup's
  `apt-get update` failed on the missing `llvm-toolchain-resolute-20` repository
  (exit 100) and every coverage leg died before the build. Consumers pin their
  own Linux legs that run `setup-cpp-build-tools` the same way.

### Changed

- `setup-cpp-build-tools`: on Linux, checks that apt.llvm.org has the requested
  `CLANG_VERSION` for the runner's Ubuntu before adding the repository, and
  otherwise fails with an error naming the version, the codename and the fix
  (pin the runner, or raise `CLANG_VERSION`) instead of apt's bare "does not
  have a Release file".

## [0.3.15] - 2026-09-25

### Changed

- `cmake-test`: new `CTEST_JOBS` input, defaulting to `auto`, which detects the
  runner's core count and passes it to ctest. Test parallelism is now a property
  of the runner rather than a number pinned in each consumer's
  `CMakePresets.json`: a preset integer caps a large runner and oversubscribes a
  small one (GitHub's standard public runners are 4 vCPU on Linux and Windows but
  3 vCPU on `macos-latest`), and it cannot follow a move to larger runners.
  Consumers should drop `execution.jobs` from their test presets.

  Precedence, which follows from ctest applying a preset's `execution.jobs` as if
  it were on the command line and the last job flag winning: `CTEST_ARGS` beats
  `CTEST_JOBS` beats the preset. Note that `CTEST_PARALLEL_LEVEL` is ignored
  whenever any job count reaches the command line, so it takes effect only with
  `CTEST_JOBS: ""`, which is the way to hand control back to the preset or the
  environment.

  Behaviour change for consumers whose presets still pin `execution.jobs`: the
  action now overrides that number with the runner's core count. Pass an explicit
  `CTEST_JOBS` to keep a cap, which is worth doing for sanitizer legs where
  memory, not cores, is the limit.
- `cmake-build`: `CMAKE_BUILD_PARALLEL_LEVEL` now defaults to `auto` instead of
  `4`, resolved the same way. The same argument applies as for the test job
  count: `4` matched the 4-vCPU Linux and Windows runners, overshot the 3-vCPU
  `macos-latest` ones, and could not follow a move to larger runners. An integer
  still pins it, and an empty string drops `--parallel` entirely, leaving the
  build tool's own default (ninja already uses cores + 2).
- `build-test.yml`, `build-sanitizer.yml`, `coverage.yml`: pin `cmake-test` and
  `cmake-build` at `v0.3.15` so the callers pick the new defaults up.

## [0.3.14] - 2026-09-20

### Fixed

- `coverage.yml`: one invalid `.profraw` no longer takes the whole metric down.
  `LLVM_PROFILE_FILE` is set for the whole job, so every instrumented process
  writes a profile, the ones the configure and the build run included, and a
  process that dies while writing leaves a file `llvm-profdata` rejects
  (`invalid instrumentation profile data (file header is corrupt)`). The single
  `merge` over `profraw/*.profraw` failed on it with `no profile can be merged`
  although every test had passed. The step now prints the profile directory
  (count, size, the five smallest files), validates each profile, reports an
  invalid one as a warning with its size and write time (which place the process
  in the job's timeline), tolerates one, and merges the valid ones. Two or more
  invalid profiles, or no valid one, still fail the step. Seen on anira's
  `static-executorch` leg, three runs of five: every leg there has one 248-byte,
  header-only profile, written by the small `anira_abi_layout` gate executable
  during the test step, and the failing runs lost a race on that file.

## [0.3.13] - 2026-09-20

### Added

- `changed-files`: the files a pull request changes, read from git (the merge
  commit `actions/checkout` leaves on a pull_request event, diffed against its
  first parent), so it needs no token and no API call; a depth-1 checkout is
  deepened by one level. Outputs `files`, `sweep` and `reason`. `sweep` is
  `true` for any other event, for a changed path matching
  `FULL_SWEEP_PATTERN`, and for a checkout the diff cannot be read from: every
  doubt resolves to the full check.
- `clang-tidy-check`: `CHANGED_FILES_ONLY` and `FULL_SWEEP_PATTERN`. Opt-in: on
  a pull_request event only the changed `.cpp` files inside `SOURCES` are
  checked, and a pull request that changes none passes; every other event
  sweeps as before (the merge queue; a `workflow_dispatch` run sweeps a branch
  by hand). It runs the script of `changed-files` from the same checkout of
  this repository, so there is no internal ref to bump. A non-empty `FILES`
  still wins, and a caller that sets neither sees no change. Replaces the
  inline changed-files step of anira's `clang_tidy.yml`, whose header rule sent
  almost every pull request to the 20-minute sweep.

## [0.3.10] - 2026-09-02

### Removed

- `build-test.yml`: the `fast_exclude_labels` and `fast_exclude_tests` inputs
  and their `CTEST_ARGS` plumbing. No consumer passes either — anira's pull
  requests run the full suite on every leg, and tanh-lib never filtered — so
  the test-selection knob goes entirely: every leg runs plain `ctest`. If a
  genuinely heavy suite ever appears, add the mechanism back with the numbers
  that justify it.

## [0.3.9] - 2026-09-01

### Added

- `build-test.yml`: `fast_exclude_tests` input — a ctest `-E` test-name regex
  applied on pull_request runs only, for repos that declare queue-only tests in
  the test name (anira's `SlowTest|_Slow` convention) instead of maintaining a
  label layer. Composes with `fast_exclude_labels`; both default off.

## [0.3.8] - 2026-09-01

### Added

- `build-sanitizer.yml`: the reusable sanitizer build+test workflow both
  libraries duplicated — a caller-side matrix of `{ name, preset, models? }`
  rows over the sanitizer presets, with the fixture-cache restore opt-in per row
  (a leg that builds no backends needs no model trees, and the restore is the
  most expensive step in the job). Replaces anira's `build_sanitizer.yml` job
  blocks and tanh-lib's `sanitizers.yml` matrix; both shrink to their triggers
  and a matrix file.
- The workflow sets `UBSAN_OPTIONS`, `ASAN_OPTIONS` and `TSAN_OPTIONS` on every
  leg, overridable per caller. `UBSAN_OPTIONS=halt_on_error=1` is the reason
  this is centralised: UBSan defaults to print-and-continue, so both repos'
  previous UBSan legs could not fail — a diagnosed undefined behaviour scrolled
  past and the job still reported success. `asan_options` defaults to
  `detect_leaks=1`, which a macOS caller must clear (LSan does not exist on
  Darwin and ASan aborts when asked for it).
- `clang_version` input, default `20`: `-fsanitize=realtime` requires it, so any
  matrix with an RTSan leg needs that floor. tanh-lib's previous local copy
  pinned no version.

## [0.3.7] - 2026-09-01

### Added

- `install-consume-check`: the install-tree completeness check both libraries
  duplicated inline — configure an external consumer against an installed
  prefix, build it, run its binaries (Windows: prefix bin/ on PATH, config
  subdir under a multi-config generator). Repo-specific extras (symbol scans)
  stay caller steps.

## [0.3.6] - 2026-09-01

### Fixed

- Reusable `coverage`: install the llvm tools matching the clang that built
  the binaries — clang 20 emits profraw version 10, which the distro default
  `llvm-profdata` rejects. (Previously masked: the toolchain pin silently
  installed nothing for matrix-less callers, so coverage built with the
  image's clang 18 by accident; the v0.3.5 fallback made the pin real and
  exposed the skew.) Internal refs bumped, including the ones v0.3.5 missed.

## [0.3.5] - 2026-08-31

### Fixed

- `setup-cpp-build-tools` falls back to the runner OS for ANY `matrix.name`
  without a platform prefix, not just an empty one — tanh-lib's queue rejected
  its first entry because sanitizer legs named per tool (`ASan-UBSan`, ...)
  installed no toolchain, so RTSan built with the image's clang 18
  (no `-fsanitize=realtime`) and clang-format ran unpinned.

## [0.3.4] - 2026-08-31

### Added

- `preset-binary-dir`: the canonical inherits-aware binaryDir resolver as a
  standalone action with a `BUILD_DIR` output (callers stop hardcoding preset
  binaryDirs in matrices).
- `cmake-build` reports the sccache hit rate into the job's step summary
  (cache regressions become glanceable instead of log archaeology), exports
  `SCCACHE_GHA_ENABLED` itself (callers need no sccache env block), and gains
  an opt-in `SCCACHE_MULTIARCH` input for multi-`-arch` legs (sccache flags
  the mode "may be unsound" — adopt per leg on evidence). Reusable
  `build-test` exposes it as the `multiarch` matrix key and notes a
  model-fixture cache miss in the summary.

### Fixed

- `setup-cpp-build-tools` falls back to the runner OS when the calling job
  has no `matrix.name` (previously such jobs silently installed nothing).

## [0.3.3] - 2026-08-31

### Changed

- Reusable `build-test`: the Rosetta dual-arch step fails on an empty glob
  (it is a leg's only x86_64 run — a binaryDir rename must not turn it into a
  green no-op), and `assert_grep` is asserted with `grep -F`, matching its
  documented "literal" contract.
- The preset-to-binaryDir resolver is one canonical inherits-aware parser in
  all four call sites (`cmake-test-android`, `cmake-test-ios-simulator`, the
  reusable `coverage`, `clang-tidy-check` — the last previously ignored
  `inherits` and silently fell back to `build`).

## [0.3.2] - 2026-08-31

### Added

- Reusable `coverage` workflow: build an instrumented preset, run the full
  suite, `llvm-cov` -> lcov over the shared libraries (`lib_pattern`) + test
  binaries, upload to Codecov via tokenless OIDC (the Codecov GitHub App must
  be installed on the caller's org; the codecov-action SHA pin lives here).

## [0.3.1] - 2026-08-31

### Added

- Reusable `build-test`: a `build_only` matrix flag for cross-compiled legs —
  the build runs, the test and configure-assert steps are skipped.

## [0.3.0] - 2026-08-31

### Added

- Reusable workflows `.github/workflows/{build-test,warm-caches}.yml`: the
  desktop build+test pipeline (tiered matrix from a caller-side JSON, presets,
  vcvars, configure-log assertions, fast-test label exclusion on PRs, the
  Rosetta dual-arch pass, the `build_test result` aggregate) and the
  push-to-main cache warmer — callers keep only their facts. Release rule: the
  internal `@vX.Y.Z` action refs inside these workflows are bumped as part of
  tagging.
- `cmake-build-wasm`: configure + build a CMake preset under a pinned
  Emscripten SDK. The `EMSDK_VERSION` default is the shared tanh-lab pin —
  bumping it here moves every consumer together. A composite (not a reusable
  workflow) so consumers can append same-job steps over the emitted wasm.
- `cmake-test-android` gains `DEVICE_DIR`, `EXTRA_PUSH_PATHS` (shared
  libraries, model trees, `libc++_shared.so`) and `RUN_ENV` (e.g.
  `LD_LIBRARY_PATH=...`) inputs.

### Changed

- **Breaking:** `cmake-test-android` stages into `DEVICE_DIR` via a generated
  script, asserts device-side exit codes through an echoed marker instead of
  grepping gtest's `[  PASSED  ]`, and collects per-binary failures instead of
  stopping at the first. Consumers pinned to earlier tags are unaffected until
  they bump.

### Fixed

- Both mobile test actions resolve a preset's `binaryDir` through `inherits`
  (a preset without its own key no longer breaks discovery).

## [0.2.2] - 2026-08-31

### Fixed

- `clang-tidy-check`'s `FILES` input reaches the script through the environment
  instead of inline substitution — a multi-line file list broke the shell
  syntax (`syntax error near unexpected token`), and inline substitution of
  caller-provided text was an injection hazard besides.

## [0.2.1] - 2026-08-31

### Fixed

- `setup-cpp-build-tools` matches every `Linux-*` matrix name, not only
  `Linux-x86_64*` — arm64 Linux legs (anira: `ubuntu-24.04-arm`) previously fell
  through to the unknown-platform branch and got no ninja/clang (apt.llvm.org
  serves arm64 packages).

## [0.2.0] - 2026-08-31

### Added

- `cmake-build` appends `CMAKE_BUILD_ARGS` in preset mode too (previously
  manual-mode-only), so one preset can serve several configurations — e.g.
  anira's backend sets ride on platform presets instead of a preset per
  combination.

- `clang-tidy-check` gains an optional `FILES` input for diff-based runs: pass
  a changed-files list (e.g. a PR's) and only the entries inside the `SOURCES`
  scope are analysed — an empty intersection passes. Full-sweep behavior when
  omitted is unchanged. A full anira sweep is ~6 min of analysis; most PRs
  touch a handful of files.

## [0.1.0] - 2026-08-31

First tagged release — the baseline consumers pin. Contains the seven actions
as grown on `main`: `setup-cpp-build-tools`, `cmake-build`, `cmake-test`,
`cmake-test-android`, `cmake-test-ios-simulator`, `clang-format-check`,
`clang-tidy-check`. All actions detect the platform via the calling job's
`matrix.name` (see README).

### Fixed

- `cmake-build` exports `ACTIONS_CACHE_SERVICE_V2=on` before starting the
  sccache server. Without it, sccache's GHA cache client falls back to the
  retired v1 cache API — every read 404s and every write fails with "Cannot
  write to read-only storage", a permanent 0% hit rate for every consumer.

### Added

- `cmake-build` keeps the configure output in `configure.log` (both preset and
  manual mode), so calling workflows can assert on it — e.g. anira greps for
  its backend auto-disable warnings.
- `cmake-test` gains an optional `CTEST_ARGS` input, passed through in both
  modes — e.g. `-j 4` to run the per-case gtest entries in parallel, or `-R`
  to filter.
