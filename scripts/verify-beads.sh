#!/usr/bin/env bash
#
# Beads グローバル導入の検証。使い捨てのローカル git リポジトリを作って確認する。
#
#   ./scripts/verify-beads.sh
#
# 検証項目
#   1. 長期タスクを作成し、依存関係と blocker を管理できる
#   2. 新しいセッション相当の処理で状態を復元できる
#   3. opt out したプロジェクトでは Beads が動作しない
#   4. セットアップを再実行しても設定が重複しない
#   5. 既存の Claude Code 設定が維持され、取り消すと導入前に戻る
#   6. 永続メモリと課題の一覧が、上限の超過とロックの失敗でも欠落に気づける形で渡る
#
# 設定に触れる検証は仮の HOME で行う。実際の ~/.claude は変更しない。

set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOG_DIR="${REPO_ROOT}/.logs"
mkdir -p "${LOG_DIR}"
# ログ名は yyyy-mm-dd-nnnn-<name>.log。nnnn は同じ日付・同じディレクトリ内の連番。
LOG_DAY="$(date +%Y-%m-%d)"
LOG_SEQ=1
while compgen -G "${LOG_DIR}/${LOG_DAY}-$(printf '%04d' "${LOG_SEQ}")-*" >/dev/null; do LOG_SEQ=$((LOG_SEQ + 1)); done
LOG_FILE="$(printf '%s/%s-%04d-verify-beads.log' "${LOG_DIR}" "${LOG_DAY}" "${LOG_SEQ}")"
exec > >(tee -a "${LOG_FILE}") 2>&1

REAL_SETTINGS="${HOME}/.claude/settings.json"
REAL_BEFORE="$(cksum "${REAL_SETTINGS}" 2>&1)"
SESSION_START="${REPO_ROOT}/scripts/beads-session-start.sh"

WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT

PASS=0
FAIL=0

ok()   { printf '  [PASS] %s\n' "$1"; PASS=$((PASS + 1)); }
ng()   { printf '  [FAIL] %s\n' "$1"; FAIL=$((FAIL + 1)); }
check() { if [ "$1" = "0" ]; then ok "$2"; else ng "$2"; fi; }

echo "=== Beads 検証 $(date '+%Y-%m-%d %H:%M:%S') ==="
echo "作業ディレクトリ: ${WORK}"
echo

# ---------------------------------------------------------------------------
echo "1. 長期タスクの作成、依存関係と blocker の管理"
# ---------------------------------------------------------------------------
LONG="${WORK}/repo-long"
mkdir -p "${LONG}"
cd "${LONG}"
git init -b main -q
printf '# repo-long\n' > README.md
git add README.md
git -c user.email=verify@example.com -c user.name=verify commit -q -m "初期コミット"

bd init --stealth --skip-agents --non-interactive --init-if-missing -q >/dev/null 2>&1
[ -d "${LONG}/.beads" ]; check $? ".beads/ が作成された"

# git を汚していないこと
[ -z "$(git status --porcelain)" ]; check $? "git status がクリーン (作業ツリーを汚さない)"
[ "$(git rev-list --count HEAD)" = "1" ]; check $? "bd init が git コミットを作っていない"

EPIC=$(bd create --title="認証基盤の刷新" --description="複数セッションにまたがる長期タスク" --type=epic --priority=1 --json | jq -r .id)
DESIGN=$(bd create --title="トークン発行APIの設計" --description="発行と失効の仕様を決める" --type=task --priority=1 --parent="${EPIC}" --json | jq -r .id)
IMPL=$(bd create --title="トークン発行APIの実装" --description="設計確定後に実装する" --type=task --priority=1 --parent="${EPIC}" --json | jq -r .id)
echo "  epic=${EPIC} design=${DESIGN} impl=${IMPL}"

[ -n "${EPIC}" ] && [ -n "${DESIGN}" ] && [ -n "${IMPL}" ]; check $? "長期タスク (epic と子タスク 2 件) を作成できた"

