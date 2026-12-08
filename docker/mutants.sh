#!/usr/bin/env bash
# Runs cargo-mutants inside the iRODS build image (see mutants.yml).
# Args come from mutants-args.env in the workspace, written by the
# workflow, since build-irods-client-action passes no env through.
set -euo pipefail

# shellcheck source=/dev/null
source mutants-args.env   # SHARD, SHARDS, TESTS (lib|all), FILE

curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs \
  | sh -s -- -y --default-toolchain stable --no-modify-path
export PATH="$HOME/.cargo/bin:$PATH"
cargo install --locked cargo-mutants

# Same client env as docker/build.sh (MD5 pin: #25).
export HOME="${HOME:-/root}"
mkdir -p "$HOME/.irods"
cat > "$HOME/.irods/irods_environment.json" << 'JSON'
{
  "irods_host": "irods-server",
  "irods_port": 1247,
  "irods_user_name": "irods",
  "irods_zone_name": "testZone",
  "irods_home": "/testZone/home/irods",
  "irods_default_resource": "replResc",
  "irods_default_hash_scheme": "MD5"
}
JSON
nc -z -v irods-server 1247
echo "irods" | script -q -c "iinit" /dev/null

args=(--in-place --no-shuffle --shard "${SHARD}/${SHARDS}")
[[ -n "${FILE}" ]] && args+=(--file "${FILE}")
if [[ "${TESTS}" == "lib" ]]; then
  # Unit tests only: binaries aren't exercised, so don't mutate them.
  args+=(--exclude 'src/bin/**' -- --lib)
fi

# Exit codes: 0 all caught, 2 missed mutants, 3 timeouts — all are
# results, not failures. Anything else (e.g. 4, baseline failed) is.
rc=0
cargo mutants "${args[@]}" || rc=$?
echo "cargo-mutants exit code: ${rc}"
[[ ${rc} -eq 0 || ${rc} -eq 2 || ${rc} -eq 3 ]]
