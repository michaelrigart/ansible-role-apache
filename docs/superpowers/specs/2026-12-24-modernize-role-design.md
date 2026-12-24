# Modernize ansible-role-apache

**Status:** Implemented — <https://github.com/michaelrigart/ansible-role-apache/pull/1>
**Sign-off:** Michaël Rigart, 2026-12-24: "I follow your recommendations"
**Size:** about 400 lines of non-test code, added plus deleted. It rests on a working draft of the
tasks (about 190 lines replacing 130) and one workflow of about 70. README, tests and records are
not counted.

## Summary

The role stops parsing on ansible-core 2.21, and its defaults fail on Ubuntu 24.04 and
Debian 13. This change makes it work there and adds CI that proves it.

- **Done when:** it converges on Ubuntu 24.04 and Debian 13 and a second run changes nothing;
  syntax check and ansible-lint pass without deprecation warnings; CI runs all of that on every PR.
- **Your choices, as agreed on 2026-12-24:** the `apache_enable_*` lists really switch off what is
  not in them; `apache_repository` replaces `apache_ppa_repo`; CI also runs the role in containers;
  the four CI dependencies.
- **What users notice:** the changes under "Behaviour that changes", all listed in the README.

## Mandate

- **Goal.** Bring the role up to date with ansible-core 2.21 on Ubuntu 24.04 and Debian 13, keeping
  its variables and behaviour unless the OS, Ansible or a choice above changes them.
- **Done when.**
  1. `tests/converge.sh` passes in a fresh `ubuntu:24.04` and a fresh `debian:13` container: the
     default run, a second run with `changed=0`, and every scenario under "Tests".
  2. The default run and the second run also pass once on each OS with systemd as the init system.
  3. `ansible-playbook --syntax-check` and `ansible-lint` exit 0, and no run prints
     `[DEPRECATION WARNING]`.
  4. A GitHub Actions workflow runs 1 and 3 on every pull request and is green on this one.
  5. The README describes every variable and every change in behaviour.
- **May touch.** This repository only: `.github/`, `.gitignore`, `README.md`, `defaults/`,
  `handlers/`, `meta/`, `tasks/`, `tests/`, `vars/`, `docs/superpowers/`. Not `master`, not Ansible
  Galaxy, no other role.
- **Increments.** One.
- **Dependencies.** For CI only; the role itself needs no collection. Each was looked up at its
  registry on 2026-12-24 and is the intended one.
  - ansible-core 2.21.3, <https://pypi.org/project/ansible-core/2.21.3/> (2026-08-10)
  - ansible-lint 26.11.1, <https://pypi.org/project/ansible-lint/26.11.1/> (2026-11-25)
  - actions/checkout v7.0.1, <https://github.com/actions/checkout/releases/tag/v7.0.1> (2026-07-20),
    pinned to `3d3c42e5aac5ba805825da76410c181273ba90b1`
  - actions/setup-python v7.1.0, <https://github.com/actions/setup-python/releases/tag/v7.1.0>
    (2026-10-22), pinned to `6d4fd22b20465ccc0f7354476588e8df7c9ca0e0`
  - The Docker official images `ubuntu:24.04` and `debian:13`, by tag, as the test systems.
- **Pre-authorised actions.** None.
- **Decisions I expect to make without you.**
  1. A lint rule objects to a public name (`apache2_service_state`, `apache_restart`): keep the
     name and silence the rule on that line only.
  2. systemd behaves differently from the containers: fix the role, and name it in the README if
     users notice.
  3. A test exposes an old bug not listed here: fix it if it breaks "Done when", else report it.
  4. CI fails on GitHub but passes locally: change only the workflow or the test script.
  5. The token cannot open the PR, or Actions is switched off: park that step for you and finish the
     rest.

## What is wrong today

Checked on 2026-12-24 with ansible-core 2.21.3 and Apache in fresh containers of both systems.

- `include:` no longer exists, so the role does not parse. `always_run`, `state: installed` and
  `apt_repository` are gone or deprecated (`apt_repository` is removed in core 2.25).
