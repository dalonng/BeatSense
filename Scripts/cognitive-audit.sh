#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
prompt_file=docs/prompts/cognitive-debt.md

case "${1:-}" in
  branch)
    base="${2-main}"
    if ! git show-ref --verify --quiet "refs/remotes/origin/$base"; then
      printf 'error: base branch origin/%s was not found locally.\n' "$base" >&2
      exit 1
    fi

    template=$(<"$prompt_file")
    placeholder='${BASE_REF}'
    printf -v quoted_base '%q' "$base"
    prompt="${template%%"$placeholder"*}$quoted_base${template#*"$placeholder"}"
    ;;
  wip)
    prompt=$(
      printf '%s\n' 'Review ONLY the uncommitted changes shown by `git diff` and `git diff --staged`, using the rest of the repository as read-only context.'
      tail -n +2 "$prompt_file"
    )
    ;;
  *)
    printf 'usage: %s branch [base] | wip\n' "$0" >&2
    exit 2
    ;;
esac

exec codex exec --sandbox read-only "$prompt"
