# .github

Organization Terraform for `0xc0-labs`, and the reusable workflows every
repo calls.

What the org runs, and how, is in [`profile/README.md`](profile/README.md),
which GitHub shows on the organization page.

```
profile/README.md          the org page: what the project is
modules/repository/        every repo is created through this module
modules/runner-group/      the runner group for the self-hosted runners on the CI VMs
modules/team/              a GitHub team and its membership
environments/prod/         root: calls the modules
scripts/tofu               runs tofu on an environment, secrets read from Vault into env
mise.toml                  pinned tool versions
.github/actions/changes/   composite action: did the push, PR or merge group change anything a workflow cares about
.github/actions/newer-version/  composite action: does a later commit of the default branch carry a version already
.github/workflows/
  tofu-plan.yml            reusable: fmt, module READMEs in sync, validate, plan, comment on the PR
  tofu-apply.yml           reusable: apply inside an approval-gated environment
  pr-issue.yml             reusable: fail a PR that links no issue, unless one of the org's Apps opened it
  spec-first.yml           reusable: fail a PR that closes a Feature issue unless its first commit adds only the spec document, `spec/*.md`
  packer.yml               reusable: validate Packer templates; rebuild the affected ones, a job per chain, once approved
  hook-tests.yml           reusable: run a repo's hook test cases
  plugin-version.yml       reusable: fail a PR that changes a Claude Code plugin without bumping its version, or whose marketplace entry declares another
  ansible.yml              reusable: the affected playbooks, in parallel; on a PR, the caller's ansible-lint, then --check; for real, once approved
  kustomize-validate.yml   reusable: render each Kustomize component as Argo CD does, and validate it
  pin-check.yml            reusable: each environment's APP_VERSION is its image's newTag
  node-check.yml           reusable: lint, type-check, build and, when asked, test a Node app, with its mise.toml's node and pnpm
  python-check.yml         reusable: lint, type-check and, when asked, test a Python app with uv, through its mise tasks, with its mise.toml's python and uv
  rust-check.yml           reusable: lint and, when asked, test a Rust app built with Cargo, through its mise tasks, with its mise.toml's rust; caches the compiled dependencies
  pieces-check.yml         reusable: check the pieces of a repo that a change touches, a job each, in any language, through its own commands
  podman-check.yml         reusable: run one command of the caller where rootless Podman is, for tests that start containers
  command-check.yml        reusable: run one command of the caller as a light job, with the permissions the caller gives it, and hand back what it prints
  factory-verify.yml       reusable: the CI of a repo Matchmark's factory works in; runs the commands of its .factory/repo.yaml in the image it declares, on GitHub's runners
  coverage-comment.yml     reusable: one PR comment with the coverage report node-check uploaded
  container-image.yml      reusable: build an app's image; on main, push it to GHCR as sha-<7> and main
  release-candidate.yml    reusable: on a push to main, cut the next rc and open staging's PR in gitops
  release.yml              reusable: release the rc staging runs, by hand, or with no staging each push to main; open prod's PR in gitops
  package-release.yml      reusable: on a push to main, release a package of a monorepo to GitHub Packages
  semgrep.yml              reusable: Semgrep Community Edition over a repo, pinned engine and rules, failing on findings
  advisory-check.yml       reusable: OSV-Scanner over every lockfile a repo tracks, failing on an advisory it has not accepted
  org-plan.yml             this repo: plan environments/prod on every PR
  org-apply.yml            this repo: apply it after merge, once approved
  issue.yml                this repo: run pr-issue on every PR
  semgrep-check.yml        this repo: run semgrep on every PR and push to main
```

## Conventions

The layout follows Google's Terraform best practices, and is the same in every
repo that holds OpenTofu:

```
modules/<name>/            resources: main.tf, variables.tf, outputs.tf, README
environments/<env>/        root: backend.tf, main.tf, terraform.tfvars
```

- A root only calls modules. A resource sits in a root only when it belongs to
  no reusable concept.
- State key: `0xc0/<repo>/<environment>.tfstate`. Here,
  `0xc0/.github/prod.tfstate`.
- A resource that is the only one of its type is named `main`.
- Root values go in `terraform.tfvars`. Secrets come from the environment.
  `bootstrap` is the one exception: command line only, never committed.
- The inputs/outputs section of a module README is generated:
  `mise run docs`. The plan fails, in every repo that plans through
  `tofu-plan.yml`, when it was not regenerated: its `docs` step names the
  README that differs.
- A `moved`, `import` or `removed` block is removed in a later PR, once its
  apply is done and the plan shows no changes.

## Running it locally

Tools come from `mise.toml`. Secrets never touch disk: `scripts/tofu` reads
them from Vault into the environment for one command, over WARP, logged in
with `vault login -no-print`.

```
scripts/tofu prod init
scripts/tofu prod plan
```

## Using the reusable workflows from another repo

Every workflow with steps of its own lives here. A repo only holds thin
callers: the triggers, then `uses:` one of these, `@main`. A caller filters no
paths: each workflow decides, from what changed, whether it has work to do
(Path gates).

```yaml
# A workflow that logs in to Vault asks for id-token: the job logs in with
# GitHub's OIDC token.
permissions:
  contents: read
  pull-requests: write
  id-token: write

jobs:
  plan:
    uses: 0xc0-labs/.github/.github/workflows/tofu-plan.yml@main
    with:
      working-directory: environments/prod
      vault-addr: https://vault.int.0xc0.cc
      vault-role: infrastructure
      vault-secrets: |
        ci/data/shared/rustfs access_key_id | AWS_ACCESS_KEY_ID ;
        ci/data/shared/rustfs secret_access_key | AWS_SECRET_ACCESS_KEY ;
```

No `runs-on` is needed: each workflow defaults to where its jobs run, and
fork PRs go to `ubuntu-latest`. **The jobs that log in to Vault run on
the self-hosted runners** on the CI VMs, which alone reach it: those of
`tofu-plan`, `tofu-apply`, `packer`, `ansible`, `release-candidate` and
`release`. **A private repo's light jobs, those that build nothing, run
there too**: every `changes` job of `node-check`, `container-image`,
`release-candidate`, `release`, `package-release` and `semgrep`, the
release job of `package-release` (it compiles a TypeScript package, so it
needs no `build` runner), and the jobs of `pr-issue`, `coverage-comment`, `command-check`,
`semgrep`'s scan and `advisory-check`. Each picks its
runner from the caller's visibility, `github.event.repository.private`: the
group `0xc0` for a private repo, `ubuntu-latest` for a public one, whose
minutes are free. The runners have `curl` and `jq` but not `gh`, so the
`changes` action reads the compare with `curl` there. The Next.js builds,
`node-check`'s `check` and `container-image`'s `image`, run in a private
repo on the `build` runners, two per VM (workspace#180, Application repos,
below); a public repo's stay on GitHub's runners. The runner group admits
the reusable workflows already, as they
are on `main`, but only from the repos in `runner_group.repositories`, in
`environments/prod/terraform.tfvars`: the caller of a workflow that runs
there must have its repo listed.

**The runners with rootless Podman carry the label `podman`**
(`infrastructure`, `ansible/roles/github_runner/README.md`, Podman), and
`podman-check` asks for it (Application repos, below).

**Secrets come from Vault, and no repo holds any** (operator decision,
2026-10-01). The job logs in with its GitHub OIDC token (JWT auth, through
`hashicorp/vault-action`), with the caller's `vault-addr` and `vault-role`.
It then reads `vault-secrets`, in vault-action's format: one
`<path> <key> | <ENV_VAR> ;` per secret. Each lands in the job's environment,
masked, under the name the code reads, and `VAULT_ADDR` and `VAULT_TOKEN` are
set for a root whose provider talks to Vault. No Vault credential and no
Actions secret is stored: Vault's role checks the token's repository and the
reusable workflow it runs (`job_workflow_ref`), and the policy names each path
the repo may read. `ansible` writes the CI SSH key from the variable that
`ssh-key-env` names.

A repo whose applies run from CI needs `production_environment = true` in
`environments/prod/terraform.tfvars`: that creates the approval-gated
environment the apply workflow waits on.

### Spec first

`spec-first` fails a PR whose linked issue is a Feature unless the PR's first
commit adds only its spec document: one `spec/*.md`, directly in `spec/`, and
no file outside `spec/` (operator decision, 2026-11-17;
0xc0-labs/workspace#214). It finds the issue as `pr-issue` does, from
`Closes #N` and its variants, and reads its type through the API. It passes,
saying why, on a PR of the org's Apps, a merge group, a PR with no linked
issue of the repo (`issue / check` reports that) and an issue that is a Task
or a Bug. Its job is `check`, so a caller named `spec-first` reports
`spec-first / check`. The caller grants `contents`, `issues` and
`pull-requests` read, which a `permissions: {}` caller does not.

A private repo on the Free plan cannot require it: rulesets apply only to
public repos (`modules/repository`'s `visibility`), so on `packages` and
`artistlabco.com` it shows red without blocking the merge.

### Application repos

An application checks its code with `node-check` and builds its image with
`container-image`, which pushes to GHCR with the job's own `GITHUB_TOKEN`,
only from `main`. Trunk-based, so every commit there is a deployable image,
tagged `sha-<7>` and `main`, never `latest`. The image carries its commit:
the build passes `APP_COMMIT`, which the Dockerfile turns into an `ENV`.

A caller may add `workflow_dispatch` to its triggers. A run by hand on the
default branch then behaves as a push there: the checks run over everything
(there is no push to compare against), the image is pushed with the same
tags, SBOM and provenance, and the release is cut. On any other branch it
pushes nothing.

`node-check` installs only `node` and `pnpm` from the repo's `mise.toml`,
at the versions there, checked against its `mise.lock`. A tool the repo
declares for people (a language server, Claude Code's plugins, a local object
store) is never downloaded by CI. Its `tools` input adds names to that list.
Its job asks for `packages: read`, to install a private `@0xc0-labs` package
(Shared packages, below), and a called workflow cannot get more than its
caller grants: every caller grants its `check` job `packages: read`, or the
run fails before it starts.

With `test: true`, `node-check` runs `pnpm test` after the build, on the same
runner. The tests bring up what they need themselves, and the workflow starts
no service: `artistlabco.com`'s start their own PostgreSQL from mise, on a Unix socket
in a temporary directory, with nothing listening on the network. `tools`
carries what they need: `tools: conda:postgresql`.

With `coverage: true` (it needs `test: true`), the tests run with Vitest's V8
coverage (`--coverage`, reporters `json-summary` and `text-summary`), and
`node-check` puts a table in the job summary and uploads it as the
`coverage-report` artifact of the run. The table has lines, branches,
functions and statements, the total and each file the PR changes (the push's,
on `main`). On a PR, the caller adds a second job that calls
`coverage-comment`, which posts the same table as one comment, found by a
marker in its body and edited on each push. It never fails on a figure: no
threshold, and no external coverage service (operator decision, 2026-10-12;
workspace#154: show it first).

```yaml
jobs:
  check:
    permissions:
      contents: read
      packages: read
    uses: 0xc0-labs/.github/.github/workflows/node-check.yml@main
    with:
      test: true
      coverage: true
  coverage:
    needs: check
    if: github.event_name == 'pull_request' && needs.check.outputs.run == 'true'
    permissions:
      contents: read
      pull-requests: write
    uses: 0xc0-labs/.github/.github/workflows/coverage-comment.yml@main
```

- **The `run` output** of `node-check` is `'true'` when the check ran and
  `'false'` when its path gate skipped it (Path gates). A job that only makes
  sense after a check, such as `coverage`, tests it, as above: without it, a PR
  that changes nothing under `working-directory` still starts that job, which
  finds no report and takes a runner slot. A caller that does not read it
  changes nothing.

- **The repo pins** `@vitest/coverage-v8` at its Vitest's exact version, in its
  `package.json`, and configures in `vitest.config` what is measured
  (`coverage.include`, and `coverage.exclude` for tests and generated code):
  without `include`, only files a test loads show up.
- **Permissions**: `node-check` asks for nothing new, so a caller that does
  not ask for coverage changes nothing. Only the caller's `coverage` job
  grants `pull-requests: write`, to `coverage-comment`, which holds no code of
  the repo. A called workflow's jobs cannot get more than their caller job
  grants, checked when the run starts, so the permission cannot sit in a job
  of `node-check` that is skipped.
- **A fork's PR** gets the job summary alone: `coverage-comment` skips it,
  its token is read-only.
- **One app per run**: the artifact's name is fixed, so a second `node-check`
  with `coverage: true` in the same run would fail to upload it. The
  `working-directory` input of `coverage-comment` only keeps comments of
  different runs apart.

A Python app, managed with `uv`, checks its code with `python-check`, as a Node
app does with `node-check`, and takes the same `working-directory`, `runs-on`,
`tools`, `test`, `skip-paths` and `work-paths` inputs and the same `run`
output. It installs only `python` and `uv` from the repo's `mise.toml`, at the
versions there, checked against its `mise.lock`, plus what `tools` names; mise
is told not to install anything else, so no task's run downloads another tool
the repo declares, and `uv` uses mise's interpreter and downloads none. Then:

1. `uv sync --locked --all-packages --all-extras --all-groups`: a `uv.lock`
   that does not match the `pyproject.toml` files fails the job, and every
   package of a `uv` workspace is installed.
2. `mise run lint`, then `mise run typecheck`, then, with `test: true`,
   `mise run test`: the repo's own tasks, so the workflow names no linter,
   type checker or test runner, and the same task runs on a Mac. A task the
   repo does not define fails the job with mise's own error. The tests bring
   up what they need themselves, as `node-check`'s do: `tools: conda:postgresql`.

Its job asks for `contents: read` and nothing else: GitHub Packages has no
Python index, so there is nothing private to install. It keeps `node-check`'s
concurrency key and its pass cache on `ready_for_review` (Concurrency), under
`python-check-passed-…`, and `CHECK_BASE` is in the environment of every step
(below). Coverage is not part of it yet.

```yaml
jobs:
  check:
    permissions:
      contents: read
    uses: 0xc0-labs/.github/.github/workflows/python-check.yml@main
    with:
      test: true
      tools: conda:postgresql
```

A Rust app built with Cargo checks its code with `rust-check`, with the same
`working-directory`, `runs-on`, `tools`, `test`, `skip-paths` and `work-paths`
inputs and the same `run` output. It installs only `rust` from the repo's
`mise.toml`, at the version there and with the components the repo declares for
it (`rust = { version = "<x.y.z>", components = "clippy,rustfmt" }`), plus what
`tools` names; mise is told not to install anything else. Then:

1. `cargo fetch --locked` in `working-directory`: a `Cargo.lock` that is missing,
   or that does not match the `Cargo.toml` files, fails the job here, before
   anything compiles.
2. `mise run lint`, then, with `test: true`, `mise run test`: the repo's own
   tasks (`cargo fmt --check` and `cargo clippy` with warnings denied under
   `lint`, its tests under `test`), so the workflow names no formatter, linter
   or test runner. A task the repo does not define fails the job with mise's own
   error. There is no `typecheck`: the compiler is the type checker, and both
   tasks compile. The tests bring up what they need themselves, as
   `python-check`'s do: `tools: conda:postgresql`.

Its job asks for `contents: read` and nothing else: there is no private Cargo
registry. It keeps `python-check`'s concurrency key, its pass cache on
`ready_for_review` (Concurrency), under `rust-check-passed-…`, and `CHECK_BASE`
is in the environment of every step (below). Coverage is not part of it yet.

```yaml
jobs:
  check:
    permissions:
      contents: read
    uses: 0xc0-labs/.github/.github/workflows/rust-check.yml@main
    with:
      working-directory: api
      test: true
      tools: conda:postgresql
```

- **The cache** holds Cargo's registry (`registry/index`, `registry/cache`,
  `git/db` under `CARGO_HOME`) and Cargo's target directory with the compiled
  dependencies; the repo's own crates compile on every run (each workspace
  member is cleaned from `target/` before the save). The key is
  `rust-deps-<OS>-<arch>-<toolchain version>-<working-directory>-<lines|full>-<hash>`
  (`lines` on a self-hosted runner, whose debug information is reduced, below),
  where the hash covers `Cargo.lock`, every `Cargo.toml` under `working-directory`
  (a build profile in one rebuilds dependencies) and its `.cargo/config.toml`, never
  `target/`: a run whose hash, toolchain, `working-directory` and debug setting match an earlier
  run's it may read does not compile the dependencies again. GitHub lets a run
  read the caches of its own branch and of the default branch, so a PR restores
  `main`'s. It restores before `cargo fetch` and saves once per key, after
  `lint` and `test` passed, and only when the restore was not an exact hit: a
  failed run saves nothing, and an immutable key never holds a half-built
  target. It is `actions/cache` itself, pinned by commit as every action here,
  and not a third-party cache action: the key above is the whole policy, and
  no other action sees the build.
- **The fallback**: a run whose hash is new restores the most recent cache it
  may read whose key starts with everything before the hash,
  `rust-deps-<OS>-<arch>-<toolchain version>-<working-directory>-<lines|full>-`
  (`Cache restored from key:` names it), and builds only what changed: without
  it, every change to `Cargo.lock`, a manifest or a profile built every
  dependency from nothing, once on `main` and once more on each open PR. It
  cannot make a build wrong: the toolchain and the debug setting are in the
  prefix, so a restored unit was compiled by the same compiler with the same
  setting, and Cargo's fingerprints decide the rest, as on a developer's
  machine after `git pull`: a unit whose sources, features, flags or
  dependencies changed is rebuilt. It saves under its own exact key, as a run
  that restored nothing does. On a fixture of 210 packages (Axum, Tokio,
  SQLx), Cargo 1.100.0, eight jobs on one machine, a `serde` bump compiled 55
  units of 279, and its `lint` and test build took 22 s and 21 s, against 40 s
  and 31 s from nothing.
- **What a fallback prunes**: a restored cache holds units this build does not
  use, the old `serde`'s and those of everything built on it, and saving them
  would make each cache larger than the last. Right after the restore, every
  file of the target directory gets an access time of 0; Cargo reads the
  fingerprint of every unit of its build, fresh or not, and with `relatime`,
  Linux's default, a read updates an access time older than the file's
  modification time. After `lint` and `test`, a unit none of whose
  fingerprint files was read is deleted: a unit is `build/<package>/<hash>/`
  in Cargo 1.100's build directory. A filesystem mounted `noatime` records no
  read: a probe file tells, and the cache is then saved unpruned, with a
  warning. An older Cargo's layout (`.fingerprint/`, `deps/`)
  matches nothing and is saved whole. The registry is not pruned: it keeps the
  earlier lock's archives of crates no longer used, a few hundred KB. Measured
  on the same fixture, the workflow's steps run on one machine: from nothing,
  135,313,410 bytes compressed with `serde` 1.0.230; after a fallback from the
  cache of 1.0.228, 135,253,963 (−0.04 %), with the same 440 units, and a run
  on it compiled only the fixture's crate; after `[profile.dev.build-override]
  opt-level = 1`, 140,099,406 from nothing and 140,342,418 after a fallback
  (+0.17 %, the registry's old archives; the target directories alike to the
  byte).
- **Where it lives**: on a self-hosted runner, `CARGO_HOME` is `/var/tmp/cargo`
  and `RUSTUP_HOME` `/var/tmp/rustup`, exported before mise installs rust
  there; the target directory stays in the workspace, and the cache names it
  relative to it (`api/target`). All of them read the same on every runner
  instance (Concurrency, A cache's path). Cargo's home has a second reason:
  Cargo rebuilds a dependency whose source path changed, and that path is
  under `CARGO_HOME`, while the workspace's and the target directory's own
  absolute paths do not count. Tried with Cargo 1.100.0 on `ring`, `serde`
  and `libc`, restored under another workspace path and another `$HOME`:
  the app's own crate compiled alone; with Cargo's home moved as well, all
  20 crates did. GitHub's runners keep `$HOME/.cargo`, the same on all of
  them.
- **How big**: one cache is a few hundred MB compressed: 231 MB for a fixture
  of 162 packages (Axum, Tokio and SQLx), debug profile only. GitHub keeps 10 GB
  per repo and evicts the oldest, so a repo with a large lock, or one that
  changes `Cargo.lock` often, keeps fewer of them; each new `Cargo.lock` is one
  more cache.
- **Cold and warm**: on that fixture, on GitHub's runners, the `check` job took
  65 s with no cache and 25 s restoring it, the fixture's own crate being the
  only one compiled.
- **The build is bounded** on the org's runners: `CARGO_BUILD_JOBS` is 4, the
  cores one build has there (two builds run on each 8 vCPU VM, Cargo would start
  one job per logical CPU). It is set when the runner is self-hosted; on GitHub's
  runners Cargo's default stands. `CARGO_INCREMENTAL` is 0: nothing reuses
  incremental state between runs, and it would only make the cache bigger.
- **Less debug information** on the org's runners: `CARGO_PROFILE_DEV_DEBUG` and
  `CARGO_PROFILE_TEST_DEBUG` are `line-tables-only`, so a panic's backtrace
  keeps its files and lines. Each file under `tests/` links its own binary, and
  with full debug information they filled the 32 GB disk of a CI VM when two
  builds coincided (infrastructure#356 sizes that disk). The cache key carries
  the setting, so a build never restores dependencies compiled with the other.
  GitHub's runners keep Cargo's default.
- **What it used**: the last step, `disk used`, runs whether the check passed or
  failed and prints the runner's free disk space (`df -h`) and the size of the
  target directory (`du -sh`).
- **What `mise.lock` covers for `rust`**: its version, backend (`core:rust`)
  and options (the components), and nothing else. `rust` is installed by
  rustup, so mise records no URL and no checksum for it, as it does for a
  tool it downloads itself, and the toolchain's integrity is rustup's. With
  `locked = true`, a `rust` that `mise.lock` does not list fails to install;
  `mise lock` adds it. Which Cargo dependencies are used is `Cargo.lock`'s
  job, and `cargo fetch --locked` enforces it, and checks each crate against
  the checksum recorded there.

A repo made of several pieces, in any mix of languages, checks the ones a change
touches with `pieces-check` (#254). It knows no piece and no language: the
contract is two commands of the caller.

1. `list-command`, `scripts/changed-pieces "$BASE"` by default, prints the
   pieces to check as a JSON list. `BASE` is `HEAD^1` on a PR, the base its
   merge commit was made from, and `--all` on anything else. Output that is not
   a JSON list of names fails the job. A repo with one piece passes a fixed
   list, `echo '["app"]'`, and needs no script.
2. `mise run verify:<piece>` checks one piece, in a job of its own, with every
   tool of the repo's `mise.toml` installed.

```yaml
on:
  pull_request:
  push:
    branches: [main]

jobs:
  ci:
    permissions:
      contents: read
    uses: 0xc0-labs/.github/.github/workflows/pieces-check.yml@main
```

- **The check to require is `ci / verify`**, the gate: it passes when every
  piece passed or the list was empty. The others, `ci / piece (<piece>)`, change
  with the pieces, and one that a change does not touch never reports.
- **The caches follow the lock files** the repo has: `uv.lock` (uv's cache),
  `pnpm-lock.yaml` (pnpm's store) and `Cargo.lock` (Cargo's registry and the
  target directory, at the root or one level down). Each key names the piece, so
  a piece restores only what it saved itself, and two pieces of one language keep
  a cache each. There is no fallback to an older lock's cache: a new lock builds
  cold once, and no cache grows with what an older one left. Another language is
  one more step.
- **What it does not do**: read private npm packages (it asks for `contents:
  read` alone), report coverage, or skip a commit already tested on
  `ready_for_review`. `node-check`, `python-check` and `rust-check` stay as they
  are for the repos that call them.

Tests that start containers run with `podman-check` (#256), on the org's runners
that have rootless Podman, those with the label `podman`. It installs every tool
of the caller's `mise.toml` and runs one command.

```yaml
jobs:
  containers:
    strategy:
      fail-fast: false
      matrix:
        part: [one, two]
    permissions:
      contents: read
    uses: 0xc0-labs/.github/.github/workflows/podman-check.yml@main
    with:
      command: mise run test:containers:${{ matrix.part }}
      timeout-minutes: 45
```

- **Any repo in `runner_group.repositories` may call it**, a public one too: it
  runs on the org's runners whatever the caller's visibility, but for a fork's
  PR. A job of a repo that is not listed waits for a runner that it never gets.
- **The calls of a matrix run at once**, as many as there are free runners with
  that label; the others wait. `timeout-minutes`, 30 by default, counts from
  when the job starts, not while it waits.
- **Nothing of a job stays for the next one**, its images included: each job
  downloads or builds the ones it needs.
- **It takes no secret**, and its token only reads the code. What its containers
  run comes from outside the repo too, and could read whatever the job holds.
- A variable for the command goes in the command, `NAME=value mise run …`: a
  called workflow does not see its caller's `env`.

What a workflow does around its checks (whether they run at all, a gate over
several of them, telling how they ended) runs with `command-check` (#260), so
that a private repo has no job of its own on GitHub's runners. It runs one
command and hands back what it printed.

```yaml
jobs:
  decide:
    permissions:
      contents: read
      checks: read
    uses: 0xc0-labs/.github/.github/workflows/command-check.yml@main
    with:
      tools: gh
      command: scripts/already-checked "$GITHUB_SHA"

  ci:
    needs: decide
    if: needs.decide.outputs.printed == ''
    permissions:
      contents: read
    uses: 0xc0-labs/.github/.github/workflows/pieces-check.yml@main
```

- **Its token has the permissions of the caller's job**, in `GH_TOKEN`. The
  caller writes them, only the ones that the command needs: without
  `permissions`, the job gets the default of the repo.
- **`printed` is an output, and is in the log**: a command never prints a secret.
  What it has to say to a person goes to its standard error, or to the job's
  summary.
- **Only the tools in `tools` are installed**, from the caller's `mise.toml`. A
  gate needs none.
- **Its check is `<job> / verify`**, so a gate keeps the name that a caller gave
  to its own.
- **It takes no secret**, and what it runs is the caller's own code. A command
  that runs what comes from outside the repo goes to `podman-check`.

`CHECK_BASE` is in the environment of every step of `node-check`'s,
`python-check`'s and `rust-check`'s `check` job: the commit the change starts from, the one
`changes` compares against, so a monorepo's scripts can check only what the
change affects (`git diff --name-only "$CHECK_BASE"`). The checkout stays
shallow: the `base` step fetches that one commit. A repo whose scripts ignore
it checks exactly as before.

| Event | `CHECK_BASE` |
|---|---|
| `pull_request` | the PR's base sha |
| `push` | the push's `before` |
| `merge_group` | the group's `base_sha` |
| any other | empty |

**Empty means check everything.** It is empty too for a first push (an
all-zero `before`) and for a base that cannot be fetched. A force-push's
`before` is used when it can be fetched; `main`'s ruleset forbids
force-pushes.

- **A script that narrows to it** checks everything when a file outside the
  packages changes: the lockfile, a root config, `mise.toml`. Those change
  what every package installs or builds, so no package's own diff covers them.
- **Coverage of a narrowed run** is never the repo's. The script that
  narrows writes one line, what it covered, to the file named by
  `CHECK_SCOPE_FILE` (such as `packages changed since <base>: a, b`). With
  `coverage: true`, the job summary and the PR comment then say `Covers only
  what the check ran:` followed by that line, and label the total
  accordingly. A script that narrows and writes nothing leaves the figure
  looking like the whole repo's: writing the line is part of narrowing.

Where they run:

- **A private application's checks and image** (`artistlabco.com`) run on the org's runners, the `0xc0` group, on those that
  carry the label `build`: two per CI VM, so a VM never runs more than two
  builds at once. The caller passes no `runs-on`: the workflows pick the group from the
  repo's visibility. The light jobs around them, `changes`, `pr-issue`,
  `coverage-comment` and `semgrep`, run on the org's runners too, on any of
  them (workspace#180): GitHub bills each job at least one minute, and they
  were a third of `payload`'s. Neither logs in to Vault, nor gets
  `id-token: write`. The image builds with the VM's BuildKit and caches in
  GHCR. This spares GitHub's minutes.
- **A public application's checks and image** (`offby1.cc`) run on GitHub's
  runners, free for a public repo, and build in GitHub's cache.
- **Every application's rc and release**, a private one's or a public one's
  (`offby1.cc`'s release), run on the self-hosted runners, the `0xc0` group:
  they log in to Vault, which only the CI VMs reach. `release-candidate` and
  `release` default to that group, and are the only jobs of the application
  that take it: its repo is in `runner_group.repositories` for them. A
  public repo's logs are public, those jobs' too: the runner's name and
  Vault's address show, as in this repo's own runs, and every token, and
  every value read from Vault, is masked.

Why a private application's checks and image left the CI VMs, and came back
on the `build` runners (operator decisions, 2026-10-12, workspace#138;
2026-10-14, workspace#180): two Next.js builds at once hung a CI
VM, whose 2 vCPU and 4 GB its two runners shared, and blocked CI for about 35
minutes (infrastructure#235), and the node had no memory left to give them
(62 GB, 60 allocated). A private repo's GitHub runner has 2 CPU and 8 GB to
itself. The cost is GitHub Free's 2,000 minutes a month, shared by the org's
private repos: once they run out, their jobs on GitHub's runners are
blocked, not billed. `payload` used about 320 from 2026-10-01 to 10-12. The
rc and release, on the CI VMs, use none of them. With 941 minutes left on
2026-10-14, the builds came back to the CI VMs, at one build per VM: the `build`
label capped it at one build per VM, and each app bounds its build's memory
(payload#93, artistlabco.com#30). Since 2026-11-27 (infrastructure#350) a CI
VM has 8 cores and 12 GB and runs four runner instances, two of them with
the `build` label: two builds fit in the 12 GB, and each gets about four
cores.

The build carries a `mode=max` provenance and an SBOM, from a scanner image
pinned by digest.

The delivery, for an application with staging (`gitops`' `apps/<app>/staging/`
and `apps/<app>/prod/`, each with its pin):

1. **Every push to `main`**, after the image, `release-candidate` cuts
   `vX.Y.Z-rc.N`: the version `git-cliff` computes from the Conventional
   Commits since the last release (`feat` a minor, `fix` a patch, `!` a
   major, a minor while in 0.x; the first is 0.1.0), N one past the last rc of
   that version. It tags the commit and the image's digest with it, never
   rebuilding the image: the digest is that of `sha-<7>`, the image built for
   this very commit. Then it opens a PR in `gitops`
   that changes only staging's pin, closes the older staging PRs still open,
   and sets it to merge itself once its checks pass. A failed run can be
   rerun: on the same commit it reuses its rc, skips what it finds published
   and matching, fails on what differs, and never opens again a staging PR
   that was closed or merged, so an old rc cannot roll staging back. The pin
   is made on `gitops`' `main` as it is when the PR is opened, and a rerun
   rebuilds an open PR that `main` left in conflict: the queue merges the
   previous promotion after its run ends, so one run can open its PR on a
   `main` that just moved.

   **A version is never cut behind a newer one.** The runs of two pushes
   finish in whatever order their checks take, so the rc of the older commit
   can reach the job after the newer commit's. Before it tags anything, the
   job reads the default branch as it is now (its `newer` step, the
   `newer-version` action): when a commit after this one carries an rc or a
   release, it cuts nothing, tags nothing, opens no PR, says so in a notice
   that names that tag, and ends green. The newer commit's version contains
   this one. A commit that carries a version of its own, a rerun, is
   not stopped: it finishes what it began. The pin step's own guard, which
   refuses to roll staging back to a lower version, stays behind it.
2. **A release** is `release`, run by hand (`workflow_dispatch`). It reads
   staging's pin on `gitops`' `main`, checks that the rc's tag names the
   pinned digest, and makes `vX.Y.Z` of it: a tag on the same commit, a
   GitHub Release with `git-cliff`'s changelog since the last release, the
   same digest tagged `vX.Y.Z`. Then it opens
   prod's PR in `gitops`, which never merges itself: merging it is prod's
   approval. Rolling back is reverting it. A failed run can be rerun, and
   finishes what the first left undone: the tag, the Release, the image's
   tag and prod's PR are each skipped when they are there and
   match, and fail the run when they differ (the tag on another commit, the
   image's tag on another digest, an open PR with another pin).

The delivery, for an application with no staging (`apps/<app>/prod/`
alone): **every push to `main`** is a release, and merging prod's PR is the
approval (operator decision, 2026-10-12). After the image, `release`, with
`staging: false`, releases the commit pushed: the version `git-cliff`
computes, as for an rc, but with no rc; the digest of each image's `sha-<7>`,
the one built for this commit, tagged with it; then the tag, the Release and
prod's PR as in 2, closing the older prod PRs still open. As for an rc, a push
is stopped before it cuts anything when a later commit of `main` carries a
version already (`newer-version`, above). Nothing of staging is read or
written. A push releases nothing, and says so in a notice, when a later
release contains its commit (a rerun, after a newer push released), or when
`git-cliff` counts none of its commits since the last release (all skipped
by the `cliff.toml`): they go out with the next release. One release runs at
a time per repo, and a newer push replaces a run still waiting, whose commit
the newer release includes. A run by hand, or one that names an rc, releases
what it is told and is not stopped. A failed run can be rerun, as in 2.

Either way, prod's PR is the newest release's alone: a run that finishes an
older release once a newer one exists opens none, and never closes the newer
one's.

Each PR is opened by the `0xc0-labs-promoter` App, whose key never leaves
Vault: the job logs in with the JWT role named after its repo (bound to
`main` and to `release*.yml`), reads `ci/shared/github-promoter-app`, has
Transit sign the App's JWT, and exchanges it for a token narrowed to
`gitops`, contents and pull requests. The `issue` check lets the App's PRs
through with no linked issue. A pin edit keeps the rest of the file as it is:
`yq` sets the values, and only those lines change.

What an application brings: a `cliff.toml`; `git-cliff` and `crane` in its
`mise.toml`; its JWT role in the
`vault` repo; its repo in the runner group; and `gitops`' pins, an `images:`
entry for `ghcr.io/0xc0-labs/<repo>` and `APP_VERSION` in a `release`
ConfigMap. `gitops`' `pin-check` keeps those two equal.

`pin-check` also keeps the org's bots to pins. A PR opened by
`0xc0-labs-promoter[bot]` or `0xc0-labs-renovate[bot]` fails it when it
changes anything but one environment's pin: the application's image
`newTag` and `digest`, and `APP_VERSION`, in a single
`apps/<app>/<env>/kustomization.yaml`. Any other file, or any other line of
that file, fails, named in the error. A human's PR is not limited. The check
reads the PR's author from the event and its diff from the API, before
anything from the PR's branch is checked out, and runs from `.github@main`:
the PR cannot change the rule it is checked by. Once `pin / check` is
required in `gitops`, a staging promotion that reaches past its pin cannot
merge itself.

**A second image.** A repo may build one more image from a subdirectory,
beside its main one (`artistlabco.com`'s Strapi, in `cms/`). It is the same
application: one version, one rc and one promotion PR cover both.

- **Build**: a second `container-image` job, with `image-suffix: cms`,
  `context: cms` and `file: cms/Dockerfile`, pushes `ghcr.io/<repo>-cms`,
  tagged `sha-<7>` and `main`. On a pull request its path gate watches that
  context and Dockerfile alone, so a PR that touches only the front builds no
  second image; on a push to `main` it builds whatever the push touched (Path
  gates). The repo's own image has the root as its context, so on a PR a
  change under `cms/` builds it too, unless the caller skips that path. The
  repo's `.dockerignore` lists the second image's context, so the main image
  carries none of it. The suffix is lowercase words joined by `-`; the two jobs run
  apart, and each caches in its own image's `buildcache` tag.
- **rc and release**: `extra-images: cms` in the caller's `release-candidate`
  and `release` (space separated for several). Each image is tagged with
  the version and pinned in the same PR: `newTag` and `digest` of every
  image, and `APP_VERSION`. **Every image of a version is built from that
  version's commit**: the pin takes, for each, the digest of `<image>:sha-<7>`
  of the commit, and the run fails, naming the image and the commit, when one
  is missing. No image keeps the digest staging or prod pins, nor an older
  build's: a push builds every image whatever it changed, so the one for the
  commit exists, and an image whose context did not change costs its layers'
  restore. (An image that kept an older digest would ship a commit B without
  the change a commit A, before it, made to that image, whenever B's rc ran
  before A's image was built.) A release by hand reads every image's pin in
  staging, which must all be at the same rc, and checks each rc tag against its
  digest.
- **The caller's `rc` and `release` need every image job**, as in the
  examples here (`needs: [image, image-cms]`): they pin the images the jobs
  of that run built, and run only once every one has pushed its `sha-<7>`. An
  image job left out of `needs` is an image that may not exist yet when the
  digest is read.
- **In `gitops`**: an `images:` entry for each, `ghcr.io/0xc0-labs/<repo>` and
  `ghcr.io/0xc0-labs/<repo>-cms`, both with `newTag` equal to `APP_VERSION`,
  and no blank line between the entries (yq drops those lines when it
  rewrites the pin, and a bot's PR that deletes one fails `pin-check`).
  `pin-check` accepts several images under `ghcr.io/<owner>/` in one pin only
  when they are the same repo's, the shortest name and that name with a
  `-<suffix>` (or, with no own image, per-service images that share a leading
  word: below); any other mix fails, as does a `newTag` that is not
  `APP_VERSION`.

```yaml
# .github/workflows/ci.yml, beside the main image's job
  image-cms:
    needs: check
    permissions:
      contents: read
      packages: write
    uses: 0xc0-labs/.github/.github/workflows/container-image.yml@main
    with:
      context: cms
      file: cms/Dockerfile
      image-suffix: cms
  rc:
    needs: [image, image-cms]
    if: github.event_name == 'push'
    permissions:
      contents: write
      packages: write
      id-token: write
    uses: 0xc0-labs/.github/.github/workflows/release-candidate.yml@main
    with:
      app: artistlabco-com
      extra-images: cms
```

```yaml
# .github/workflows/ci.yml, of a private application
on:
  pull_request:
    types: [opened, synchronize, reopened, ready_for_review]
  push:
    branches: [main]

permissions:
  contents: read

jobs:
  check:
    permissions:
      contents: read
      packages: read
    uses: 0xc0-labs/.github/.github/workflows/node-check.yml@main
  image:
    needs: check
    permissions:
      contents: read
      packages: write
    uses: 0xc0-labs/.github/.github/workflows/container-image.yml@main
  rc:
    needs: image
    if: github.event_name == 'push'
    permissions:
      contents: write
      packages: write
      id-token: write
    uses: 0xc0-labs/.github/.github/workflows/release-candidate.yml@main
    with:
      app: artistlabco-com
```

```yaml
# .github/workflows/release.yml
on:
  workflow_dispatch:
    inputs:
      rc:
        description: The rc to release, vX.Y.Z-rc.N. Empty, the rc staging runs.
        type: string
        default: ""

permissions:
  contents: read

jobs:
  release:
    permissions:
      contents: write
      packages: write
      id-token: write
    uses: 0xc0-labs/.github/.github/workflows/release.yml@main
    with:
      app: artistlabco-com
      rc: ${{ inputs.rc }}
```

Leave `rc` empty: the release takes the rc staging runs. Name it only to
finish a release whose run failed after staging moved to a newer rc. A rerun
of the failed run reads staging again: it would release the newer rc, or fail
when that rc is of the same version, whose tag is on another commit. A new
run naming the failed one's rc finishes that release instead. A named rc must
exist, as an image tag and as a git tag, or the run fails.

An application with no staging calls `release` from its CI, after the
image, on a push alone, and has no `release.yml` of its own:

```yaml
# .github/workflows/ci.yml, of a public application with no staging
on:
  pull_request:
  push:
    branches: [main]

permissions:
  contents: read

jobs:
  check:
    permissions:
      contents: read
      packages: read
    uses: 0xc0-labs/.github/.github/workflows/node-check.yml@main
  image:
    needs: check
    permissions:
      contents: read
      packages: write
    uses: 0xc0-labs/.github/.github/workflows/container-image.yml@main
  release:
    needs: image
    if: github.event_name == 'push'
    permissions:
      contents: write
      packages: write
      id-token: write
    uses: 0xc0-labs/.github/.github/workflows/release.yml@main
    with:
      app: offby1-cc
      staging: false
```

**An application with no image of its own.** A monorepo of services builds
one image each, `ghcr.io/<repo>-<suffix>`, and none named `ghcr.io/<repo>`
(Matchmark's `matchmark-api` and `matchmark-stand-in-provider`). Its
`container-image` jobs each set an `image-suffix`, and its `release` and
`release-candidate` set `own-image: false` and name every image in
`extra-images`: the repo's own image is left out of everything they do with
images, and an empty `extra-images` fails the run. One version still covers
them all. With no staging:

```yaml
  release:
    needs: [image-api, image-stand-in-provider]
    if: github.event_name == 'push'
    permissions:
      contents: write
      packages: write
      id-token: write
    uses: 0xc0-labs/.github/.github/workflows/release.yml@main
    with:
      app: matchmark
      staging: false
      own-image: false
      extra-images: api stand-in-provider
```

In `gitops`, `pin-check` takes the images under `ghcr.io/<owner>/` as one
application's when they are `<base>` and `<base>-<suffix>`, or, with no
`<base>` among them, when they share a leading `-`-separated word
(`matchmark` for the two above): `matchmark-api` beside `offby1.cc` fails.
Each `newTag` is still `APP_VERSION`.

GHCR creates every package private, and only the web UI can change that, so
a new public application takes one manual step. After the first push to
`main`, the operator opens the package (github.com/orgs/0xc0-labs/packages),
goes to Package settings and picks Change visibility → Public. Only then
does gitops pin its digest: until it is public the cluster cannot pull the
image, and the route answers 503. Later images of the same package are
public already, and a public package cannot go private again. A private
application's image stays private: the cluster pulls it with the read-only
token at `apps/shared/ghcr-pull` in Vault.

### Factory repos

`factory-verify` is the whole CI of a repo Matchmark's factory opens its pull
requests in (0xc0-labs/workspace#269). It reads the repo's own contract,
`.factory/repo.yaml`, from the commit under test, and runs the commands it
declares, in the image it declares. A person adds the caller, because the
factory's App has no `workflows` permission:

```yaml
# .github/workflows/ci.yml
name: ci
on: [pull_request, push]
jobs:
  verify:
    uses: 0xc0-labs/.github/.github/workflows/factory-verify.yml@main
```

It takes no input and no secret, and its token reads contents and nothing
else; the checkout keeps no credentials.

**It runs on GitHub's runners, always, and is not in the runner group's
`workflows`.** It executes code a coding agent wrote before any person has
read it, and the org's runners are inside the network. The cost is GitHub's
minutes, for a private repo too.

**The contract, version 1:**

| Field | |
|---|---|
| `version` | required, `1` |
| `image` | required: one string, pinned by tag or digest, glibc (the checkout and the runner's actions run inside it) |
| `commands.test` | required, and must exit non-zero on failure |
| `commands.setup`, `lint`, `typecheck` | optional, each a string |
| `resources.timeout` | optional, `30m` or `2h`, from 1m to 6h; `30m` when absent. `cpu` and `memory` describe the factory's sandbox, not this job |
| `services`, `ui`, `build` | refused when present: version 1 does not read them, and does not half obey them |
| `paths.acceptance_tests` | optional: a path inside the repo, as `tests/acceptance`, no leading dash or slash, no `..`, no spaces; invalid, it fails `contract`. Read by `acceptance` below; the rest of `paths` is the factory's |
| `egress` | the factory's, not this workflow's |

A missing or invalid field fails the `contract` job with an error that names
it. Every value of the file is untrusted: a command reaches the shell as an
environment variable's value, never as text of the workflow.

**Its jobs**, named for the caller's job (`verify` above), are the checks a
person reads on the pull request and the factory reads on its head commit:

| Check | What |
|---|---|
| `verify / contract` | reads and validates the contract |
| `verify / commands` | `setup`, `lint`, `typecheck` and `test`, each its own step, in `image`, under `resources.timeout` |
| `verify / acceptance` | the acceptance tests as a run of their own: `setup` and `test`, in `image`, under `resources.timeout` |

**`acceptance`** exists so Matchmark's evidence can say the acceptance tests
ran and how they ended, and not only that the whole `test` command passed.
It runs the contract's `test` command again with the path handed over in the
environment variable `FACTORY_ACCEPTANCE_PATH` (the value of
`paths.acceptance_tests`, no trailing slash); `commands` runs it without the
variable. So a contract supports it by having its `test` command read the
variable and fall back to everything when it is unset, as
`uv run pytest ${FACTORY_ACCEPTANCE_PATH:-.}`. A `test` command that ignores
the variable runs the whole suite in `acceptance` too: the check passes, and
proves no more than `commands` does. The path is never appended as an
argument.

It runs only when `paths.acceptance_tests` is set and the path holds at least
one file other than `.gitkeep`, `__init__.py` and `conftest.py`. Otherwise the
job is **skipped**, which GitHub reports as skipped and never as passed. What
Matchmark reads is that check run, matched by the last part of its name,
`acceptance`: its conclusion is `success`, `failure` or `skipped`. A caller
needs no change.

The security scan is not part of it: a repo calls the org's `semgrep.yml`
beside it (Semgrep).

### Shared packages

Code two repos need alike lives once, in the private repo `packages`: a pnpm
workspace with one package per `packages/<name>`, each published as
`@0xc0-labs/<name>` to GitHub Packages, private, and pinned by each app that
uses it.

**The versioning scheme** (#108): each package has its own version,
Semantic Versioning computed by `git-cliff` from the Conventional Commits
that change its directory, whatever their scope. Since its last release, a
`feat` bumps the minor, a `!` the major (the minor while in 0.x), and any
other commit the patch, unless the repo's `cliff.toml` skips it. The first
release is 0.1.0. A release is three things, all named for the package:

- the tag `<name>-vX.Y.Z`, on the commit of the run that releases it, after
  the package's last commit when another change merged in between: GitHub
  refuses a tag from the job's token on a commit whose workflows differ from
  `main`'s (#174). The package is built from its own last commit;
- a GitHub Release of that tag, with the changelog since the one before;
- `@0xc0-labs/<name>@X.Y.Z` on GitHub Packages, under `latest`.

There are no prereleases. **Merged is published**: on every push to `main`,
after its checks, `package-release` runs once, given every package's directory
in `directories` (whitespace-separated). One job, `decide`, reads them all from
one checkout and lists those with something to release: a bumped version, or a
tag whose npm package was never published. The release then runs as one job
per listed package, named `release <directory>`, and not at all when the list
is empty, so a push that changes nothing runs one job. `directory`, for a
single package, still works, and runs the release check and the release for
that one alone; a caller sets one input or the other. A failed run can be
rerun, and finishes what the first left undone. An app's issue that
waits on a package's change turns workable when that change merges, so its
version exists by the time the app's session starts. Apps pin versions, so a
release changes nothing an app runs until its pin moves.

What `packages` brings: a `cliff.toml`; `node`, `pnpm` and `git-cliff` in its
`mise.toml`; and in each package's `package.json`:

- `name`: `@0xc0-labs/<name>`, its directory's. The workflow fails otherwise.
- `repository`: `{"type": "git", "url": "git+https://github.com/0xc0-labs/packages.git", "directory": "packages/<name>"}`.
  GitHub Packages links the package to that repo, whose token publishes it.
- `version`: `0.0.0`. The tag holds the version, and the workflow sets it
  before it packs.
- `files`, what it publishes, and a `build` script when it compiles: the
  workflow runs it before packing, at the release's commit.
- `exports`, its entry points, each pointing into the built output: never
  `main` or `types`. A library's are the subpaths an app imports; a Strapi
  plugin's are the ones Strapi reads.
- `type`: `module` for a library. A Strapi plugin has none, so it is
  CommonJS, as `strapi-plugin init` emits it.
- `dependencies` pinned exactly. What an app must share with the package,
  one runtime instance of a library or its Strapi, is a `peerDependency`.
- No `workspace:` dependency on another package of the repo: it would be
  published with that one's committed `0.0.0`.

A Strapi plugin differs in how it is built, which peers it pins and how they
are ranged: `packages`' README,
[Strapi plugins](https://github.com/0xc0-labs/packages/blob/main/README.md#strapi-plugins).

Its checks run on the `build` runners, the default of `node-check` in a
private repo, and its releases on the org's runners, group `0xc0`, the
default of `package-release` in a private repo: the caller passes no
`runs-on`. Neither logs in to
Vault, nor gets `id-token: write`: the release tags and publishes with the
job's own token.

```yaml
# .github/workflows/ci.yml, of packages
on:
  pull_request:
  push:
    branches: [main]

permissions:
  contents: read

jobs:
  check:
    permissions:
      contents: read
      packages: read
    uses: 0xc0-labs/.github/.github/workflows/node-check.yml@main
    with:
      test: true
      coverage: true
  coverage:
    needs: check
    if: github.event_name == 'pull_request'
    permissions:
      contents: read
      pull-requests: write
    uses: 0xc0-labs/.github/.github/workflows/coverage-comment.yml@main
  release:
    needs: check
    if: github.event_name == 'push'
    permissions:
      contents: write
      packages: write
    uses: 0xc0-labs/.github/.github/workflows/package-release.yml@main
    with:
      # Every package, added in the PR that creates it.
      directories: >-
        packages/observability
        packages/strapi-plugin-kit
```

**Reading one, from an app.** No secret in any repo: each place gets a token
of its own.

1. **The app** commits a `.npmrc` with the scope's registry alone, which
   pnpm and Renovate read, and in `pnpm-workspace.yaml` exempts the org's
   packages from `minimumReleaseAge`: they are ours, and the version merged
   an hour ago is the one its issue waits on.

   ```
   @0xc0-labs:registry=https://npm.pkg.github.com
   ```

   ```yaml
   minimumReleaseAgeExclude:
     - '@0xc0-labs/*'
   ```

2. **Access**, by the operator, once per package and app, after the
   package's first release: github.com/orgs/0xc0-labs/packages, the package,
   Package settings, Manage Actions access, Add repository: the app, role
   Read. Neither the GitHub provider nor the REST API sets it, so it is by
   hand, like a package's visibility. Without it, the app's CI and image get
   a 403 or 404 for the package.

3. **CI**: `node-check` installs with the job's own token, which its caller
   grants `packages: read` (Application repos, above). Nothing else.

4. **The image**: `container-image` hands the build the secret `npmrc`, a
   user config with the job's token, which reads what its `packages: write`
   lets it. The Dockerfile mounts it on the install alone:

   ```dockerfile
   RUN --mount=type=secret,id=npmrc \
       NPM_CONFIG_USERCONFIG=/run/secrets/npmrc pnpm install --frozen-lockfile
   ```

   Never as a build arg, an `ENV` or a `COPY`: those land in a layer, or in
   the provenance. The mount is readable by root alone; a stage that runs as
   another user adds `uid=<its uid>` to it.

5. **A developer's machine, and a session's worktree**: pnpm takes the token
   from the user's config, outside every checkout, so a worktree under
   `.worktrees/` needs nothing of its own. The line cannot go in the app's
   `.npmrc`: pnpm 12 ignores a credential there that holds a variable
   (tried at 12.8.1, the apps' pin; #124), and the install then fails with a
   401 for the package's tarball:

   ```
   [WARN] Ignored project-level auth setting "//npm.pkg.github.com/:_authToken":
   environment variables are not expanded in repository-controlled registry credentials.
   ```

   So the token itself goes in `~/.npmrc`, once per machine, by the
   operator. Create a classic token at github.com/settings/tokens with the
   `read:packages` scope alone and a reasonable expiry, then write it
   without leaving it in the shell's history:

   ```sh
   read -s NPM_READ_TOKEN
   touch ~/.npmrc && chmod 600 ~/.npmrc
   sed -i.bak '/^\/\/npm\.pkg\.github\.com\/:_authToken=/d' ~/.npmrc && rm ~/.npmrc.bak
   echo "//npm.pkg.github.com/:_authToken=${NPM_READ_TOKEN}" >> ~/.npmrc
   unset NPM_READ_TOKEN
   ```

   A plain `pnpm install` then reads the packages, a session's included.

   Why not `gh auth token` on the command line, as before: it gave each
   install gh's whole token (`repo`, `read:org`, ...), and Claude Code's auto
   mode rightly refuses that, so sessions could not install. A token limited
   to reading packages is, at worst, what a dependency could see.

   Rotation is the operator's, by hand: the token expires on the date set
   when it was created. Create a new one and run the same commands; the
   `sed` replaces the old line.

### A repo with a merge queue

A ruleset that requires checks requires a branch to be up to date before
it merges, and auto-merge never updates one: a PR set to merge itself that another merge
overtakes waits for someone to update it. A merge queue does it instead. It
builds each queued PR on top of the latest `main`, and of the PRs ahead of
it, as a commit on a temporary `gh-readonly-queue/main/...` branch, runs the
required checks on that commit, and merges it; a PR that conflicts, or fails
there, leaves the queue. It is for a repo whose PRs merge themselves, as
`gitops`' staging promotions do (workspace#139).

The queue waits forever for a required check that does not report on its
`merge_group` event. So every caller of a required check also triggers on
it, with the same jobs: the check's name, `<caller job> / <reusable job>`, is
the same on both events.

```yaml
# .github/workflows/issue.yml, of a repo with a merge queue
on:
  pull_request:
    types: [opened, edited, reopened, synchronize]
  merge_group:
    types: [checks_requested]

permissions: {}

jobs:
  issue:
    uses: 0xc0-labs/.github/.github/workflows/pr-issue.yml@main
```

On a merge group, a check that reads files reads its commit, the event's,
which `actions/checkout` takes by default:

- `kustomize-validate` validates it as on a PR.
- `pin-check` checks its pins. Its rules for the org's bots read a PR's own
  diff, which a merge group does not have: they run on the PR, and a queue
  takes a PR only once its required checks pass.
- `pr-issue` passes it, for the same reason: each of its PRs passed it.

`release-candidate` sets staging's PR to merge itself, with the same call
as without a queue: with one, GitHub enqueues the PR once its checks pass,
or at once if they have, and the queue merges it with the ruleset's method,
not the one the call names. A PR already queued is left as it is. When
GitHub answers that nothing is left to wait for, the PR is enqueued, not
merged: the REST merge refuses a branch that requires a queue.

The callers come first, the ruleset's queue last: a queue that requires a
check its callers do not yet report on `merge_group` blocks every merge.
Then a person merges with "Merge when ready", which queues the PR.

The ruleset's queue (`merge_queue = true` in `terraform.tfvars`, `gitops`
alone) is set to:

- **Squash**, as every PR here; the queue ignores the method a PR names.
- **Build up to 5, merge 1 at a time**: PRs are rare, so the build limit
  hardly matters, and merging one per group keeps one commit on `main` per
  PR, and one promotion per commit. They still build on top of each other.
- **No wait**: a minimum group of 1 merges at once.
- **All green**: each PR's own merge commit must pass the checks.
- **Checks time out after 30 minutes**, well over `validate`'s run.
- **No strict up-to-date policy**: the queue builds on the latest `main`,
  which is what the policy asked of a branch, and a PR that a merge
  overtook could not otherwise enter without someone updating it. GitHub's
  [documentation](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/configuring-pull-request-merges/managing-a-merge-queue)
  says the queue "provides the same benefits as" it.

## Path gates

A workflow runs only for a change it cares about (operator decision,
2026-10-12; .github#130). The decision is here, in the reusable workflows, and
not in the callers: a caller's `paths-ignore` on a required check leaves the
check unreported and blocks the PR for good, and `paths` on a push to `main`
is a copy of what the workflow knows. So callers trigger on every PR and every
push to `main`, and every job of a workflow but `pr-issue`'s waits for its
`changes` job. That job skips them when nothing counts, and a skipped job
counts as passed under its usual check name: a required check never blocks.
`advisory-check` is an exception: never a required check, it is gated by
its caller's `paths` and has no `changes` job (Advisory check). `pieces-check`
is another: what counts for each piece is the caller's own list. `podman-check`
and `command-check` are the last: they run whenever their caller calls them.

`changes` is the composite action `.github/actions/changes`, which every
workflow calls as `0xc0-labs/.github/.github/actions/changes@main`. It reads
the changed files from GitHub's compare API, so it needs no checkout, and its
token reads only contents:

- a **push** compares the branch's previous commit with the new one;
- a **PR**, its base with its head;
- a **merge group**, its base with its head, so a group runs what its PRs ran;
- anything else (`workflow_dispatch`, a schedule) always runs;
- a new branch, a base GitHub cannot find (a force-push), a compare that
  fails, or 3000 files or more run the work: a gate never skips by guess.

A path counts unless the **central list** ignores it, one file for every
workflow, `.github/actions/changes/ignore.txt`:

```
.claude/**   **/*.md   docs/**   LICENSE
```

A workflow may restrict what counts to its own paths. A path outside them
does not count, nor one inside them that the central list ignores, unless the
workflow ships it (a package's README is in the package):

| Workflow | Counts |
|---|---|
| `semgrep`, `ansible`, `packer`, `tofu-apply`, `package-release`, `release-candidate`, `release` | whatever the central list does not ignore. `ansible` and `packer` then pick the playbooks and templates the change affects. `package-release` also runs on a push to another package, which finds a release left undone, and counts its package's markdown. `release` run by hand always runs |
| `node-check` | under `working-directory`, plus the root's `mise.toml`, `mise.lock`, `.mise/`, `pnpm-lock.yaml`, `pnpm-workspace.yaml` and `.npmrc`; with `.`, the whole repo |
| `python-check` | under `working-directory`, plus the root's `mise.toml`, `mise.lock`, `.mise/`, `pyproject.toml` and `uv.lock`; with `.`, the whole repo |
| `rust-check` | under `working-directory`, plus the root's `mise.toml`, `mise.lock`, `.mise/`, `Cargo.toml`, `Cargo.lock` and `rust-toolchain.toml`; with `.`, the whole repo |
| `container-image` | under `context`, and the `file`; with `.`, the whole repo. For pull requests alone: a push to the default branch always builds |
| `tofu-plan` | what `paths` matches, a regex: `^(environments/\|modules/\|mise\.toml$)` by default. A module's `README.md` counts too, the central list notwithstanding: the plan checks it is regenerated |
| `kustomize-validate` | under each glob of `components`, under `manifests`, and under the other children of each glob's parent: for `platform/* apps/*/prod apps/*/staging`, `apps/<app>/base` counts with the environments that include it. Derived by `.github/actions/component-paths`, so a caller sets nothing |
| `pin-check` | the `pins`. A PR of one of the org's bots is always checked: what a bot may change is what its checks guard |
| `plugin-version` | under `plugins`, and the `marketplace` file, markdown included |
| `hook-tests` | whatever the central list does not ignore, and everything under `plugins/` |
| `pr-issue`, `spec-first` | always: they check the PR, not the code |

`tofu-apply` skips only on the central list: a root reads more than
`environments/` and `modules/`, and the apply re-plans anyway.

A caller changes the definition through two inputs every gated workflow
takes, globs separated by whitespace (`*` inside a directory, `**` across
them), added to the workflow's own and never replacing them:

- `skip-paths`: more paths that never cause work, as `generated/**`.
- `work-paths`: paths that always do, even those the central list ignores. An
  app whose image copies in its blog's markdown passes `content/**`.

No caller needs either today. `container-image` reads its `context`, but
`release-candidate` and `release` do not: an app whose image holds a
subdirectory passes them the other paths in `skip-paths`.

**A push to the default branch builds every image**, whatever it touched: the
gate decides for pull requests alone, and `skip-paths`, `work-paths` and
`context` narrow nothing there. Every commit on `main` then has its own
`sha-<7>` image, which is what its rc or its release pins (Application repos).
An image whose context did not change costs its layers' restore from the
build cache. The gate stays on the rc and the release: a push that changes
nothing but markdown still cuts no version.

`.github/actions/changes/test.sh` holds the decision's cases: run it with
`bash` after a change to the central list or to the action.
`.github/actions/component-paths/test.sh` holds `kustomize-validate`'s, and
`.github/actions/pin-check/test.sh` the cases of which images `pin-check`
takes as one application's, and `.github/actions/newer-version/test.sh` those
of when a later commit already carries a version.

## Semgrep

`semgrep` scans a repo with Semgrep Community Edition and fails on a finding
(operator decision, 2026-10-12; workspace#150). It logs in to nothing, so it
runs on GitHub's runners in a public repo and on the self-hosted ones in a
private one, and `--metrics=off` keeps telemetry off.

- **The engine** is the caller's: `"pipx:semgrep"` pinned in its `mise.toml`,
  with `python` and `uv` pinned beside it, and `mise lock` (`locked = true`
  refuses the install otherwise). The `tools` input names what to install
  (`python uv pipx:semgrep` by default).
- **The rules** are a fixed commit of
  [`semgrep/semgrep-rules`](https://github.com/semgrep/semgrep-rules), the
  `rules-ref` input, never a registry config (`p/...`) that changes between
  runs. They are fetched at that commit, not vendored: the repo is public.
  Bumping `rules-ref` is one PR here, for every caller, and its findings in
  each repo are fixed in that repo's PR.
- **Security rules only** (operator decision, 2026-10-12; .github#136). The
  workflow keeps, from the `rule-sets` directories, each rule whose metadata
  `category` is `security`, chosen rule by rule because most directories mix
  categories, and runs nothing else. The first runs under `rule-sets` by
  language mixed in style, React, i18n and best-practice rules, and their
  findings were waived, not fixed.
  - **In**: `typescript` and `javascript` (TypeScript and JavaScript),
    `terraform` (HCL), `yaml/kubernetes` and `yaml/github-actions`
    (manifests and workflows), `dockerfile`, `bash`, `python` and `rust`.
  - **Out, by category**: `best-practice`, `correctness`, `portability`,
    `compatibility`, `maintainability`, `performance`, `caching` and `audit`,
    wherever they sit: `react` and `lang` in `typescript` and `javascript`,
    the cloud-provider directories of `terraform`, `yaml/kubernetes/best-practice`,
    `dockerfile/best-practice` and `dockerfile/correctness`, and the style
    and framework-convention rules of `python`. That drops the React
    props, i18n and sleep rules, and `third-party-action-not-pinned-to-commit-sha`
    (`audit`; `pin-check` holds every action to a SHA).
  - **Out, by directory**: `yaml/semgrep` (rules for writing rules),
    `generic` (secrets are Vault's and GitHub's secret scanning's), and the
    languages the org does not write.
  - The selection relies on the rule files' layout (each rule opening with
    `- id:`); the job fails if it selects none, and a bump of `rules-ref`
    checks the count it prints.
- **What it scans.** A pull request scans the files it changes and fails only
  on the findings it brings in (`--baseline-commit` on the PR's base, fetched
  because the checkout is shallow); a push to main and a merge group scan the
  whole repo, so nothing slips past main. When the base cannot be fetched, the
  scan is whole. The job summary says which one ran (.github#178).
- **Which rule-sets it loads** (.github#184). Nearly all of a scan's time is
  Python parsing and validating the rules it loads (about 30 s on GitHub's
  runners and 93 s on the org's for all 761), whatever the files, so a scan
  loads only the rule-sets whose languages its files have. The mapping is in
  the workflow, beside the selection, from the extensions Semgrep gives each
  rule-set's languages: `typescript` and `javascript` for `.ts`, `.tsx`,
  `.js`, `.jsx` and their `m`/`c` variants; `terraform` for `.tf`, `.hcl` and
  `.tfvars`; `yaml/kubernetes`, `yaml/github-actions` and `dockerfile` for
  any YAML (the last holds a rule for compose files; `dockerfile` also for
  `Dockerfile*` and `Containerfile*`); `bash` for `.sh`, `.bash`, `.zsh` and
  `.ksh`; `python` for `.py` and `.pyi`; `rust` for `.rs`. The generic rules of `javascript`
  (`.pug`, `.ejs`, `.hbs`, `.mustache`, `.twig`, `.vue`) and of `python`
  read templates, so `.html` loads both and the others load `javascript`.
  A file with none of these and a `#!` first line loads what its interpreter
  says (`python`; `node`, `deno` or `bun`; a shell), and `bash` with `python`
  when it names none: never no rule-set for a file Semgrep would read. A
  rule-set in the `rule-sets` input that the mapping does not name is always
  loaded. A pull request reads its changed files, so it loads few; a push to
  main and a merge group read every tracked file, so they load the rule-set of
  every language the repo has. When no file calls for any, Semgrep does not
  run, and the job passes and says so in its summary, which otherwise names
  the rule-sets loaded and their rules. A new language is a new entry in the
  mapping, with its rule-set.
- **The licence** is the Semgrep Rules License v1.0: the rules may be used
  "only for your own internal business purposes", and not distributed or made
  available to others as a service. A scan of our own code in our own CI is
  that use. Hence the rules are never copied into a repo.
- **Findings** fail the job and show in the job summary with file, line and
  rule. Nothing goes to code scanning: its SARIF carries the findings a
  `nosemgrep` waives too, so each waiver would reopen as an alert to dismiss
  by hand, and a private repo on GitHub Free has no code scanning at all. No
  caller grants `security-events: write`.

A repo calls it with a thin caller and declares the tools:

```yaml
# .github/workflows/semgrep.yml, of an application
on:
  pull_request:
  push:
    branches: [main]

permissions:
  contents: read

jobs:
  semgrep:
    uses: 0xc0-labs/.github/.github/workflows/semgrep.yml@main
```

```toml
# mise.toml
python = "3.12.14"
uv = "0.12.17"
"pipx:semgrep" = "1.180.0"
```

### The rule for a finding

- **A finding is fixed in the PR that meets it.**
- **`nosemgrep: <rule-id>` is only for a false positive**: the code already
  does what the rule asks, and the comment says where (the validating
  function, the escaping call, the pinned value). Put it on the line the
  finding names, with the rule's last segment as the summary shows it:
  `# nosemgrep: unsafe-add-mask-workflow-command - the reason, and where`. A
  waiver without that does not pass review.
- **A rule that does not fit our code is a ruleset decision**, made here with
  its reason (a directory or a rule left out of the list above), never a
  waiver on each line.
- **A real weakness is never waived.** If it cannot be fixed in that PR, its
  fix is an issue of its own that blocks the PR.

## Advisory check

`advisory-check` compares a repo's lockfiles with the published advisories
(OSV-Scanner, against [osv.dev](https://osv.dev)) and fails when a locked
dependency has one the repo has not accepted (0xc0-labs/workspace#377). It
is for what Renovate leaves: an advisory with no fixed version, or one
published before Renovate's pull request exists, and the informational ones,
such as a crate declared unmaintained. Renovate stays as it is. It logs in to
nothing, so it runs on GitHub's runners in a public repo and on the
self-hosted ones in a private one.

- **What it checks**: every lockfile the checkout tracks (`Cargo.lock`,
  `pnpm-lock.yaml`, `uv.lock`, and the other formats the scanner reads),
  found by the scanner walking the tree and skipping what `.gitignore`
  ignores. The caller lists none: a new lockfile is checked the day it is
  added.
- **What it leaves out**: `.mise/`, the locks of the repo's own tools,
  which are bumped with the tool; and SBOMs and vendored directories, which
  the scanner reads by default and the org does not keep. A repo with no
  lockfile outside `.mise/` passes, and its summary says so.
- **The scanner** is the caller's: `osv-scanner` pinned in its `mise.toml`,
  and `mise lock`. The `tools` input names what to install (`osv-scanner`
  by default).
- **The summary** lists the lockfiles checked and, for each advisory not
  accepted, its ids, the package and version, the lockfile, and the fixed
  versions, or `no fix`.

**When it runs is the caller's**, and it is not every pull request: a
nightly `schedule` against `main`, which catches an advisory published
since the last run, and a `pull_request` gated by `paths` to the lockfiles,
the manifests and the accepted list, which checks a dependency before it
merges. This is the one caller that filters paths (Path gates): the
workflow has no `changes` job. It is **not a required check**, so a new
advisory fails the night's run on `main`, not an unrelated pull request.

```yaml
# .github/workflows/advisory-check.yml, of an application
on:
  schedule:
    - cron: "17 3 * * *"
  pull_request:
    paths:
      - "**/Cargo.lock"
      - "**/Cargo.toml"
      - "**/pnpm-lock.yaml"
      - "**/package.json"
      - "**/uv.lock"
      - "**/pyproject.toml"
      - osv-scanner.toml
      - .github/workflows/advisory-check.yml
  workflow_dispatch:

