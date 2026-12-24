Ansible Apache Role
===================

An Ansible role for installing and configuring the Apache web server.

Requirements
------------

- Ubuntu 24.04 or Debian 13 on the host
- ansible-core 2.21 or newer; no extra collections

Coming from an older version of this role? Read [Upgrading](#upgrading) first.

Role Variables
--------------

| Variable | Default | Meaning |
|---|---|---|
| `apache_repository` | `{}` | An extra package repository to install Apache from, see below |
| `apache_packages` | `[apache2]` | Packages to install |
| `apache_server_root` | `/etc/apache2` | Folder that holds the Apache configuration |
| `apache_enable_mods` | the modules Ubuntu and Debian enable, with `mpm_prefork` instead of `mpm_event` | Modules that are on |
| `apache_add_confs` | `[]` | Config files to copy from your `files` folder |
| `apache_remove_confs` | `[]` | Config files to switch off and delete |
| `apache_enable_confs` | the configs Ubuntu and Debian enable | Configs that are on |
| `apache_add_sites` | `[]` | Site files to copy from your `files` folder |
| `apache_remove_sites` | `[]` | Site files to switch off and delete |
| `apache_enable_sites` | `[000-default.conf]` | Sites that are on |
| `apache2_service_state` | `started` | `started` or `stopped` |
| `apache2_service_enabled` | `true` | Whether Apache starts at boot |

The full default lists are in `defaults/main.yml`.

### Modules, configs and sites

The three `apache_enable_*` lists are complete: **whatever is not in them is switched off.**

- Modules that a listed module depends on are on too. Listing `ssl` is enough to have
  `socache_shmcb`.
- List at most one process model (`mpm_event`, `mpm_prefork` or `mpm_worker`). If you list none, the
  current one stays. The role fails, without changing a module, when the listed modules need
  different ones. If Apache's tools cannot switch to the listed one, the previous one comes back and
  the role fails.
- `cgi` stands for `cgid` when the process model is `mpm_event` or `mpm_worker`, as in Apache's own
  tools.
- Configs and sites can be listed with or without `.conf`. The add and remove lists take exact file
  names.
- A config or site that is in both the enable and the remove list is removed.
- Apache's own tools only switch off links. If an unlisted entry in `mods-enabled`, `conf-enabled`
  or `sites-enabled` is a real file, the role fails before it changes any module, config or site,
  and so does a run with `--check`.

### Extra package repository

`apache_repository` takes `uris` and `suites`, and optionally `components` and `signed_by` (the path
or URL of the signing key). For example, the backports of Debian 13:

```yaml
apache_repository:
  uris: http://deb.debian.org/debian
  suites: trixie-backports
  components: main
  signed_by: /usr/share/keyrings/debian-archive-keyring.gpg
```

The repository is written to `/etc/apt/sources.list.d/apache.sources`. Making the variable empty
again does not remove that file.

Example Playbook
----------------

```yaml
- hosts: servers
  roles:
    - role: michaelrigart.apache # the name you installed the role under
      become: true
```

Tags: `package`, `configuration` and `service` each run one part of the role. To restart Apache from
another role or task, notify `apache_restart`.

Upgrading
---------

The enable lists are now enforced, so the first run can switch off things that were on before. See
what it would do on a host that already has Apache, without changing anything:

```
ansible-playbook playbook.yml --check --tags configuration
```

**Start from the full default list of modules and add yours to it.** A short list such as
`[rewrite, ssl]` used to add to the modules that were on. It now switches off the rest, including
`authz_core`, and Apache cannot start with its standard configuration without that one.

**If you use `mod_php`, list its module, such as `php8.3`, in `apache_enable_mods` before you run the
role.** Otherwise it is switched off, and Apache can then send your PHP source to visitors as plain
text.

If a run fails, fix the cause and run the role again, and then restart Apache: what the failed run
changed is not active yet.

What changed:

1. Modules, configs and sites that are not listed are switched off, including those switched on by
   hand or by another package. Older versions said so too, but did not do it.
2. An unlisted real file in `mods-enabled`, `conf-enabled` or `sites-enabled` makes the role fail,
   and so does an unlisted link to a file elsewhere, when the matching `-available` folder has no
   file of that name. Move the file to that `-available` folder and list it, or delete it. A `.conf`
   in `mods-enabled` that belongs to no module goes to `conf-available`. One exception: Apache's
   tools do not see a linked `.conf` in `mods-enabled` when its module has none of its own. Remove
   such a link by hand.
3. Listed modules that need different process models make the role fail.
4. `apache_ppa_repo` is gone, and setting it makes the role fail. Use `apache_repository`. The
   packages of `ppa:ondrej/apache2` have moved to <https://packages.sury.org/apache2/>.
5. `reqtimeout` is a default module, as it is on Ubuntu and Debian.
6. A site or config in a remove list is also switched off, and Apache restarts, even when it is still
   in the enable list.
7. A config change no longer starts Apache when `apache2_service_state` is `stopped`.
8. The enable lists for configs and sites take names with or without `.conf`.
9. With another `apache_server_root`, modules, configs and sites are switched on and off in that
   folder. Older versions looked there but switched them in `/etc/apache2`.
10. Ubuntu 12.04 to 16.04 and ansible-core older than 2.21 are no longer supported.

License
-------

GPLv3

Author Information
------------------

Michaël Rigart <michael@netronix.be>
