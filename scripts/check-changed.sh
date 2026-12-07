#!/usr/bin/env bash
# pre-commit: every staged command or skill file must carry today's date in `changed:`.
# Installed into .git/hooks/pre-commit by scripts/activate.sh. Fix a refusal with:
#   bash scripts/stamp-changed.sh <file>...   && git add -u
# Escape hatch for a commit that must go through anyway: git commit --no-verify
today=$(date +%Y-%m-%d); bad=()
while IFS= read -r f; do
  case "$f" in commands/*.md|.claude/skills/*/SKILL.md) ;; *) continue ;; esac
  c=$(git show ":$f" | awk '/^---$/{n++; next} n==1 && /^changed:/{print $2; exit}')
  [ "$c" = "$today" ] || bad+=("$f (changed: ${c:-missing})")
done < <(git diff --cached --name-only --diff-filter=AM)
if [ ${#bad[@]} -gt 0 ]; then
  printf 'changed: is not today (%s) in:\n' "$today"; printf '  %s\n' "${bad[@]}"
  printf 'Run: bash scripts/stamp-changed.sh %s&& git add -u\n' "$(printf '%s ' "${bad[@]%% *}")"
  exit 1
fi