- Both systems enable `mpm_event`. `a2enmod mpm_prefork`, a role default, then exits 1: "cannot
  proceed due to conflicts".
- The three tasks that switch off unlisted items loop over an unquoted expression, which current
  Ansible takes as one literal string, so they do nothing. The one for sites also strips `.conf`
  and then looks for a file without it, so it could never match.
- With those tasks working, `a2dismod -f socache_shmcb` also switches off `ssl`, which depends on
  it. A list with `ssl` but not `socache_shmcb` would lose HTTPS on every run.
- `apache_ppa_repo: ''` still tries to add a repository, though the README says to leave it blank.
- `tests/test.yml` loads `../../ansible-role-apache`, so in any checkout with another folder name
  it tests a different copy of the role.

## Design

**Structure.** `tasks/main.yml` imports `package.yml` and `configuration.yml` with `import_tasks`,
so the tags `package`, `configuration` and `service` keep reaching every task. All modules use
their full names and come from ansible-core.

**Packages.** `apache_repository` is a dictionary, empty by default, with `uris`, `suites`, and
optionally `components` and `signed_by`. When set, `deb822_repository` writes
`/etc/apt/sources.list.d/apache.sources`, installing its own requirement `python3-debian`
(`install_python_debian: true`), and the package cache is refreshed in the same run. A non-empty
`apache_ppa_repo` stops the role before it changes anything, with a message that names
`apache_repository`; blank or unset passes.

**Modules,** in this order:
1. Read what the listed modules depend on, directly or indirectly, from the `# Depends:` lines that
   `a2enmod` itself uses.
2. Collect the process models (`mpm_event`, `mpm_prefork`, `mpm_worker`) that the list names or
   needs. More than one, such as `mpm_event` with `php8.3`, which needs `mpm_prefork`: the role
   fails before it changes any module. None: leave the current one on, because Apache cannot start
   without one.
3. Switch off every other enabled module, except the dependencies from 1 and the process models.
4. With exactly one process model from 2 and another one on: switch the others off and that one on.
   If that fails, switch the others back on and fail (Decisions made without you, 5).
5. Enable the listed modules and those from 1 with `a2enmod`. `cgi` counts as `cgid` when the
   process model that will run is threaded, as in `a2enmod` itself (Decisions made without you, 1).

The tools get `apache_server_root` as `APACHE_CONFDIR` (Decisions made without you, 3).

**Configs and sites.** Copy the files, enable what is listed, switch off what is enabled but not
listed, and delete the files in the remove lists last, so no enabled link is left without its file.
The add and remove lists hold exact file names, as today. The enable lists take a name with or
without `.conf`. A name in both the enable and the remove list counts as removed, so
`apache_remove_sites: [000-default.conf]` works without also changing the default enable list. A
real file where Apache expects a link cannot be switched off by Apache's tools, so the role fails
on it, before it changes any module, config or site, instead of leaving it online silently
(Decisions made without you, 4).

**Check mode.** On a host that already has Apache, `--check --tags configuration` names everything
that would be switched off and changes nothing. The tag skips the package tasks, which cannot run
in check mode without `python3-apt`. The README tells users to do this before the first upgrade.

**Service.** The handler is named `Restart Apache` and listens to `apache_restart`, so other roles
can keep notifying the old name. It does nothing when `apache2_service_state` is `stopped`.

**Metadata.** Platforms are Ubuntu `noble` and Debian `trixie`, `min_ansible_version` is `"2.21"`
(the version tested), and `categories` becomes `galaxy_tags`.

**CI.** `.github/workflows/ci.yml` runs on `pull_request` with read-only permissions. One job runs
the syntax check and ansible-lint. The other runs `tests/converge.sh` in a container per OS. The
same script runs locally, so CI and local results mean the same.

## Behaviour that changes

1. **The lists are enforced.** The first run on an existing host switches off modules, configs and
   sites that are not listed, such as a site enabled by hand. If another package enabled `php8.3`
   and it is not listed, Apache could serve PHP source as plain text; the README warns about it.
