#!/usr/bin/env bash
# Clone or update the public product-feedback-workflow tool.
set -euo pipefail

TOOL_DIR="${PRODUCT_FEEDBACK_WORKFLOW_DIR:-$HOME/opt/product-feedback-workflow}"
REPO_URL="${PRODUCT_FEEDBACK_WORKFLOW_REPO:-git@github.com:ArtRichards/product-feedback-workflow.git}"
HTTPS_URL="https://github.com/ArtRichards/product-feedback-workflow.git"

if [ -d "$TOOL_DIR/.git" ]; then
  git -C "$TOOL_DIR" pull --ff-only
elif [ -e "$TOOL_DIR" ]; then
  printf 'ERROR: %s exists but is not a git clone. Move it or set PRODUCT_FEEDBACK_WORKFLOW_DIR.\n' "$TOOL_DIR" >&2
  exit 1
else
  mkdir -p "$(dirname "$TOOL_DIR")"
  if ! git clone "$REPO_URL" "$TOOL_DIR"; then
    printf '%s\n' 'SSH clone failed; retrying with the public HTTPS URL.' >&2
    git clone "$HTTPS_URL" "$TOOL_DIR"
  fi
fi

printf '%s\n' "$TOOL_DIR"