permissions:
  contents: read

jobs:
  advisories:
    uses: 0xc0-labs/.github/.github/workflows/advisory-check.yml@main
```

```toml
# mise.toml
osv-scanner = "<version>"
```

**An advisory with no fix is accepted** in the scanner's own file,
`osv-scanner.toml` at the root of the repo that holds the dependency, which
covers every lockfile in it. One `[[IgnoredVulns]]` entry each, with three
fields:

```toml
[[IgnoredVulns]]
id = "RUSTSEC-2023-0089"
reason = "atomic-polyfill comes in through heapless; no release of it drops the crate yet"
effectiveUntil = 2027-06-30
```

- `id`: the advisory, by any of its ids or aliases.
- `reason`: why it is accepted, and what would end it.
- `effectiveUntil`: the date after which it is asked again. Past it, the
  advisory fails the job as if it had never been accepted. Older scanners
  call the field `ignoreUntil`, which the current ones still read with a
  warning.

**A failed scheduled run** means an advisory published since the last one
reached a locked dependency, or an accepted one reached its date. It is
fixed in a pull request of that repo: the bump, or the entry in
`osv-scanner.toml`. Nobody is notified yet: the alerts' contact point is not
chosen.

## Bootstrap

This repo creates every repo in the org, itself included, so the first run
cannot come from CI. The order matters:

1. **First apply, rulesets disabled.** With them active, `main` could not
   receive its initial push.
   `scripts/tofu prod apply -var bootstrap=true`
2. **Push the existing history** of every repo whose entry in
   `terraform.tfvars` has no `auto_init` to its new remote.
3. **Its secrets come from Vault** (`ci/github/org-app`, `ci/shared/rustfs`),
   read by `scripts/tofu` with the operator's token. With Vault down, restore
   it first (`vault` repo, README); in the meantime the operator can export
   the `TF_VAR_github_app_*` and `AWS_*` variables by hand, and `scripts/tofu`
   reads only what is unset.
4. **Second apply, rulesets active.** `scripts/tofu prod apply`
   From here on, every change goes through a PR and `org-apply`.

## Adding a repo

An entry in `repositories`, in `environments/prod/terraform.tfvars`, and a PR.
How its `main` gets its first commit decides the rest:

- **Brand new, no history anywhere:** `auto_init = true`. GitHub creates it
  with an initial commit, and its ruleset is active from the start.
- **Existing history, pushed from a local repo:** `bootstrap = true`. Only its
  ruleset is created disabled. Push the history, then a second PR removes the
  flag, and the ruleset turns active. Every other repo stays protected
  throughout. If its CI needs secrets, it gets a `ci/<repo>/` path, a policy
  and a JWT role in the `vault` repo.

The module creates no files in the repo. Its `.claude/settings.json`, and
installing the `0xc0` plugin on each machine, are in `agent-config`'s
[Installing](https://github.com/0xc0-labs/agent-config#installing).

## The admins team

`0xc0-labs/admins` is the team that operates the estate. Its members can
approve production applies, beside the operator: it is a reviewer of every
`production` environment. It is also what Cloudflare Access, Argo CD, Grafana
and Vault check to let someone in. It holds read (`pull`) on each repo that has
a production environment, and nothing else: GitHub silently drops a reviewer
team that has no access to the repo, so do not remove that permission as
unused. Its members are otherwise org members with their usual access.

To add or remove an admin, add or remove one line of `admins` in
`environments/prod/terraform.tfvars` (login and role, `member` or
`maintainer`), then apply. The list is authoritative: a login not in it is
removed from the team.

## Concurrency

Several PRs can plan, and several merges can apply, against the same state,
and every push to a PR runs its checks again.

- **Plans**: one at a time per PR and root. A newer push replaces a plan that
  has not started; a running plan is never cancelled, because killing tofu
  mid-run can leave the lock behind.
- **Applies**: queued per root, oldest first, never cancelled once running. If
  a third merge arrives while one apply runs and another waits, the waiting one
  is dropped — `main` is linear, so the newest commit already contains it.
- **Every apply re-plans** against the live state. The plan posted on a PR is
  for review; it is never what gets applied.
- **Locks are waited for**, not failed on: 5 minutes for plans and local runs,
  10 for CI applies.
- **Stale PR plans** — PR B planned before PR A merged — are stopped by the
  ruleset requiring branches to be up to date.
- **An application's checks**, `node-check` and `container-image`: one run
  per PR and app. A newer push to a PR cancels its older run's check or image
  job, whichever is running, and frees that runner. A run on `main` is never
  cancelled, nor any run but a PR's: each `main` commit gets its own release
  candidate. The `concurrency` lives in the two reusable workflows, not in
  their callers (#113): a called workflow's `github` context is its
  caller's, so the group is the caller's workflow and PR, and no caller adds
  any. Its key ends in what tells an app apart: `node-check`'s in its
  `working-directory`, `container-image`'s in its `image-suffix`. A caller
  that checks the front (`.`) and a sub-app (`cms`) therefore runs both side
  by side, and builds both images, where one shared group made the later
  job cancel the earlier (#171). An app's check and image may or may not
  share a group (the front's differ, `.` and empty; the CMS's both end in
  `cms`), and it does not matter: the `image` job `needs` its `check`, as
  in Application repos' example, so they never run together.
- **Drafts**: `container-image` skips its `image` job on a draft PR and
  builds on one that is not, and on every push to `main`. The skipped job
  reports `skipped`, which a required check counts as passing: right, since
  a draft cannot be merged. The caller's `pull_request` trigger must list
  `ready_for_review` (the `types` of the example in Application repos), or
  marking the PR ready starts nothing. `node-check` still runs on drafts:
  the sessions need its result before they mark a PR ready.
  Marking it ready reruns the caller's workflow, and `node-check` does not
  test the commit again when its draft run already did (workspace#180):
  a run that passes writes a cache entry keyed by the commit under test
  (the PR's merge commit) and the working directory, under a path relative
  to the workspace (A cache's path, below), and on
  `ready_for_review` the `check` job looks it up and, on a hit, ends in
  about a minute with every step but the lookup skipped. The job still
  succeeds, never `skipped`: a required check counts `skipped` as passing,
  so only a real pass of that same commit may stand in for the tests. A
  miss runs in full: the last run failed or was cancelled, there was none,
  or `main` moved and the merge commit is a new one. A push is a new commit
  too. The caller's `coverage` job finds no report artifact in that run and
  posts nothing, so the comment stays the draft's.
- **A cache's path reads the same on every runner instance.**
  `actions/cache` tells two entries of one key apart by a version it hashes
  from its `path` input as written, so a job finds an entry only when it
  names the same paths. Each of the org's runner instances `<n>` has its own
  work folder, `/var/lib/github-runner/<n>/_work`, which `${{ runner.temp }}`
  and the workspace's absolute path name, and its own home,
  `/home/runner-<n>` (`infrastructure`,
  `ansible/roles/github_runner/README.md`). A path under either finds only
  what the same instance number saved, on either VM: until #236, a
  `ready_for_review` run that landed on another instance ran its checks
  again in full, and a new `Cargo.lock` rebuilt every dependency on each
  instance in turn. So a reusable workflow gives `actions/cache` a path
  relative to the workspace (the pass records, `<workflow>-check-passed`;
  `packer`'s `.packer-plugins`; `rust-check`'s target directory), or one
  under `/var/tmp` (`rust-check`'s Cargo and rustup homes): each instance's
  own, its unit's `PrivateTmp`, under one name on all of them, on the VM's
  disk, and removed when the unit stops after its job. Not `/tmp`, which
  Debian 13 keeps in memory, where a Rust `target` of about 2 GB does not
  belong. GitHub's runners, all alike, keep Cargo's and rustup's homes
  where they are. `mise-action`'s own cache is mise's data folder, which
  defaults to `~/.local/share/mise` and so names the instance: on the org's
  runners every use exports `MISE_DATA_DIR=/var/tmp/mise` before the action
  (the action's `mise_dir` input alone moves its cache and its `PATH`, not
  where mise installs, and mise would then find nothing in the folder the
  cache holds). A hit shows as `mise cache restored from key: …`, and the
  install that follows downloads nothing. Entries saved under the home path
  are never restored into `/var/tmp/mise`, as the version differs; they age
  out. `rust` in that folder is a link into `$CARGO_HOME/bin`: restored on an
  instance whose `/var/tmp` is empty it dangles, mise counts the tool as not
  installed and installs it again, toolchain included (#237).
- **Timeouts**: each of those jobs stops well above its usual time, under 5
  minutes, so a hung one frees its runner long before GitHub's default 6
  hours. The image's is the longer: a cold build cache rebuilds every layer.

## Secrets

In Vault, never in a repo, not even encrypted. Each repo's CI reads only what
its policy names, from the `ci/` engine: its own `ci/<repo>/*` and the
`ci/shared/*` secrets it is granted by name. Rotation is the operator's, by
hand in Vault. With the cluster or Vault down, the pipelines have no
credentials until Vault is restored from PBS and unsealed: the accepted risk
(`vault` repo, README).

## State

RustFS at `https://s3.0xc0.cc`, bucket `tfstate`, locked with a lockfile. It is
reachable only from inside the network: from the CI VMs, or over WARP for local
runs. Every root in the org has its own key; roots never share a state.
