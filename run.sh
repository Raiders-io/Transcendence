#!/usr/bin/env bash
# Standalone replacement for deployment/Makefile: launches the main stack
# (deployment/srcs/compose.yml) and every service (ObjectStorage, Backend-Lesson,
# exam, Backend-User-Service, Backend_Auth-Service, Backend-Messaging-Service).
#
# Usage:
#   ./run.sh <env|env-force|up|down|down-v|services|list|help>   whole project
#   ./run.sh <service> [make targets...]                    one service
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEPLOY_DIR="$SCRIPT_DIR/deployment"
COMPOSE_FILE="srcs/compose.yml"
ENV_FILE="srcs/.env"
PROJECT="srcs"

# Colors for status lines (bold magenta / bold red / reset), like the Makefiles
INFO=$'\033[1;35m'
ERR=$'\033[1;31m'
RESET=$'\033[0m'

# Per-service Makefile targets for each lifecycle command, mirroring the
# per-service Makefiles. A missing entry means the service's Makefile has no
# such target.
SERVICE_ORDER=(ObjectStorage Backend_Auth-Service Backend-Messaging-Service Backend-User-Service Backend-Lesson exam)
declare -A SERVICE_ENV_TARGETS=(
  ["ObjectStorage"]="env"
  ["Backend_Auth-Service"]="env"
  ["Backend-Messaging-Service"]="env"
)
declare -A SERVICE_UP_TARGETS=(
  ["ObjectStorage"]="env all"
  ["Backend_Auth-Service"]="env all"
  ["Backend-Messaging-Service"]="env all"
  ["Backend-User-Service"]="all"
  ["Backend-Lesson"]="all"
  ["exam"]="all"
)
declare -A SERVICE_DOWN_TARGETS=(
  ["ObjectStorage"]="down"
  ["Backend_Auth-Service"]="down"
  ["Backend-Messaging-Service"]="down"
  ["Backend-User-Service"]="down"
  ["Backend-Lesson"]="down"
  ["exam"]="down"
)
declare -A SERVICE_LIST_TARGETS=(
  ["ObjectStorage"]="list"
  ["Backend_Auth-Service"]="list"
  ["Backend-Messaging-Service"]="list"
  ["Backend-User-Service"]="list"
  ["Backend-Lesson"]="list"
  ["exam"]="list"
)
declare -A SERVICE_DOWN_V_TARGETS=(
  ["ObjectStorage"]="down-v"
  ["Backend_Auth-Service"]="down-v"
  ["Backend-Messaging-Service"]="down-v"
  ["Backend-User-Service"]="down"
  ["Backend-Lesson"]="down-v"
  ["exam"]="down"
)

usage() {
  cat <<EOF
Usage:
  ./run.sh <command>                command applies to the stack AND every service
  ./run.sh <service> [make targets...]   one service, targets passed to make -C

Global commands:
  env        Generate the .env files (skipped when they already exist)
  env-force  Regenerate the .env files, overwriting the existing ones
  network    Create the docker networks (public, api, monitoring) if missing
  up         Create the docker networks, start the main stack and every service
  down       Stop and remove the containers of the stack and every service
  down-v     Same as down, and remove the volumes where supported (data loss)
  services   Start every service without the main stack
  list       Print each service name and run its 'make list' target
  help       Show this help

Per-service commands (passed straight to 'make -C <service>'):
  ./run.sh <service> <make targets...>   any target of the service Makefile
  ./run.sh <service>                     default: start the service (up targets)

Services:
  ${SERVICE_ORDER[*]}
EOF
}

compose() {
  (cd "$DEPLOY_DIR" && docker compose -f "$COMPOSE_FILE" -p "$PROJECT" "$@")
}

create_networks() {
  docker network inspect public-network >/dev/null 2>&1 || docker network create public-network
  docker network inspect api-network >/dev/null 2>&1 || docker network create --internal api-network
  docker network inspect monitoring-network >/dev/null 2>&1 || docker network create --internal monitoring-network
}

print_url() {
  echo
  printf '%bURL : https://%s:4443/%b\n' "$INFO" "$(hostname)" "$RESET"
  echo
}

