#!/usr/bin/env bash
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cp -R "$repo/skills" "$repo/scripts" "$repo/rules" "$tmp/"
run() { bash "$tmp/scripts/bootstrap.sh" --global-only; }
for mode in symlink copy; do
  export LINK_MODE="$mode" HOME="$tmp/$mode"
  root="$HOME/.claude"
  mkdir -p "$root/skills" "$root/rules"
  echo local > "$root/rules/local.md"
  for n in decision-recording documentation project-terminology ui-writing; do
    dst="$root/skills/$n"
    for t in "$tmp/rules" "$tmp/missing"; do
      ln -s "$t" "$dst"
      if run; then exit 1; fi
      test "$(readlink "$dst")" = "$t"
      unlink "$dst"
    done
    mkdir "$dst"
    echo private > "$dst/keep"
    if run; then exit 1; fi
    test ! -e "$root/skills/beads-setup"
    test "$(cat "$dst/keep")" = private
    mv "$dst" "$HOME/$n"
  done
  run
  run
  file=ui-writing/SKILL.md
  echo update >> "$tmp/skills/$file"
  run
  cmp "$root/skills/$file" "$tmp/skills/$file"
  test "$(cat "$root/rules/local.md")" = local
  if [ "$mode" = copy ]; then
    echo user >> "$root/skills/$file"
    if run; then exit 1; fi
    grep -qx user "$root/skills/$file"
    cp "$tmp/skills/$file" "$root/skills/$file"
    run
  fi
done
echo PASS
