#!/usr/bin/env bash
# Publishes a Swift Package Manager release: developers work on Bitbucket, and GitHub (the public
# URL apps install from) only receives released versions.
#
# Run on master. If TMaps.version (X.Y.Z, Sources/TMaps/TMaps.swift) has no tag yet:
#   tag X.Y.Z, push master → GitHub `main` + the tag, then the tag to Bitbucket.
# Same version as an existing tag → nothing is pushed (merge stays green).
# Version lower than the latest tag → fail.
#
# Variables (Bitbucket → Deployments → Production, secured):
#   GITHUB_REPO               e.g. tmaps-tn/tmaps_sdk_ios
#   GITHUB_DEPLOY_KEY_BASE64  private key of a GitHub deploy key with write access, base64 on one line
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=$(sed -n 's/.*public static let version = "\(.*\)".*/\1/p' Sources/TMaps/TMaps.swift)
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "❌ TMaps.version '$VERSION' is not X.Y.Z"; exit 1; }
echo "==> TMaps $VERSION"

if [ -n "$(git ls-remote --tags origin "refs/tags/$VERSION")" ]; then
  echo "Tag $VERSION already exists: nothing published. Bump TMaps.version to release."
  exit 0
fi

LATEST=$(git ls-remote --tags --refs origin | sed 's:.*refs/tags/::' | grep -E '^[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -1 || true)
if [ -n "$LATEST" ] && [ "$(printf '%s\n%s\n' "$LATEST" "$VERSION" | sort -V | tail -1)" = "$LATEST" ]; then
  echo "❌ TMaps.version $VERSION is lower than the latest tag $LATEST."
  exit 1
fi

: "${GITHUB_REPO:?GITHUB_REPO is not set}"
: "${GITHUB_DEPLOY_KEY_BASE64:?GITHUB_DEPLOY_KEY_BASE64 is not set}"

# SSH to GitHub with the deploy key, pinned to GitHub's published host key.
SSH_DIR=$(mktemp -d)
trap 'rm -rf "$SSH_DIR"' EXIT
printf '%s' "$GITHUB_DEPLOY_KEY_BASE64" | base64 -d > "$SSH_DIR/key"
chmod 600 "$SSH_DIR/key"
echo "github.com ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl" > "$SSH_DIR/known_hosts"
export GIT_SSH_COMMAND="ssh -i $SSH_DIR/key -o IdentitiesOnly=yes -o UserKnownHostsFile=$SSH_DIR/known_hosts"
git remote remove github 2>/dev/null || true
git remote add github "${GITHUB_REMOTE_URL:-git@github.com:$GITHUB_REPO.git}"   # override only for local tests

git tag "$VERSION"
# GitHub first: if it fails, Bitbucket has no tag either and the step can simply be re-run.
git push github HEAD:refs/heads/main "refs/tags/$VERSION"
git push origin "refs/tags/$VERSION"
echo "✅ TMaps $VERSION released: .package(url: \"https://github.com/$GITHUB_REPO.git\", from: \"$VERSION\")"
