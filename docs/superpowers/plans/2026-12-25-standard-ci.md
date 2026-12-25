# Standard CI for the apache role

> **For agentic workers:** the line's own session does these tasks in order (superpowers:executing-plans);
> they are small and build on each other. Steps use checkboxes for tracking.

**Goal:** the apache role runs the standard CI with every system and check of today, and is ready to
publish from a tag.

**Spec:** [One standard CI and Galaxy release for the 26 roles](https://github.com/michaelrigart/ansible-role-aliases/blob/609a894b6ab9e0be755699931f11b58093425dab/docs/superpowers/specs/2026-12-25-standard-ci-design.md),
step 6, in `michaelrigart/ansible-role-aliases`

**Status:** Implemented by the pull request from `feat/standard-ci`; Task 4 runs on that pull request

## What is special here

- The container and its option `--init` live in the workflow today. They move to `tests/run.sh`.
- Four task files lie beside the playbooks. `tests/lint.sh` reads every YAML file there as a playbook, so
  they move to `tests/tasks/`.
- The workflow links the role into `~/.ansible/roles`, and `converge.sh` into a temporary folder. One
  link in the repository, `tests/roles/apache`, replaces both, as in aliases. Its name is short on
  purpose: `ansible-lint` follows the link into itself, and with `michaelrigart.apache` the path gets
  too long for macOS.
- Today's lint runs without a profile. The shared one, `production`, leaves out five rules that ran until
  now: `args`, `complexity`, `event-query`, `loop-var-prefix` and `run-once`. `tests/run.sh` runs today's
  lint command too, as [decision 2 of the spec](https://github.com/michaelrigart/ansible-role-aliases/blob/feat/standard-ci-2/docs/superpowers/specs/2026-12-25-standard-ci-design.md#decisions-made-without-you)
  says.
- `meta/main.yml` and the README already use `michaelrigart`, so they do not change.

## Global constraints

- `ci.yml`, `tests/lint.sh`, `.ansible-lint` and `tests/requirements.txt` equal those of aliases, byte
  for byte. The tests need no collection, so `ansible` is not added.
- `tasks`, `handlers`, `defaults`, `files`, `vars` and `meta` do not change.
- No assertion in the scenarios changes, and none goes.
- The role tests run on GitHub only, on the pull request. Here run only the checks that need no
  container. Nothing in this plan pushes a tag.

## Review focus

1. A check that fails inside the container: `run.sh` exits non-zero on the host (Tasks 2 and 4).
2. A second run that changes something, or a deprecation warning: `cases.sh` fails, as `converge.sh` did
   (Task 2).
3. A task file that includes another one after the move: it still finds it (Task 1).
4. The role is mounted read-only: no check writes into it (Task 2).

## Task 1: The lint contract

**Depends on:** nothing

**Files:** copy `.ansible-lint`, `tests/lint.sh` and `tests/requirements.txt` from aliases; move
`cgi.yml`, `failed_switch.yml`, `real_file.yml` and `run_role.yml` from `tests/` to `tests/tasks/`;
create the link `tests/roles/apache` to `../..`; modify `tests/scenarios.yml`, `tests/test.yml`

- [x] **Step 1:** Copy the three files. `tests/lint.sh` fails, because the task files are no playbooks.
- [x] **Step 2:** Move the four files unchanged, and let `scenarios.yml` include them from `tasks/`.
- [x] **Step 3:** Add the link, and use `role: apache` in `tests/test.yml`.
- [x] **Step 4:** `tests/lint.sh` passes: exit 0, both playbooks listed, profile `production`.
- [x] **Step 5:** Commit: `Lint the tests with the shared settings`

## Task 2: One entry point for the tests

**Depends on:** Task 1

**Files:** rename `tests/converge.sh` to `tests/cases.sh`; create `tests/run.sh`

**Interfaces:** `tests/run.sh <image>` runs on the host and exits 0 only when every check passes in a
fresh container of that image. Without an image it prints `usage: tests/run.sh <image>` and fails.

- [x] **Step 1:** Rename. `cases.sh` finds the role through the link, so its own link and
  `ANSIBLE_ROLES_PATH` go. The three plays and their checks stay.
- [x] **Step 2:** Write `tests/run.sh` as in aliases, plus `--init`.
- [x] **Step 3:** `bash -n` passes for both scripts, and both are executable in git. Without an argument
  `run.sh` prints its usage and exits non-zero.
- [x] **Step 4:** Against `origin/main`, the four task files are pure renames and `scenarios.yml` differs
  only in the folder of its includes, so every scenario of today runs.
- [x] **Step 5:** Commit: `Start the role's tests from the host`
- [x] **Step 6:** Before the container, `run.sh` runs `ansible-lint --offline --config-file /dev/null` and
  searches its output for deprecation warnings with the pattern of `tests/lint.sh`. With a stand-in for
  `docker`: `strategy: free` in `tests/test.yml` passes `tests/lint.sh` and fails `run.sh` with
  `run-once[play]`; a deprecation warning fails it; the exit code of `docker` comes through. A wrong option
  for a module only prints a warning, as today: `args` and `complexity` fail a run only with `--strict`,
  which this role never had.
- [x] **Step 7:** Commit: `Keep the lint rules that the shared profile leaves out`

## Task 3: The workflow

**Depends on:** Tasks 1 and 2

**Files:** copy `.github/workflows/ci.yml` from aliases

- [x] **Step 1:** Copy it. `git hash-object` gives the same id as in aliases for all four copied files.
- [x] **Step 2:** `tests/lint.sh` passes.
- [x] **Step 3:** Galaxy's importer 0.4.45, in scratch, loads the role: name `apache`, namespace
  `michaelrigart`, no error.
- [x] **Step 4:** Commit: `Run the standard CI and publish from a version tag`

## Task 4: On GitHub

**Depends on:** Tasks 1 to 3, the final review and Codex's approval

- [ ] **Step 1:** Compare the copied files with aliases again, just before the review.
- [ ] **Step 2:** Push and open the PR, on hold until aliases has published its first release and the
  shared files still match. That release is `v1.0.0`, or `v1.0.1` if decision 2 of the spec applies.
  `lint`, both `role` jobs and `ci` are green; `publish` is skipped. This is the first run of the role
  tests: fix what it shows, and have the fix reviewed.
- [ ] **Step 3:** Push one commit that breaks one assertion in `scenarios.yml`. Both `role` jobs and `ci`
  must turn red. Then put the branch back on the reviewed head with `--force-with-lease`, and wait for
  green.

## Old and new

| Today | Where it runs now |
|---|---|
| Syntax check of `tests/test.yml` and `tests/scenarios.yml` | `tests/lint.sh`, every playbook in `tests/` |
| `ansible-lint`, without a profile | `tests/run.sh`, the same rules, for each image; `tests/lint.sh` adds the profile `production` and `strict` |
| No deprecation warning in either | the same, in both lint runs |
| `tests/converge.sh` in `ubuntu:24.04` and `debian:13`, with `--init` | `tests/cases.sh`, in the same images with `--init`, started by `tests/run.sh` |
| The role with its defaults, twice; the second run changes nothing | `tests/cases.sh`, the same |
| Every play in `tests/scenarios.yml` | `tests/cases.sh`, the same plays |
| No deprecation warning in any of these runs | `tests/cases.sh` and `tests/tasks/run_role.yml`, the same |
| On pull requests | the same, and on pushes to `main` and version tags |