bd dep add "${IMPL}" "${DESIGN}" --json >/dev/null 2>&1; check $? "依存関係を登録できた (実装は設計に依存)"

bd ready --json | jq -e --arg id "${IMPL}" 'map(select(.id == $id)) | length == 0' >/dev/null
check $? "blocker のあるタスクが ready から除外される"

bd blocked --json | jq -e --arg id "${IMPL}" 'map(select(.id == $id)) | length == 1' >/dev/null
check $? "blocker のあるタスクが blocked に現れる"

bd update "${DESIGN}" --claim --json >/dev/null 2>&1; check $? "タスクを claim できた"

bd note "${DESIGN}" "未検証の想定: 既存クライアントはヘッダ認証に対応済みと聞いているが実地確認はまだ" >/dev/null 2>&1
check $? "未検証の想定を note として記録できた"

bd close "${DESIGN}" --reason="実施: 発行と失効の仕様を確定。検証: bd show で依存解除を確認" --json >/dev/null 2>&1
check $? "実施内容と検証結果を添えて close できた"

# bd show --json は要素 1 件の配列を返す
bd show "${DESIGN}" --json | jq -e '.[0].close_reason | test("検証:")' >/dev/null
check $? "close 時の検証結果が永続化されている"

bd show "${DESIGN}" --json | jq -e '.[0].notes | test("未検証の想定:")' >/dev/null
check $? "未検証の想定が note として永続化されている"

bd ready --json | jq -e --arg id "${IMPL}" 'map(select(.id == $id)) | length == 1' >/dev/null
check $? "blocker 解消後に依存タスクが ready になる"

echo

# ---------------------------------------------------------------------------
echo "2. 新しいセッション相当の処理での状態復元"
# ---------------------------------------------------------------------------
cd "${LONG}"
bd update "${IMPL}" --claim --json >/dev/null 2>&1
bd remember "検証済みの事実: このリポジトリは bd init --stealth で初期化しており git コミットは作られない" >/dev/null 2>&1

PRIME_OUT="$(bd prime --no-memories --hook-json)"
printf '%s' "${PRIME_OUT}" | jq -e '.hookSpecificOutput.hookEventName == "SessionStart"' >/dev/null
check $? "定型文: SessionStart の JSON エンベロープを返す"

printf '%s' "${PRIME_OUT}" | jq -er '.hookSpecificOutput.additionalContext' | grep -q "Beads Workflow Context"
check $? "定型文: workflow context が復元される"

printf '%s' "${PRIME_OUT}" | grep -q "検証済みの事実"; [ $? -eq 1 ]
check $? "定型文: 永続メモリを含まない"

"${SESSION_START}" memories </dev/null | jq -er '.hookSpecificOutput.additionalContext' | grep -q "検証済みの事実"
check $? "永続メモリ: 復元される"

STATE_OUT="$("${SESSION_START}" state </dev/null)"
printf '%s' "${STATE_OUT}" | grep -q "${IMPL}"
check $? "課題の一覧: 作業中のタスクが復元される"

printf '%s' "${STATE_OUT}" | grep -q "${EPIC}"
check $? "課題の一覧: 次に着手できるタスクが復元される"

echo

# ---------------------------------------------------------------------------
echo "3. opt out したプロジェクトで Beads が動作しないこと"
# ---------------------------------------------------------------------------
OPTOUT="${WORK}/repo-optout"
mkdir -p "${OPTOUT}"
cd "${OPTOUT}"
git init -b main -q
printf '# repo-optout\n' > README.md
git add README.md
git -c user.email=verify@example.com -c user.name=verify commit -q -m "初期コミット"
touch .beads-optout

[ ! -d "${OPTOUT}/.beads" ]; check $? ".beads/ が存在しない"
[ -f "${OPTOUT}/.beads-optout" ]; check $? "opt out マーカーが存在する"

bd prime --no-memories --hook-json | jq -e '.hookSpecificOutput.additionalContext == ""' >/dev/null
check $? "定型文を注入しない (additionalContext が空)"

