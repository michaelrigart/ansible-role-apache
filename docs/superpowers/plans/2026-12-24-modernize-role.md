# Modernize ansible-role-apache: implementation plan

> **For agentic workers:** run this plan in the line's checkout with the `plan-run` skill. Steps use
> checkbox (`- [ ]`) syntax for tracking.

**Status:** Implemented — <https://github.com/michaelrigart/ansible-role-apache/pull/1>

**Goal:** The role converges on Ubuntu 24.04 and Debian 13 with ansible-core 2.21, and CI proves it.

**Architecture:** The role keeps its three task files and drives Apache's own `a2enmod` family.
`tests/converge.sh` is the one test entry point, locally and in CI. It runs `tests/test.yml` twice
and then `tests/scenarios.yml`, whose plays call the role through the real `ansible-playbook`
command and check the host afterwards.

**Tech stack:** ansible-core 2.21.3, ansible-lint 26.11.1, bash, GitHub Actions, Docker images
`ubuntu:24.04` and `debian:13`.

**Spec:** `docs/superpowers/specs/2026-12-24-modernize-role-design.md`

## Global constraints

- Touch only the paths under "May touch" in the spec. No Ansible collection.
- Full module names (`ansible.builtin.*`), `true`/`false`, quoted modes, task names with a capital.
- Public names stay: `apache_*` and `apache2_service_*` variables, the notify name
  `apache_restart`, the tags `package`, `configuration` and `service`.
- Every task ends with `ansible-lint` at 0 failures and no `[DEPRECATION WARNING]` in any output.
- No explanatory comments. Commits are small, with imperative messages.

## Review focus

Inputs the spec implies but its scenarios do not name. Each has its test in Task 2.

1. `apache_add_sites` with a real file: the site is copied and served.
2. An empty `apache_enable_confs` or `apache_enable_sites`: everything there goes off, no error.
3. A misspelled module: the role fails and has switched nothing off.
4. A real run with only `--tags configuration`: works, and restarts Apache.
5. An unlisted module that depends on the process model being replaced: both go off in one run.

## How to run the tests

From the checkout; the container is thrown away. Run both systems at the same time.

```
docker run --rm --init -v "$PWD":/role:ro ubuntu:24.04 /role/tests/converge.sh
docker run --rm --init -v "$PWD":/role:ro debian:13 /role/tests/converge.sh
```

Lint needs the role linked by name: `<ANSIBLE_HOME>/roles/michaelrigart.apache` pointing at the
checkout. In the sandbox, `ANSIBLE_HOME` and `ANSIBLE_LOCAL_TEMP` point into the scratchpad.

---

### Task 1: Test harness and package tasks

**Depends on:** nothing. **Review:** `sp-reviewer`, because Tasks 2 and 3 build on the harness.

**Files:**
- Create: `tests/converge.sh` (executable), `tests/requirements.txt`, `tests/run_role.yml`,
  `tests/scenarios.yml`
- Modify: `tests/test.yml`, `tests/inventory`, `tasks/main.yml`, `tasks/package.yml`,
  `handlers/main.yml`, `defaults/main.yml`, `meta/main.yml`
- Modify only as far as parsing needs: `tasks/configuration.yml`

**Interfaces (produced):**
- `tests/requirements.txt`: `ansible-core==2.21.3` and `ansible-lint==26.11.1`, the only place the
  versions are written.
- `tests/converge.sh`: bash, `set -euo pipefail`, run as root in a throwaway container. Installs
  `python3-venv`, makes a venv in a `mktemp -d` folder, runs
  `pip install -c tests/requirements.txt ansible-core`, links the checkout as
  `michaelrigart.apache` in a temporary `ANSIBLE_ROLES_PATH`, then runs `test.yml`, `test.yml`
  again (must report `changed=0`) and `scenarios.yml`. Any `[DEPRECATION WARNING]` fails it.
- `tests/run_role.yml`: a task file. Takes `role_vars` (dictionary, default `{}`), `role_args` (list,
  default `[]`), `role_fails` (default `false`) and `role_unchanged` (default `false`). Runs
  `ansible-playbook` on `test.yml` with them. Fails when the exit code does not match `role_fails`,
  when `role_unchanged` is true and the recap does not say `changed=0`, and on any
  `[DEPRECATION WARNING]`. Only a repeat of the same
  `role_vars` uses `role_unchanged: true`, which is what "second run" means below. Sets:
  - `role_run`: `rc`, `stdout`, `stderr` of that run
  - `apache_enabled`: sorted paths below `/etc/apache2` in `mods-enabled`, `conf-enabled` and
    `sites-enabled`, such as `mods-enabled/ssl.load`
