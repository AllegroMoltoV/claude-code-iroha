#!/usr/bin/env bash
#
# Beads をグローバルに導入する。何度実行しても結果が変わらない (冪等)。
#
#   ./scripts/setup-beads.sh
#
# 依存コマンド
#   bd と jq。いずれも本スクリプトは導入しない。未導入なら中止する。
#
# 実行内容
#   1. bd と jq の導入確認
#   2. 匿名利用統計の送信を停止
#   3. ~/.claude/settings.json のバックアップ (初回のみ)
#   4. SessionStart hook を 3 件、Stop hook を 1 件登録 (以前の版の登録は置き換える)
#      あわせて env に BD_NO_GIT_OPS=false を設定 (未設定のときだけ)
#   5. ~/.claude/rules/placement.md に運用ルールを配置 (bootstrap.sh で配置済みなら何もしない)

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOG_DIR="${REPO_ROOT}/.logs"
mkdir -p "${LOG_DIR}"
# ログ名は yyyy-mm-dd-nnnn-<name>.log。nnnn は同じ日付・同じディレクトリ内の連番。
LOG_DAY="$(date +%Y-%m-%d)"
LOG_SEQ=1
while compgen -G "${LOG_DIR}/${LOG_DAY}-$(printf '%04d' "${LOG_SEQ}")-*" >/dev/null; do LOG_SEQ=$((LOG_SEQ + 1)); done
LOG_FILE="$(printf '%s/%s-%04d-setup-beads.log' "${LOG_DIR}" "${LOG_DAY}" "${LOG_SEQ}")"
exec > >(tee -a "${LOG_FILE}") 2>&1

# shellcheck source=lib/rules.sh
. "${REPO_ROOT}/scripts/lib/rules.sh"

CLAUDE_DIR="${HOME}/.claude"
SETTINGS="${CLAUDE_DIR}/settings.json"
BACKUP="${CLAUDE_DIR}/settings.json.pre-beads.bak"
RULES_SRC="${REPO_ROOT}/rules/placement.md"
RULES_DST="${CLAUDE_DIR}/rules/placement.md"

# セッション開始時と compaction 後に、定型文、永続メモリ、課題の一覧を復元する。
# 出力の上限はフックごとに適用されるため、3 件に分けて登録する。
# bd setup claude --global は使わない。永続メモリを定型文と同じ 1 件のフックで出力し、
# 上限を超えたリポジトリで永続メモリが文脈に入らなくなるためである。
PRIME_CMD='bd prime --no-memories --hook-json'

# 以前の版が登録したフック。完全一致で判定して取り除く。
LEGACY_CMDS='["bd prime", "bd prime --hook-json", "bd list --status=in_progress 2>/dev/null; bd ready 2>/dev/null; bd blocked 2>/dev/null; true"]'
SESSION_CMD="${REPO_ROOT}/scripts/beads-session-start.sh"

# 応答を終える直前に、記録漏れの可能性があるときだけ通知する。
# 条件付き + レート制限でループを防いでいる。詳細はスクリプト冒頭のコメントを参照。
STOP_CMD="${REPO_ROOT}/scripts/beads-stop-nudge.sh"

echo "=== Beads グローバル導入 $(date '+%Y-%m-%d %H:%M:%S') ==="

# 1. 依存コマンドの確認
# 導入そのものは行わない。パッケージ管理の方式は環境ごとに異なり、
# スクリプトが特定の方式を前提にすると移植性を失うためである。
MISSING=0
for cmd in bd jq; do
  if command -v "${cmd}" >/dev/null 2>&1; then
    echo "[skip] ${cmd} は導入済み"
  else
    echo "[fail] ${cmd} が見つかりません。導入してから再実行してください" >&2
    MISSING=1
  fi
done
if [ "${MISSING}" -ne 0 ]; then
  echo "[fail] 依存コマンドが不足しているため中止した" >&2
  exit 1
fi
echo "       bd: $(bd version)"
echo "       jq: $(jq --version)"

# 2. 匿名利用統計
echo "[run ] 匿名利用統計を停止する"
bd metrics off >/dev/null 2>&1 || true

