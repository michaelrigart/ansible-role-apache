#!/usr/bin/env bash
set -euo pipefail

tests=$(cd "$(dirname "$0")" && pwd)
work=$(mktemp -d)
export DEBIAN_FRONTEND=noninteractive
export ANSIBLE_ROLES_PATH="$work/roles"

mkdir "$ANSIBLE_ROLES_PATH"
ln -s "$(dirname "$tests")" "$ANSIBLE_ROLES_PATH/michaelrigart.apache"

apt-get update -qq
apt-get install -y -qq python3-venv >/dev/null
python3 -m venv "$work/venv"
"$work/venv/bin/pip" install --quiet --constraint "$tests/requirements.txt" ansible-core

play() {
  "$work/venv/bin/ansible-playbook" --inventory "$tests/inventory" "$tests/$1" 2>&1 | tee "$work/log"
  if grep -F '[DEPRECATION WARNING]' "$work/log"; then
    return 1
  fi
}

play test.yml
play test.yml
grep -E 'changed=0 .*failed=0' "$work/log"
play scenarios.yml