- `tests/test.yml`: one play, `hosts: all`, `become: true`, role `michaelrigart.apache`.
- `tests/inventory`: `localhost ansible_connection=local`.

- [x] **Step 1: Write the harness and the scenarios for the packages** in `tests/scenarios.yml`,
  one play each, all with `role_args: [--tags, package]`:

| Play | Run with | Assert |
|---|---|---|
| Reject the old repository variable | `apache_ppa_repo: ppa:ondrej/apache2` | fails; `apache_repository` in the output; `/etc/apt/sources.list.d` unchanged |
| Accept a blank old repository variable | `apache_ppa_repo: ''` | succeeds |
| Install from an extra repository (Debian only) | first remove `python3-debian`; then `apache_repository` with `uris: http://deb.debian.org/debian`, `suites: trixie-backports`, `components: main`, `signed_by: /usr/share/keyrings/debian-archive-keyring.gpg` | `apache.sources` exists; `apt-cache policy` lists `trixie-backports/main`; a second run has `changed=0` |

- [x] **Step 2: Run it on both systems.** Expected: FAIL at the first run, because `include` was
  removed.
- [x] **Step 3: Rewrite the package side.**
  - `tasks/main.yml`: `import_tasks` for both files with their tags, then the service task.
  - `tasks/package.yml`: the `apache_ppa_repo` guard (`ansible.builtin.fail`, first task);
    `ansible.builtin.deb822_repository` named `apache` with `install_python_debian: true`, when
    `apache_repository` is not empty; one `ansible.builtin.apt` task for the whole list, with
    `cache_valid_time` 0 when `apache_repository` is set, else 3600.
  - `defaults/main.yml`: drop `apache_ppa_repo`, add `apache_repository: {}`.
  - `handlers/main.yml`: `Restart Apache`, `listen: apache_restart`, not when
    `apache2_service_state` is `stopped`.
  - `meta/main.yml`: as "Metadata" in the spec.
  - `tasks/configuration.yml`: current syntax only (loops, module names, booleans, `check_mode`), no
    new behaviour yet.
- [x] **Step 4: Run it on both systems.** Expected: FAIL, now at `a2enmod mpm_prefork` with "cannot
  proceed due to conflicts", which is Task 2's first failing test. Then run `scenarios.yml` alone in
  a fresh container of each system, with the commands `converge.sh` uses. Expected: PASS.
- [x] **Step 5: Lint and commit** ("Rewrite the package tasks for ansible-core 2.21", with the
  harness in a commit of its own before it).

### Task 2: Modules, configs and sites

**Depends on:** Task 1 (`tests/run_role.yml`, `tests/converge.sh`).

**Files:**
- Modify: `tasks/main.yml` (`APACHE_CONFDIR` around the import), `tasks/configuration.yml`,
  `defaults/main.yml`, `tests/scenarios.yml`
- Create: `vars/main.yml`, `tests/files/extra.test.conf`, `tests/real_file.yml`,
  `tests/cgi.yml`, `tests/failed_switch.yml`

**Interfaces (produced), all internal, in `vars/main.yml`:**
- `apache_mpms`: `[mpm_event, mpm_prefork, mpm_worker]`
- `apache_wanted_mpms`: those of `apache_mpms` that are listed or that a listed module needs
- `apache_current_mpms`: the process models that are on before the role changes anything
- `apache_replaced_mpms`: those of them that are not wanted; used only when a model is wanted
- `apache_prefork`: whether `mpm_prefork` is the model that will run: the wanted one or, when none
  is wanted, the current one
- `apache_wanted_mods`: `apache_enable_mods` and what they depend on, with `cgid` for `cgi` unless
  `apache_prefork`
- `apache_wanted_confs`, `apache_wanted_sites`: the enable list minus the exact file names in the
  matching remove list, all without `.conf`
- `apache_unlisted`: per folder (`mods-enabled`, `conf-enabled`, `sites-enabled`) the names that are
  on and not wanted; the process models only when one is wanted

- [x] **Step 1: Write the scenarios,** one play each, in this order:

