#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
command -v gh >/dev/null || { echo 'Install GitHub CLI: brew install gh' >&2; exit 1; }
gh auth status
owner=$(gh api user --jq .login)
repo="$owner/swipe-clean"
# Do not modify or push into an existing repository, regardless of visibility.
if gh repo view "$repo" >/dev/null 2>&1; then echo "Repository already exists: $repo; stopping without changes." >&2; exit 1; fi
if git remote get-url origin >/dev/null 2>&1; then echo 'origin already exists; stopping.' >&2; exit 1; fi
git rev-parse --verify HEAD >/dev/null
[[ -z $(git status --porcelain) ]] || { echo 'Commit local changes before publishing.' >&2; exit 1; }
# Explicit private creation; verify before adding remote or sending any code.
gh repo create "$repo" --private --description 'Local-first Apple Photos review tool for Mac and iPhone'
[[ $(gh repo view "$repo" --json visibility --jq .visibility) == PRIVATE ]] || { echo 'Privacy not verified; no code pushed.' >&2; exit 1; }
git remote add origin "https://github.com/$repo.git"
git push -u origin HEAD:main
gh repo view "$repo" --json url,visibility,defaultBranchRef