for mode in memories state; do
  OUT="$("${SESSION_START}" "${mode}" </dev/null 2>&1)"; RC=$?
  [ "${RC}" -eq 0 ] && [ -z "${OUT}" ]; check $? "${mode}: 何も出力せず正常終了する"
done

# .beads が残ったままオプトアウトした場合
touch "${LONG}/.beads-optout"
cd "${LONG}"
for mode in memories state; do
  OUT="$("${SESSION_START}" "${mode}" </dev/null 2>&1)"
  [ -z "${OUT}" ]; check $? "${mode}: .beads が残っていてもオプトアウトに従う"
done
rm "${LONG}/.beads-optout"

echo

# ---------------------------------------------------------------------------
echo "4. セットアップで以前の版のフックが置き換わり、再実行で重複しないこと"
# ---------------------------------------------------------------------------
FAKE_HOME="${WORK}/home"
mkdir -p "${FAKE_HOME}/.claude" "${WORK}/cwd"
cd "${WORK}/cwd"
SETTINGS="${FAKE_HOME}/.claude/settings.json"
in_fake_home() { HOME="${FAKE_HOME}" USERPROFILE="${FAKE_HOME}" "$@" >"${WORK}/run.log" 2>&1; }

cat > "${SETTINGS}" <<'JSON'
{
  "model": "example",
  "env": {"EXAMPLE": "1"},
  "hooks": {
    "SessionStart": [
      {"matcher": "", "hooks": [{"type": "command", "command": "bd prime --hook-json"}]},
      {"matcher": "", "hooks": [
        {"type": "command", "command": "bd list --status=in_progress 2>/dev/null; bd ready 2>/dev/null; bd blocked 2>/dev/null; true"},
        {"type": "command", "command": "echo same-entry"}
      ]},
      {"matcher": "startup", "hooks": [{"type": "command", "command": "echo other"}]},
      {"matcher": "", "hooks": [{"type": "command", "command": "/old/place/scripts/beads-session-start.sh memories"}]}
    ],
    "Stop": [{"hooks": [{"type": "command", "command": "echo other-stop"}]}]
  }
}
JSON
echo '{"local": true}' > "${FAKE_HOME}/.claude/settings.local.json"
cp "${SETTINGS}" "${WORK}/original.json"

in_fake_home "${REPO_ROOT}/scripts/setup-beads.sh"; check $? "setup-beads.sh が成功する"
jq -e '
  [.hooks.SessionStart[].hooks[].command] as $c
  | ($c | length) == 5 and ($c | unique | length) == 5
  and ($c | index("bd prime --no-memories --hook-json")) != null
  and ([$c[] | select(endswith("beads-session-start.sh memories"))] | length) == 1
  and ([$c[] | select(endswith("beads-session-start.sh state"))] | length) == 1
  and ($c | index("bd prime --hook-json")) == null
  and ([$c[] | select(startswith("/old/place"))] | length) == 0' "${SETTINGS}" >/dev/null
check $? "以前の版のフックが新しい 3 件に置き換わる"
jq -e '[.hooks.SessionStart[].hooks[].command] | index("echo other") != null and index("echo same-entry") != null' "${SETTINGS}" >/dev/null
check $? "ほかの SessionStart hook が残る"

cp "${SETTINGS}" "${WORK}/after-first.json"
in_fake_home "${REPO_ROOT}/scripts/setup-beads.sh"
diff -q "${WORK}/after-first.json" "${SETTINGS}" >/dev/null; check $? "再実行後も settings.json がバイト単位で同一"

echo

# ---------------------------------------------------------------------------
echo "5. 既存の設定が維持され、取り消すと Beads の登録だけが消えること"
# ---------------------------------------------------------------------------
[ "$(jq -S 'del(.hooks, .env.BD_NO_GIT_OPS)' "${SETTINGS}")" = "$(jq -S 'del(.hooks)' "${WORK}/original.json")" ]
check $? "hooks と BD_NO_GIT_OPS 以外の設定が導入前と一致"
[ "$(cat "${FAKE_HOME}/.claude/settings.local.json")" = '{"local": true}' ]; check $? "settings.local.json が変わらない"
[ -f "${FAKE_HOME}/.claude/rules/placement.md" ]; check $? "Beads 運用ルールが配置される"

