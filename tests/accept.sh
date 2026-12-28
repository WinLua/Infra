#!/bin/sh
# Run only against a test account with Ubuntu prerequisites already installed.
set -eu
alias_name=${1:?supply the OpenSSH test alias}
lua infra.lua doctor
lua infra.lua plan "$alias_name"
lua infra.lua bootstrap "$alias_name"
lua infra.lua status "$alias_name"
lua infra.lua bootstrap "$alias_name" | grep -F 'Reusing verified runtime'
lua infra.lua run "$alias_name" tests/remote.lua
code=0
lua infra.lua run "$alias_name" tests/exit.lua || code=$?
test "$code" = 37
echo "Deployment and exit propagation passed"