deploy_env_exists() {
  [[ -f "$DEPLOY_DIR/$ENV_FILE" ]]
}

deploy_env() {
  if deploy_env_exists; then
    printf '%b%s already exists; use env-force to regenerate it.%b\n' \
      "$INFO" "$ENV_FILE" "$RESET"
  else
    (cd "$DEPLOY_DIR" && bash ./setup_env.sh)
  fi
}

deploy_env_force() {
  (cd "$DEPLOY_DIR" && printf 'y\n' | bash ./setup_env.sh)
}

service_make() {
  local service="$1"
  shift
  if [[ ! -f "$SCRIPT_DIR/$service/Makefile" ]]; then
    printf '%bError: %s/Makefile not found.%b\n' "$ERR" "$service" "$RESET" >&2
    exit 1
  fi
  printf '%b==> %s: make %s%b\n' "$INFO" "$service" "$*" "$RESET"
  make -C "$SCRIPT_DIR/$service" --no-print-directory "$@"
}

cmd_env() {
  deploy_env
  for service in "${SERVICE_ORDER[@]}"; do
    if [[ -n "${SERVICE_ENV_TARGETS[$service]:-}" ]]; then
      service_make "$service" "${SERVICE_ENV_TARGETS[$service]}"
    fi
  done
}

cmd_env_force() {
  deploy_env_force
  for service in "${SERVICE_ORDER[@]}"; do
    if [[ -n "${SERVICE_ENV_TARGETS[$service]:-}" ]]; then
      service_make "$service" "${SERVICE_ENV_TARGETS[$service]}"
    fi
  done
}

cmd_up() {
  deploy_env
  create_networks
  compose up -d --remove-orphans
  for service in "${SERVICE_ORDER[@]}"; do
    # shellcheck disable=SC2086
    service_make "$service" ${SERVICE_UP_TARGETS[$service]}
  done
  print_url
}

cmd_services() {
  create_networks
  for service in "${SERVICE_ORDER[@]}"; do
    # shellcheck disable=SC2086
    service_make "$service" ${SERVICE_UP_TARGETS[$service]}
  done
}

cmd_down() {
  compose down --remove-orphans
  for service in "${SERVICE_ORDER[@]}"; do
    # shellcheck disable=SC2086
    service_make "$service" down
  done
}

cmd_down_v() {
  compose down -v --remove-orphans
  for service in "${SERVICE_ORDER[@]}"; do
    # shellcheck disable=SC2086
    service_make "$service" ${SERVICE_DOWN_V_TARGETS[$service]}
  done
}

cmd_list() {
  local service
  for service in "${SERVICE_ORDER[@]}"; do
    printf '%b%s%b\n' "$INFO" "$service" "$RESET"
    if [[ ! -f "$SCRIPT_DIR/$service/Makefile" ]]; then
      printf '%s (no Makefile)\n' "$service"
      continue
    fi
    if [[ -n "${SERVICE_LIST_TARGETS[$service]:-}" ]]; then
      # shellcheck disable=SC2086
      service_make "$service" ${SERVICE_LIST_TARGETS[$service]}
    fi
    echo ''
  done
}

start_single_service() {
  local service="$1"
  shift
  if (($# == 0)); then
    create_networks
    # shellcheck disable=SC2086
    service_make "$service" ${SERVICE_UP_TARGETS[$service]}
  else
    service_make "$service" "$@"
  fi
}

main() {
  local cmd="${1:-help}"

  case "$cmd" in
  env) cmd_env ;;
  env-force) cmd_env_force ;;
  network) create_networks ;;
  up) cmd_up ;;
  down) cmd_down ;;
  down-v) cmd_down_v ;;
  services) cmd_services ;;
  list) cmd_list ;;
  help | -h | --help) usage ;;
  *)
    for service in "${SERVICE_ORDER[@]}"; do
      if [[ "$cmd" == "$service" ]]; then
        start_single_service "$service" "${@:2}"
        return
      fi
    done
    printf '%bUnknown command: %s%s\n' "$ERR" "$cmd" "$RESET" >&2
    usage
    exit 1
    ;;
  esac
}

main "$@"
