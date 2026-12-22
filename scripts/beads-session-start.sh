#!/usr/bin/env bash
#
# Claude Code の SessionStart hook。永続メモリと課題の一覧を文脈へ渡す。
#
#   beads-session-start.sh memories   # bd remember の永続メモリ
#   beads-session-start.sh state      # in_progress、ready、blocked の一覧
#
# 引数で 2 件のフックに分けるのは、出力の上限がフックの文字列ごとに適用されるためである。
#
# 出力
#   hookSpecificOutput.additionalContext を持つ JSON。
#   Beads の無い場所と、.beads-optout のある場所では何も出力しない。
#   それ以外の理由で読めなかったときは、その事実と手動で読むコマンドを渡す。
#
# 環境変数
#   BD_SESSION_START_RETRY_SEC  bd の失敗を再試行する時間の上限 (既定 60)

set -uo pipefail

# Claude Code は additionalContext を 10,000 文字で制限し、超えた出力をファイルへ退避して
# 先頭の抜粋だけを文脈に入れる。https://code.claude.com/docs/en/hooks の JSON output を参照。
# 数え方の差で超えないよう 500 文字の余裕を引く。
HOST_LIMIT=10000
MARGIN=500
LIMIT=$((HOST_LIMIT - MARGIN))

# bd はデータベースのロックを自分で約 10 秒待ってから失敗する。その失敗を数回やり直せる長さにする。
# 期限を過ぎたら新しい試行を始めない。
RETRY_SEC="${BD_SESSION_START_RETRY_SEC:-60}"
RETRY_INTERVAL_SEC=2

MODE="${1:-}"
case "${MODE}" in
  memories) MANUAL='bd memories --json' ;;
  state)    MANUAL='bd list --status=in_progress; bd ready; bd blocked' ;;
  *) echo "usage: $0 memories|state" >&2; exit 1 ;;
esac

ROOT="$(git rev-parse --show-toplevel 2>/dev/null || pwd)"
[ -e "${ROOT}/.beads-optout" ] && exit 0
command -v bd >/dev/null 2>&1 || exit 0

if ! command -v jq >/dev/null 2>&1; then
  if [ -d "${ROOT}/.beads" ]; then
    echo "[beads] jq が見つからないため、Beads の情報を読み込めませんでした。作業の前に次を実行して読んでください: ${MANUAL}"
  fi
  exit 0
fi

SESSION_ID=""
if [ ! -t 0 ]; then
  SESSION_ID="$(jq -r '.session_id // empty' 2>/dev/null | tr -d '\r')"
fi

ERR="$(mktemp)"
trap 'rm -f "${ERR}"' EXIT

# 標準入力の文字列を additionalContext に入れて出力する。
# 上限は JavaScript の文字列の長さに合わせ、UTF-16 の単位で測る。
emit() {
  jq -Rsc --argjson limit "${LIMIT}" '
    def u16: explode | map(if . > 65535 then 2 else 1 end) | add // 0;
    def cut($n): .[:$n] | if u16 > $n then .[:($n / 2 | floor)] else . end;
    def fit($n): . as $s | if ($s | u16) <= $n then $s else
      ($s | cut($n - 60)) as $head
      | ($s[($head | length):] | split("\n") | length) as $rest
      | $head + "\n(上限のため残り \($rest) 行を省略しました)"
      end;
    gsub("\r"; "")
    | {hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: fit($limit)}}'
}

# bd を実行し、標準出力を OUT に入れる。期限まで再試行する。
# 失敗の文面は原因によって変わるため、Beads が無い場合だけを文面で見分ける。
run_bd() {
  while :; do
    if OUT="$(bd "$@" 2>"${ERR}")"; then return 0; fi
    grep -q 'no beads database found' "${ERR}" && exit 0
    [ "${SECONDS}" -ge "${RETRY_SEC}" ] && return 1
    sleep "${RETRY_INTERVAL_SEC}"
  done
}

report_failure() {
  {
    echo "[beads] $1を読み込めませんでした。0 件という意味ではありません。作業の前に次を実行して読んでください: ${MANUAL}"
    printf '原因: %s\n' "$(head -n 1 "${ERR}" | cut -c1-500)"
  } | emit
}

if [ "${MODE}" = "state" ]; then
  TEXT=""
  for args in "list --status=in_progress" "ready" "blocked"; do
    # shellcheck disable=SC2086
    if ! run_bd ${args}; then
      report_failure "課題の一覧"
      exit 0
    fi
    TEXT="${TEXT}## bd ${args}"$'\n'"${OUT}"$'\n\n'
  done
  printf '%s' "${TEXT}" | emit
  exit 0
fi

if ! run_bd memories --json; then
  report_failure "永続メモリ"
  exit 0
fi

# 上限に収まる段階のうち、最も詳しいものを選ぶ。
# session-constraint- は会話で受けた一時的な制約で、自分のセッションのものを最優先にする。
if ! TEXT="$(printf '%s' "${OUT}" | jq -r --arg sid "${SESSION_ID:0:8}" --argjson limit "${LIMIT}" '
  def u16: explode | map(if . > 65535 then 2 else 1 end) | add // 0;
  def full: "### \(.key)\n\(.value)";
  def head60: "- \(.key): \(.value | gsub("\\s+"; " ") | if length > 60 then .[:60] + "…" else . end)";
  def name: "- \(.key)";
  def own: $sid != "" and (.key | startswith("session-constraint-" + $sid));
  def constraint: .key | startswith("session-constraint-");
  def partial($shown; $listed; $omitted):
    (["# 永続メモリ (一部だけ)",
      "件数が多いため、本文の一部を省いています。作業を始める前に、下の一覧から作業に関係する記録を選び、`bd recall <キー>` で本文を読んでください。"]
     + ($shown | map(full))
     + ["## 本文を省いた記録\n" + ($listed | join("\n"))]
     + (if $omitted > 0 then ["ほかに \($omitted) 件あります。`bd memories <検索語>` で探してください。"] else [] end))
    | join("\n\n");
  del(.schema_version) | to_entries | map(.value |= tostring)
  | (map(select(own)) + map(select(constraint and (own | not)))) as $c
  | map(select(constraint | not)) as $rest
  | (map(select(own))) as $own
  | (($c - $own) + $rest) as $others
  | if length == 0 then ""
    else
      (["# 永続メモリ (全 \(length) 件)"] + (($c + $rest) | map(full)) | join("\n\n")) as $s1
      | if ($s1 | u16) <= $limit then $s1 else
        partial($c; $rest | map(head60); 0) as $s2
      | if ($s2 | u16) <= $limit then $s2 else
        partial($c; $rest | map(name); 0) as $s3
      | if ($s3 | u16) <= $limit then $s3 else
        (partial($own; []; 99999) | u16) as $base
      | ($others | map(name)) as $names
      | (reduce $names[] as $n ({n: $base, k: 0, stop: false};
          if .stop or (.n + ($n | u16) + 1 > $limit) then .stop = true
          else .n += ($n | u16) + 1 | .k += 1 end)).k as $k
      | partial($own; $names[:$k]; ($names | length) - $k)
      end end end
    end' 2>"${ERR}")"; then
  report_failure "永続メモリ"
  exit 0
fi

[ -z "${TEXT}" ] && exit 0
printf '%s' "${TEXT}" | emit
