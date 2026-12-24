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
  for n in decision-recording documentation project-terminology ui-writing orchestrator; do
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
  run > "$tmp/first"
  run > "$tmp/repeat"
  for src in "$tmp"/skills/*; do
    name="${src##*/}"
    dst="$root/skills/$name"
    if [ "$mode" = copy ]; then
      grep -Fqx "  [run ] スキルをコピーした: $name" "$tmp/first"
      grep -Fqx "  [skip] スキルのコピーを確認した: $name" "$tmp/repeat"
      test ! -L "$dst"
      diff -rq "$src" "$dst"
    else
      grep -Fqx "  [run ] スキルのリンクを作成した: $name" "$tmp/first"
      grep -Fqx "  [skip] スキルのリンクを確認した: $name" "$tmp/repeat"
      test "$(readlink "$dst")" = "$src"
    fi
  done
  file=orchestrator/SKILL.md
  echo update >> "$tmp/skills/$file"
  run > "$tmp/update"
  if [ "$mode" = copy ]; then
    grep -Fqx "  [run ] スキルのコピーを更新した: orchestrator" "$tmp/update"
  fi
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