in_fake_home "${REPO_ROOT}/scripts/teardown-beads.sh"; check $? "teardown-beads.sh が成功する"
jq -e '[.hooks[][].hooks[].command] | sort == ["echo other", "echo other-stop", "echo same-entry"]' "${SETTINGS}" >/dev/null
check $? "取り消しで Beads のフックだけが消える"

in_fake_home "${REPO_ROOT}/scripts/setup-beads.sh"
in_fake_home "${REPO_ROOT}/scripts/teardown-beads.sh" --restore
diff -q "${WORK}/original.json" "${SETTINGS}" >/dev/null; check $? "--restore で導入前とバイト単位で一致する"

echo

# ---------------------------------------------------------------------------
echo "6. 上限の超過とロックの失敗"
# ---------------------------------------------------------------------------
# 偽の bd。終了コードと標準エラーの文面は、bd の実際の失敗に合わせている。
# FAKE_FAILS 回だけロックで失敗し、そのあと成功する。
mkdir -p "${WORK}/bin" "${WORK}/fake"
cat > "${WORK}/bin/bd" <<'SH'
#!/usr/bin/env bash
echo "$*" >> "${FAKE_DIR}/calls"
if [ "$(wc -l < "${FAKE_DIR}/calls")" -le "${FAKE_FAILS:-0}" ]; then
  echo 'Error: failed to open database: the database is locked by another dolt process' >&2
  exit 1
fi
case "$1" in
  memories) cat "${FAKE_DIR}/memories.json" ;;
  *) cat "${FAKE_DIR}/list.txt" ;;
esac
SH
chmod +x "${WORK}/bin/bd"
cd "${WORK}/fake"

# fake <失敗回数> <memories|state>。additionalContext を CTX に、呼び出し回数を CALLS に入れる
fake() {
  : > "${WORK}/fake/calls"
  RAW="$(echo '{"session_id": "aaaaaaaa-0000"}' | PATH="${WORK}/bin:${PATH}" FAKE_DIR="${WORK}/fake" FAKE_FAILS="$1" \
    BD_SESSION_START_RETRY_SEC="${RETRY:-10}" "${SESSION_START}" "$2")"
  CTX="$(printf '%s' "${RAW}" | jq -r '.hookSpecificOutput.additionalContext')"
  CALLS="$(wc -l < "${WORK}/fake/calls" | tr -d ' ')"
}
within_limit() {
  printf '%s' "${RAW}" | jq -e '.hookSpecificOutput.additionalContext | explode | map(if . > 65535 then 2 else 1 end) | add <= 10000' >/dev/null
}
# memories <件数> <本文の長さ> <自分の制約の長さ> <他人の制約の長さ> [キーの接尾辞の長さ]
memories() {
  jq -n --argjson n "$1" --argjson len "$2" --argjson own "$3" --argjson other "$4" --argjson pad "${5:-0}" '
    def rep($s; $k): if $k == 0 then "" else [range($k)] | map($s) | join("") end;
    ([range($n)] | map({key: "key-\(.)-end\(rep("x"; $pad))", value: "本文\(.)\(rep("あ"; $len))末尾\(.)"}) | from_entries)
    + (if $own > 0 then {"session-constraint-aaaaaaaa-own": ("自分" + rep("制"; $own) + "自分の末尾")} else {} end)
    + (if $other > 0 then {"session-constraint-bbbbbbbb-other": ("他人" + rep("約"; $other) + "他人の末尾")} else {} end)
    + {schema_version: 1}' > "${WORK}/fake/memories.json"
}
count_keys() { printf '%s\n' "${CTX}" | grep -c 'key-[0-9]*-end'; }

echo "issue" > "${WORK}/fake/list.txt"