2. **A real file in `mods-enabled`, `conf-enabled` or `sites-enabled` that is not listed makes the
   role fail,** before it changes any module, config or site. A preview fails the same way. The
   README says to move it to the matching `-available` folder and list it.
3. Listed modules that need different process models make the role fail.
4. `apache_ppa_repo` is replaced by `apache_repository`.
5. `reqtimeout` joins the default modules. Both systems enable it, and 1 would switch it off.
6. A site or config in a remove list is also switched off, with a restart, even when it is still in
   the enable list. Today that leaves a broken link behind.
7. A config change no longer starts Apache on a host set to `stopped`.
8. The enable lists for configs and sites take names with or without `.conf`.
9. With another `apache_server_root`, modules, configs and sites are switched in that folder, no
   longer in `/etc/apache2` (Decisions made without you, 3).
10. Ubuntu 12.04 to 16.04 and Ansible older than 2.21 are no longer supported.

`mpm_prefork` stays the default process model, because it still exists on both systems and
switching would break hosts that use `mod_php`.

## Approaches

- **Keep Apache's own `a2enmod` family (chosen).** No collection, and the smallest change.
- **`community.general.apache2_module`.** Adds a collection for modules only; configs and sites
  would still need the commands.
- **Keep `ppa:` support through Launchpad and keyserver lookups.** Ubuntu only, and
  `ppa:ondrej/apache2` is frozen: its packages moved to packages.sury.org.
- **Only ever add, never switch off.** No surprise on upgrade, but a site removed from the list
  stays online.
- **Molecule for the tests.** Another dependency for what one script and two playbooks do.

## Tests

`tests/test.yml` applies the role with its defaults. `tests/scenarios.yml` holds one play per case:

1. Default run: HTTP answers 200; `mpm_prefork` and `reqtimeout` are on and `mpm_event` is off.
2. A site, a config and a module enabled by hand are switched off. Before that,
   `--check --tags configuration` names all three and leaves them on.
3. `ssl` listed without `socache_shmcb`, on a host where `ssl` is already on and `socache_shmcb` is
   not, plus a module with an indirect dependency that is not listed: all of them are on, and a
   second run changes nothing. The host starts with `mpm_event` on beside the listed `mpm_prefork`:
   only `mpm_prefork` stays on.
4. A module list without a process model keeps the current one, also when its `.conf` is a tuned
   real file; a listed module that needs `mpm_prefork` switches to it.
5. A list that needs two process models fails, and the enabled modules are the same as before.
6. Names with and without `.conf` give the same result, without changes on a second run.
7. An enabled site in the remove list, still in the enable list, with nothing else to change: file
   and link are gone, Apache restarts and answers, and a second run changes nothing. The same, on
   its own, for a config.
8. An unlisted real file makes the preview and the run fail, while the lists would add and remove
   modules, configs and sites. After both, the Apache folder holds the same files and links. The
   file is in turn the `.conf` of the process model that is on, that of a module without a `.conf`
   of its own, a config and a site.
9. `apache_ppa_repo` set: the role fails with the message. Blank: it passes.
10. `apache_repository` set (Debian: `trixie-backports`), without `python3-debian` installed
    beforehand: the source is written and its packages are available in the same run.
11. Service set to `stopped` with a config change: Apache stays stopped.
12. `cgi` listed: exactly one of `cgi` and `cgid` is on, and a second run changes nothing. It is
    `cgid` with `mpm_event` and `mpm_worker` listed, and with no model listed while one of them is
    on. It is `cgi` with `mpm_prefork` listed, and when another listed module needs `mpm_prefork`
    while `mpm_event` is on.
13. The same site on in `/etc/apache2` and in a second folder, with `apache_server_root` set to the
    second and the site not listed: it goes off in the second folder only.
14. Three separate runs, each starting with `mpm_prefork` on and `mpm_event` listed: one with a
    leftover real `mpm_event.conf` and one with a leftover real `mpm_event.load`, which `a2enmod`
    refuses; one with an unlisted module linked from another folder, which `a2dismod` refuses. Each
    fails with that tool's own error, and Apache loads `mpm_prefork` and no other model afterwards.

