#!/usr/bin/env bash
set -euo pipefail

platform="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
launcher="${1:-$platform/fluent.sh}"
fixture="$(mktemp -d)"
trap 'rm -rf -- "$fixture"' EXIT
mkdir -p "$fixture/bin" "$fixture/api checkout"
export API_CONTEXT="$fixture/api checkout"
export PATH="$fixture/bin:$PATH"
unset LICENSE_REVIEWER_NETWORK

cat > "$API_CONTEXT/license-reviewer.sh" <<'EOF'
#!/usr/bin/env bash
for arg; do printf '%s\n' "$arg"; done
EOF
cat > "$fixture/bin/docker" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  'compose ps --quiet --status running db') printf '%s\n' "$FIXTURE_DATABASE" ;;
  'network inspect --format {{.Driver}} -- renamed_platform_default')
    printf '%s\n' "${FIXTURE_NETWORK_TYPE%% *}"
    ;;
  'network inspect --format {{.Driver}} {{.Internal}} -- renamed_platform_default')
    printf '%s\n' "$FIXTURE_NETWORK_TYPE"
    ;;
  'version --format {{.Server.Version}}') printf '%s\n' "$FIXTURE_ENGINE" ;;
  'inspect --format '*fixture-db) printf '%s\n' renamed_platform_default ;;
  *) echo "Unexpected Docker arguments: $*" >&2; exit 1 ;;
esac
EOF
chmod +x "$API_CONTEXT/license-reviewer.sh" "$fixture/bin/docker"

export FIXTURE_DATABASE=fixture-db FIXTURE_NETWORK_TYPE='bridge false' FIXTURE_ENGINE=29.1.3

expect_args() {
  local description="$1" expected="$2" actual
  shift 2
  actual="$(bash "$launcher" license-reviewer "$@")"
  if [[ "$actual" != "$expected" ]]; then
    printf 'FAIL %s\nExpected:\n%s\nActual:\n%s\n' "$description" "$expected" "$actual" >&2
    exit 1
  fi
  printf 'PASS %s\n' "$description"
}

expect_args 'infer Docker and the running database network' \
  $'--runtime=docker\n--network=renamed_platform_default'
expect_args 'classifier flags after -- do not override discovery' \
  $'--runtime=docker\n--network=renamed_platform_default\n--\n--runtime=podman' -- --runtime=podman
expect_args 'classifier help after -- does not display Platform launcher help' \
  $'--runtime=docker\n--network=renamed_platform_default\n--\n--help' -- --help
expect_args 'explicit Docker can use the inferred network' \
  $'--network=renamed_platform_default\n--runtime\ndocker' --runtime docker
expect_args 'an explicit network preserves the standalone runtime choice' \
  $'--network\npodman-network' --network podman-network
LICENSE_REVIEWER_NETWORK=podman-network expect_args 'an environment network preserves the runtime choice' ''
expect_args 'explicit Podman is passed through' '--runtime=podman' --runtime=podman
expect_args 'explicit auto is passed through' '--runtime=auto' --runtime=auto

FIXTURE_ENGINE=27.5.1 expect_args 'an older Docker Engine leaves web runtime selection to the reviewer' ''
FIXTURE_ENGINE=27.5.1 expect_args 'an older Docker Engine can be inferred for CLI' \
  $'--runtime=docker\n--network=renamed_platform_default\n--ui\ncli' --ui cli
FIXTURE_NETWORK_TYPE='bridge true' expect_args 'an internal bridge leaves runtime and network unchanged' ''
FIXTURE_NETWORK_TYPE='macvlan false' expect_args 'an unsupported network leaves runtime and network unchanged' ''
FIXTURE_DATABASE='' expect_args 'a stopped database leaves runtime and network unchanged' ''

help_output="$(bash "$launcher" license-reviewer --help)"
[[ "$help_output" == *'db'*'service hostname'*'DATABASE_URL takes precedence'*$'\n--help' ]]
printf '%s\n' 'PASS Platform help explains the Compose database URL and forwards --help'

source "$platform/completions/fluent.bash"
COMP_WORDS=(./fluent.sh license-r)
COMP_CWORD=1
_fluent_complete
[[ "${COMPREPLY[*]}" == license-reviewer ]]
printf '%s\n' 'PASS Bash completion suggests license-reviewer'
