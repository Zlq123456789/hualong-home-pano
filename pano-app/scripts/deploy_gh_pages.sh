#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
PANO_DIR="$REPO_ROOT/pano-app"
REMOTE_URL="$(git -C "$REPO_ROOT" remote get-url origin)"
SHORT_SHA="$(git -C "$REPO_ROOT" rev-parse --short HEAD)"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

mkdir -p "$TMP_DIR/assets"
cp "$PANO_DIR/index.html" "$PANO_DIR/style.css" "$PANO_DIR/app.js" "$PANO_DIR/scenes.json" "$TMP_DIR/"
cp "$PANO_DIR/assets/floorplan.png" "$TMP_DIR/assets/"
cp -r "$PANO_DIR/assets/scenes" "$TMP_DIR/assets/"
touch "$TMP_DIR/.nojekyll"

git -C "$TMP_DIR" init -b gh-pages >/dev/null
git -C "$TMP_DIR" config user.name "$(git -C "$REPO_ROOT" config user.name)"
git -C "$TMP_DIR" config user.email "$(git -C "$REPO_ROOT" config user.email)"
git -C "$TMP_DIR" add -A
git -C "$TMP_DIR" commit -m "deploy: update GitHub Pages static build from $SHORT_SHA" >/dev/null
git -C "$TMP_DIR" remote add origin "$REMOTE_URL"
git -C "$TMP_DIR" push --force origin gh-pages

echo "Published gh-pages from $SHORT_SHA to $REMOTE_URL"