# 3. バックアップ
if [ -f "${BACKUP}" ]; then
  echo "[skip] バックアップは作成済み: ${BACKUP}"
elif [ -f "${SETTINGS}" ]; then
  cp -p "${SETTINGS}" "${BACKUP}"
  echo "[run ] バックアップを作成した: ${BACKUP}"
else
  echo "[skip] ${SETTINGS} が無いためバックアップは不要"
fi

# 4. フックの登録 (冪等)
if [ ! -f "${SETTINGS}" ]; then
  mkdir -p "${CLAUDE_DIR}"
  echo '{}' > "${SETTINGS}"
fi

TMP="$(mktemp)"
# スクリプトのフックは絶対パスを持つ。リポジトリの位置が変わると文字列が一致せず、
# 完全一致で判定すると古いエントリが残ったまま新しいエントリが増える。実際に
# 移設した環境で、同じ通知が 2 回発火する状態が発生した。
# そこでスクリプト名で判定し、該当するエントリをすべて取り除いてから現在のパスで
# 1 件だけ追加する。位置は末尾になる。
#
# bd init --stealth は、グローバルの ~/.config/bd/config.yaml があり、リポジトリ側の
# .beads/config.yaml がまだ無いとき、no-git-ops: true をグローバルへ書くことがある
# (bd 1.1.2 で実測、1.3.2 まで同じ処理)。そうなると、どのリポジトリでも bd prime が
# 「git 操作をしない」と注入する。環境変数はこの yaml より優先されるため、Claude Code の
# env で false に固定する。依頼者が値を設定済みなら、その値を尊重して上書きしない。
jq --argjson legacy "${LEGACY_CMDS}" --arg prime "${PRIME_CMD}" \
   --arg session "${SESSION_CMD}" --arg stop "${STOP_CMD}" '
  def ours: (.command? // "") as $c
    | ($legacy | index($c)) != null or $c == $prime or ($c | contains("beads-session-start.sh"));
  def drop_ours: map(
    if any(.hooks[]?; ours) then .hooks |= map(select(ours | not)) | select(.hooks | length > 0)
    else . end);
  def entry($cmd): {"matcher": "", "hooks": [{"type": "command", "command": $cmd}]};
  def is_nudge: (.hooks // []) | map(.command? // "") | any(endswith("beads-stop-nudge.sh"));
  .env //= {}
  | .env.BD_NO_GIT_OPS //= "false"
  | .hooks //= {}
  | .hooks.SessionStart //= []
  | .hooks.Stop //= []
  | .hooks.SessionStart |= (
      drop_ours + [entry($prime), entry($session + " memories"), entry($session + " state")]
    )
  | .hooks.Stop |= (
      map(select(is_nudge | not))
      + [{"matcher": "", "hooks": [{"type": "command", "command": $stop}]}]
    )
' "${SETTINGS}" > "${TMP}"

if [ ! -s "${TMP}" ] || ! jq -e . "${TMP}" >/dev/null 2>&1; then
  echo "[fail] settings.json の更新に失敗した。変更は適用していない" >&2
  rm -f "${TMP}"
  exit 1
fi

if diff -q "${SETTINGS}" "${TMP}" >/dev/null 2>&1; then
  echo "[skip] SessionStart と Stop の hook、BD_NO_GIT_OPS は導入済み"
  rm -f "${TMP}"
else
  cat "${TMP}" > "${SETTINGS}"
  rm -f "${TMP}"
  echo "[run ] SessionStart と Stop の hook、BD_NO_GIT_OPS を登録した"
fi

# 5. 運用ルール (symlink で配置。コピーしないためドリフトが起きない)
mkdir -p "${CLAUDE_DIR}/rules"
link_rule "${RULES_SRC}" "${RULES_DST}"

echo
echo "=== 導入後の SessionStart hook ==="
jq '.hooks.SessionStart' "${SETTINGS}"
echo
echo "完了。ログ: ${LOG_FILE}"
echo "Claude Code を再起動すると反映される。"
