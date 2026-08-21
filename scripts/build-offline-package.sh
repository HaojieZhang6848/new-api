#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
COMPOSE_FILE="${COMPOSE_FILE:-$ROOT_DIR/docker-compose.yml}"
OUTPUT_ROOT="${OUTPUT_ROOT:-$ROOT_DIR/dist}"
VERSION_FILE="${VERSION_FILE:-$ROOT_DIR/VERSION}"

if [[ ! -f "$COMPOSE_FILE" ]]; then
  echo "compose file not found: $COMPOSE_FILE" >&2
  exit 1
fi

if [[ -f "$VERSION_FILE" ]]; then
  VERSION="$(tr -d '[:space:]' < "$VERSION_FILE")"
else
  VERSION="dev"
fi

if [[ -z "$VERSION" ]]; then
  VERSION="dev"
fi

TIMESTAMP="$(date +%Y%m%d-%H%M%S)"
PACKAGE_NAME="new-api-offline-${VERSION}-${TIMESTAMP}"
STAGING_DIR="$(mktemp -d)"
PACKAGE_DIR="$STAGING_DIR/$PACKAGE_NAME"
INSTALL_DIR="$PACKAGE_DIR/install"
SOURCE_DIR="$PACKAGE_DIR/source"
IMAGES_DIR="$INSTALL_DIR/images"
SOURCE_ARCHIVE="$SOURCE_DIR/new-api-source.tar.gz"
FINAL_ARCHIVE="$OUTPUT_ROOT/${PACKAGE_NAME}.tar.gz"

cleanup() {
  rm -rf "$STAGING_DIR"
}
trap cleanup EXIT

compose_cmd() {
  if docker compose version >/dev/null 2>&1; then
    printf '%s\n' "docker compose"
    return 0
  fi

  if command -v docker-compose >/dev/null 2>&1; then
    printf '%s\n' "docker-compose"
    return 0
  fi

  echo "docker compose or docker-compose is required" >&2
  exit 1
}

COMPOSE_BIN="$(compose_cmd)"

mkdir -p "$IMAGES_DIR" "$SOURCE_DIR" "$OUTPUT_ROOT"

echo "Resolving images from compose file..."
mapfile -t IMAGES < <(
  $COMPOSE_BIN -f "$COMPOSE_FILE" config --images | awk 'NF' | sort -u
)

if [[ ${#IMAGES[@]} -eq 0 ]]; then
  echo "no images found in compose file: $COMPOSE_FILE" >&2
  exit 1
fi

image_to_filename() {
  local image_name="$1"
  printf '%s\n' "$image_name" | tr '/:@' '___'
}

echo "Pulling and saving images..."
for image_name in "${IMAGES[@]}"; do
  echo "  pull $image_name"
  docker pull "$image_name"

  image_file="$IMAGES_DIR/$(image_to_filename "$image_name").tar"
  echo "  save $image_name -> ${image_file#$PACKAGE_DIR/}"
  docker save -o "$image_file" "$image_name"
done

echo "Creating source archive..."
if git -C "$ROOT_DIR" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  git -C "$ROOT_DIR" ls-files -z --cached --others --exclude-standard | \
    tar -C "$ROOT_DIR" --null -czf "$SOURCE_ARCHIVE" --files-from -
else
  tar -czf "$SOURCE_ARCHIVE" -C "$ROOT_DIR" .
fi

cp "$ROOT_DIR/docker-compose.yml" "$INSTALL_DIR/docker-compose.yml"
cp "$ROOT_DIR/scripts/offline-run.sh" "$INSTALL_DIR/run.sh"
chmod +x "$INSTALL_DIR/run.sh"

cat > "$INSTALL_DIR/README.md" <<'EOF'
# New API Offline Package

This directory contains the runtime package for the offline deployment of New API.

## Contents

- `docker-compose.yml` for runtime orchestration
- `images/` with all required Docker image archives
- `run.sh` to load images and manage the stack
- `new-api-source.tar.gz` in the `source/` directory

## Usage

```bash
cd install
./run.sh load
./run.sh up
./run.sh down
```

If you need foreground startup or extra compose flags, pass them after the subcommand, for example:

```bash
./run.sh up --build
./run.sh down --volumes
```
EOF

echo "Packaging final archive..."
tar -czf "$FINAL_ARCHIVE" -C "$STAGING_DIR" "$PACKAGE_NAME"

echo "Offline package created: $FINAL_ARCHIVE"
echo "Package layout:"
echo "  $PACKAGE_NAME/"
echo "    install/"
echo "    source/"