| Play | Run with | Assert |
|---|---|---|
| Apply the defaults | nothing | HTTP 200 on `http://localhost/`; `mpm_prefork` and `reqtimeout` on, `mpm_event` off |
| Switch off what is not listed | enable sites `hand` and `Hand`, config `hand-conf` and module `cgid` by hand; run with `--check --tags configuration`, then without | preview: `hand`, `Hand`, `hand-conf` and `cgid` each reported as `changed` and all still on; then all off |
| Keep the dependencies of a listed module | `ssl` on by hand without its dependency, and `mpm_event` beside `mpm_prefork`; the default modules plus `ssl` and `lbmethod_byrequests` | `ssl`, `socache_shmcb`, `lbmethod_byrequests` and the indirect `slotmem_shm` on, `mpm_event` off; second run `changed=0` |
| Keep the process model when none is listed | switch to `mpm_event` first and make its `.conf` in `mods-enabled` a real file; then the default modules without a process model | `mpm_event` still on, `mpm_prefork` off; HTTP 200 |
| Follow the process model a module needs | from there, `needs_prefork` (a file in `mods-available` holding `# Depends: mpm_prefork`) listed without a process model, with a stray `mpm_event.conf.bak` in `mods-enabled` | `needs_prefork` and `mpm_prefork` on, `mpm_event` off; second run `changed=0` |
| Choose between cgi and cgid | from there, the defaults without a process model plus `cgi`, with in turn `mpm_prefork`, nothing, `mpm_worker`, nothing, `mpm_event`, nothing and `needs_prefork` | only `cgi` on for the first two and the last, only `cgid` for the others, each with its own process model and no other; each second run `changed=0` |
| Switch off a module with its process model | from there, the defaults with `mpm_worker` for `mpm_prefork` | `needs_prefork` and `mpm_prefork` off, `mpm_worker` on |
| Reject two process models | `mpm_event` and `needs_prefork` listed while `mpm_worker` is on | fails; both names in the message; `apache_enabled` the same as before |
| Reject a misspelled module | with `mpm_worker` on and `cgid` enabled by hand: the defaults (so `mpm_prefork`) plus `no_such_module` | fails; the name in the message; `apache_enabled` the same as before |
| Accept names with and without the suffix | sites `[000-default]`, configs `[charset.conf, security]` | those three on, the other default configs off; second run `changed=0` |
| Add and remove a site | `apache_add_sites: [extra.test.conf]` with `extra.test` listed and only `--tags configuration`; then the same lists with `apache_remove_sites: [extra.test.conf, 000-default]` | first: `extra.test.conf` on and served; then: file and link gone, `000-default.conf` still on, a new process id in `/run/apache2/apache2.pid`, HTTP 200, second run `changed=0` |
| Add and remove a config | the same for the config lists, removing `[extra.test.conf, charset]` | first: `extra.test.conf` on; then: file and link gone, `charset.conf` still on, a new process id, HTTP 200, second run `changed=0` |
| Accept empty lists | `apache_enable_confs: []`, `apache_enable_sites: []` | nothing in `conf-enabled` or `sites-enabled` |
| Reject a real file | from the defaults, lists that add and remove modules (`mpm_event` for `mpm_prefork`), configs and sites; with in turn an empty regular file `mods-enabled/mpm_prefork.conf`, `mods-enabled/rewrite.conf`, `conf-enabled/real.conf` and `sites-enabled/real.conf`; `--check --tags configuration`, then without | both fail; the path in the output; the files and links under `/etc/apache2` the same as before, after each |
| Keep the process model on when a run fails | from the defaults, `mpm_event` listed for `mpm_prefork`; with in turn an empty regular file `mods-enabled/mpm_event.conf` or `mods-enabled/mpm_event.load`, and a link `mods-enabled/elsewhere.load` to an empty file in `/srv` | fails with the error of Apache's own tool; `apache2ctl -M` passes and shows `mpm_prefork` as the only model |
| Work in another configuration folder | a copy of `/etc/apache2` as `/etc/second`, an empty site `both.conf` on in both; the defaults with `apache_server_root: /etc/second` | `both.conf` off in `/etc/second`, still on in `/etc/apache2` |
| Leave a stopped service stopped | first the defaults with `apache_enable_confs: []` and `apache2_service_state: stopped`; then the same with `[charset]` | `conf-enabled/charset.conf` on; nothing listens on port 80 |

  `tests/files/extra.test.conf` is a virtual host on `*:80` with `ServerName extra.test` and
  `Redirect 410 /extra`. The test requests `/extra` with the header `Host: extra.test` and expects
  410, which no other site answers.

