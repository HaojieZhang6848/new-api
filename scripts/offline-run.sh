#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
COMPOSE_FILE="${COMPOSE_FILE:-$SCRIPT_DIR/docker-compose.yml}"
IMAGES_DIR="${IMAGES_DIR:-$SCRIPT_DIR/images}"

if docker compose version >/dev/null 2>&1; then
  COMPOSE_BIN=(docker compose)
elif command -v docker-compose >/dev/null 2>&1; then
  COMPOSE_BIN=(docker-compose)
else
  echo "docker compose or docker-compose is required" >&2
  exit 1
fi

load_images() {
  shopt -s nullglob
  local image_archives=("$IMAGES_DIR"/*.tar)
  shopt -u nullglob

  if [[ ${#image_archives[@]} -eq 0 ]]; then
    echo "no image archives found in $IMAGES_DIR" >&2
    exit 1
  fi

  echo "Loading saved images..."
  for archive_path in "${image_archives[@]}"; do
    echo "  load ${archive_path#$SCRIPT_DIR/}"
    docker load -i "$archive_path"
  done
}

usage() {
  cat <<EOF
Usage: $(basename "$0") <command> [args]

Commands:
  load               Load all Docker image archives from $IMAGES_DIR
  up [args...]       Load images and run docker compose up (defaults to -d)
  down [args...]     Run docker compose down
  restart [args...]   Run down followed by up
  ps [args...]       Run docker compose ps
  logs [args...]     Run docker compose logs
EOF
}

subcommand="${1:-up}"
if [[ $# -gt 0 ]]; then
  shift
fi

case "$subcommand" in
  load)
    load_images
    ;;
  up)
    load_images
    if [[ $# -eq 0 ]]; then
      set -- -d
    fi
    "${COMPOSE_BIN[@]}" -f "$COMPOSE_FILE" up "$@"
    ;;
  down)
    "${COMPOSE_BIN[@]}" -f "$COMPOSE_FILE" down "$@"
    ;;
  restart)
    "${COMPOSE_BIN[@]}" -f "$COMPOSE_FILE" down "$@"
    load_images
    "${COMPOSE_BIN[@]}" -f "$COMPOSE_FILE" up -d
    ;;
  ps)
    "${COMPOSE_BIN[@]}" -f "$COMPOSE_FILE" ps "$@"
    ;;
  logs)
    "${COMPOSE_BIN[@]}" -f "$COMPOSE_FILE" logs "$@"
    ;;
  help|-h|--help)
    usage
    ;;
  *)
    echo "unknown command: $subcommand" >&2
    usage
    exit 1
    ;;
esac