## Risks

- **An upgrade switches off something still in use.** Caught by the README's upgrade section and by
  `--check`, which lists it beforehand.
- **Debian changes the `# Depends:` lines or the tools' messages.** Scenarios 3 and 8 fail in CI.
- **CI containers have no systemd.** Covered once per OS by hand before the PR (Done when 2).

## Decisions made without you

1. **`cgi` with a threaded process model.** With `mpm_event` or `mpm_worker` on, `a2enmod cgi`
   enables `cgid` instead. `cgid` is then not in the list, so the role would switch it off again on
   every run and CGI scripts would stop working, without an error.
   - Options: fail with a message to list `cgid`; or treat `cgi` as `cgid` when the process model
     that will run is threaded.
   - Taken: treat it as `cgid`. Hosts that list `cgi` get `cgid` today and keep it, and failing
     would break their upgrade for a name Apache's own tool accepts. The role settles it before it
     enables anything, from the one model that step 2 of the design finds (listed, or needed by a
     listed module) and, only when that finds none, the current one. It cannot leave this to
     `a2enmod`, which looks at the model that is on at that moment: while the role switches there is
     none.
   - To reverse: remove the `cgi` rule from `vars/main.yml`, its scenario and its README line.
2. **`role_name` and `namespace` in `meta/main.yml`.** Without them ansible-lint derives the role's
   name from the checkout folder and fails in a folder with another name.
   - Options: skip that lint rule, or state the names.
   - Taken: state them, as `apache` and `michaelrigart`; the rule accepts lower case only. The
     README's example, `MichaelRigart.apache` until now, takes the same name and says to use the one
     the role is installed under.
   - This departs from decision 1 in the mandate, which keeps a public name and silences the rule.
     Silencing it would leave the name to the folder. It was built (7416459) before it was recorded.
   - To reverse: remove both lines and skip the rule `role-name`.
3. **Another `apache_server_root`.** Apache's tools work on `/etc/apache2` unless `APACHE_CONFDIR`
   names another folder, and the role never set it. It looked in one folder and switched things in
   the other. With the lists enforced, an unlisted site in the second folder would switch off the
   site of that name in `/etc/apache2`.
   - Options: set `APACHE_CONFDIR`; or leave the variable half working and report it.
   - Taken: set it, for all tasks that call the tools, because this change is what makes the old
     mistake take a site offline.
   - Decision 3 in the mandate only reports an old bug that does not break "Done when". This one was
     harmless until the lists were enforced, so leaving it would make this change cause an outage.
   - To reverse: remove `environment` from `tasks/main.yml`, scenario 13 and the README line.
4. **When the role fails on a real file.** Apache's tools remove the link of a module and only then
   stop at a real `.conf` beside it. With `mpm_event` on and a tuned, real `mpm_event.conf`, a run
   with the defaults would end with no process model on, and Apache could not start again. For a
   module that has no `.conf` of its own, the tools ignore a real one and report success.
   - Options: look for the tools' message after each step; or look for real files first.
   - Taken: look first, for modules, configs and sites together, and change none of them when one is
     found. The preview then fails too.
   - To reverse: remove the check and its scenario, and test each tool's output instead.
5. **A failed run keeps a process model on.** The up-front check cannot see everything that Apache's
   tools refuse. `a2enmod` does not accept a leftover real file of the model it switches to, and
   `a2dismod` fails on a module linked from another folder. A run that stops there with the old
   model already off leaves a host where Apache cannot start again.
   - Options: check for each known cause up front; or change the model after every other module is
     off, and bring the old one back when the change fails.
   - Taken: the second. It holds for causes nobody listed, and the rule is in one place. Off, on and
     back are one command on the host, which keeps the gap to a fraction of a second.
   - The limit, accepted: when the host goes down or the connection drops in that gap, no model may
     be on. Apache keeps running until its next restart, and the next run switches the model on.
     Detaching the command from the connection would cost more than this is worth.
   - To reverse: split the task "Change the process model" over the steps around it.