- [x] **Step 2: Run it on both systems.** Expected: FAIL at the first run, on `mpm_prefork`.
- [x] **Step 3: Rewrite `tasks/configuration.yml`** in the order the spec gives under "Modules" and
  "Configs and sites", and add `reqtimeout` to the default modules. Commands keep `creates` and
  `removes`, so `--check` stays exact. This read-only task comes first (`check_mode: false`,
  `changed_when: false`, `removes` on the `mods-available` folder). It lists what the listed modules
  depend on, and fails on a module file it cannot read before anything is switched. A preview
  fails the same way, because the real run with the same tag would too.

```sh
available="{{ apache_server_root }}/mods-available"
missing=0
deps() {
  needs=$(sed -n 's/^# Depends: //p' "$available/$1.load") || { missing=1; return; }
  for mod in $needs; do
    echo "$mod"
    deps "$mod"
  done
}
for mod in {{ apache_enable_mods | map('quote') | join(' ') }}; do deps "$mod"; done
exit "$missing"
```

  One `ansible.builtin.find` (`*.load` or `*.conf`, `file_type: any`) lists all three folders before
  any change. The role then fails on each listed path that is not a link and whose name is in
  `apache_unlisted`. The process model changes in one shell command, after every other unlisted
  module is off: the replaced ones off, the wanted one on, and when that fails the replaced ones on
  again and exit 1.
- [x] **Step 4: Run it on both systems.** Expected: PASS, exit 0.
- [x] **Step 5: Revert check.** In a copy, break one rule at a time and see its play fail: the
  dependency exception, direct and indirect, the conflict stop, the missing-module stop, the
  real-file stop (missing, and too late), bringing the process model back, the `.conf` handling,
  remove-wins with exact names, a file in both the add and the remove list, the configuration
  folder, the preview, the `cgi` rule, the handler's `stopped` condition, the cache refresh.
- [x] **Step 6: Lint and commit** ("Enforce the module, config and site lists").

### Task 3: CI workflow

**Depends on:** Tasks 1 and 2.

**Files:** Create `.github/workflows/ci.yml`.

- [x] **Step 1: Write the workflow.** On `pull_request`, `permissions: contents: read`, both actions
  pinned to the commits in the spec with the version as a trailing comment, and
  `persist-credentials: false` on checkout.
  - Job `lint` on `ubuntu-24.04`: Python 3.13, `pip install -r tests/requirements.txt`, link the
    role into `~/.ansible/roles/michaelrigart.apache`, `ansible-playbook --syntax-check` on both
    playbooks, `ansible-lint`. Both steps keep the command's exit code and also fail on
    `[DEPRECATION WARNING]` in its output.
  - Job `converge` on `ubuntu-24.04`, `fail-fast: false`, with `container:` from a matrix of the two
    images and `options: --init`, so stopped Apache processes are cleaned up: checkout, then
    `tests/converge.sh`.
- [x] **Step 2: Check it locally.** `ansible-lint` passes with the workflow in the tree. Run the
  `lint` job's commands as written in a `python:3.13` container on a fresh clone. Expected: exit 0.
- [x] **Step 3: Commit** ("Run lint, syntax check and the role in CI").

### Task 4: README and acceptance

**Depends on:** Tasks 1 to 3.

**Files:** Modify `README.md`, and the spec and this plan for their status.

- [x] **Step 1: Rewrite the README** with: supported systems and Ansible version; every variable in
  `defaults/main.yml`, with `apache_repository` shown by the Debian backports example the tests use;
  how the enable, add and remove lists work; an "Upgrading" section that holds every item under
  "Behaviour that changes" in the spec, opens with the `--check --tags configuration` preview, and
  warns about an unlisted `php8.3` serving PHP source.
- [x] **Step 2: Check it.** Every key in `defaults/main.yml` appears in the README, and every
  variable the README names exists in the role.
- [x] **Step 3: Accept under systemd.** Run `tests/converge.sh` once on each system in a container
  whose first process is systemd. Expected: exit 0.
- [x] **Step 4: Commit** ("Document the role for current Ansible").

### Task 5: Review, PR and CI

**Depends on:** Tasks 1 to 4.

- [x] **Step 1: Review.** The whole-branch review, its fixes, then the pre-merge review of
  `origin/master...feat/modernize` until it approves.
- [x] **Step 2: Open the PR** with base `master`. Without access, or with Actions switched off, park
  that step as the mandate says.
- [x] **Step 3: Verify CI on GitHub.** The `lint` job and both `converge` jobs are green on the PR's
  head. A failure is fixed in the workflow or the test script, and reviewed again.
- [x] **Step 4: Close the records.** Set the spec and this plan to `Implemented` with the PR
  reference, get that commit reviewed, and check that CI is green on it too.