memories 5 100 50 0; fake 0 memories
within_limit && [ "$(printf '%s\n' "${CTX}" | grep -c '末尾')" = 6 ]; check $? "上限内: 全件の全文が入る"
printf '%s' "${CTX}" | grep -q 'schema_version'; [ $? -eq 1 ]; check $? "schema_version を永続メモリとして扱わない"

memories 40 400 50 50; fake 0 memories
within_limit && [ "$(count_keys)" = 40 ] && printf '%s' "${CTX}" | grep -q '自分の末尾' \
  && printf '%s' "${CTX}" | grep -q '本文39' && printf '%s' "${CTX}" | grep -q 'bd recall'
check $? "上限超過: 制約の全文と、全件のキーと冒頭が入る"

memories 120 400 50 0 20; fake 0 memories
within_limit && [ "$(count_keys)" = 120 ] && printf '%s' "${CTX}" | grep -q '自分の末尾'
check $? "120 件: 制約の全文と全件のキーが入る"

memories 400 10 50 0 30; fake 0 memories
SHOWN="$(count_keys)"
within_limit && [ "${SHOWN}" -gt 100 ] && printf '%s' "${CTX}" | grep -q "ほかに $((400 - SHOWN)) 件" && printf '%s' "${CTX}" | grep -q '自分の末尾'
check $? "キーも入り切らない: 省いた件数が入る"

memories 5 10 3000 9000; fake 0 memories
within_limit && printf '%s' "${CTX}" | grep -q '自分の末尾' && printf '%s' "${CTX}" | grep -q 'session-constraint-bbbbbbbb-other'
check $? "他人の制約で上限超過: 自分の制約の全文を優先する"

memories 5 10 12000 0; fake 0 memories
within_limit && printf '%s' "${CTX}" | grep -q '自分制制' && printf '%s' "${CTX}" | grep -q '省略しました'
check $? "自分の制約だけで上限超過: 途中まで入れて省略を示す"

echo '{"schema_version": 1}' > "${WORK}/fake/memories.json"; fake 0 memories
[ -z "${RAW}" ]; check $? "0 件: 何も出力しない"

memories 3 10 0 0; fake 2 memories
[ "${CALLS}" = 3 ] && printf '%s' "${CTX}" | grep -q '末尾2'; check $? "ロックが解ければ永続メモリを読み直す"
fake 2 state
[ "${CALLS}" = 5 ] && [ "$(printf '%s\n' "${CTX}" | grep -c '^issue')" = 3 ]; check $? "ロックが解ければ課題の一覧を読み直す"

RETRY=1 fake 99 memories
printf '%s' "${CTX}" | grep -q '永続メモリを読み込めませんでした' && printf '%s' "${CTX}" | grep -q 'locked by another'
check $? "ロックが解けなければ永続メモリの失敗と原因を示す"
RETRY=1 fake 99 state
printf '%s' "${CTX}" | grep -q '課題の一覧を読み込めませんでした' && [ "$(sort -u "${WORK}/fake/calls" | wc -l | tr -d ' ')" = 1 ]
check $? "ロックが解けなければ残りの一覧を試さず失敗を示す"

for i in $(seq 1 400); do echo "issue-${i} 長い題名の課題を並べて上限を超えさせる"; done > "${WORK}/fake/list.txt"
fake 0 state
within_limit && printf '%s' "${CTX}" | grep -q '行を省略しました'; check $? "課題が多い: 切り詰めて省略した行数を示す"

echo '不正な JSON' > "${WORK}/fake/memories.json"; fake 0 memories
printf '%s' "${CTX}" | grep -q '永続メモリを読み込めませんでした'; check $? "JSON を解釈できなければ失敗を示す"

[ "${REAL_BEFORE}" = "$(cksum "${REAL_SETTINGS}" 2>&1)" ]; check $? "実際の settings.json を変更していない"

echo
echo "==============================="
printf '合計: %d 件成功 / %d 件失敗\n' "${PASS}" "${FAIL}"
echo "ログ: ${LOG_FILE}"
echo "==============================="

[ "${FAIL}" -eq 0 ]
