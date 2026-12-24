#!/usr/bin/env bash
#
# ~/.claude/rules/ と ~/.claude/skills/ への配置を扱う共通処理。
# bootstrap.sh と setup-beads.sh の双方が source する。
#
# 既定は symlink である。原本を編集すれば配置先へ即座に反映され、同期作業その
# ものが不要になるためである。
#
# ただし symlink を作れない環境がある。権限や設定が足りないと、シェルは symlink
# ではなくコピーを作る。そこで起動時に実際に symlink を作れるかを試し、作れない
# 環境ではコピーへ自動的に切り替える。OS を判定せず、能力を判定する方式である。
#
# 共通ルールのコピーは原本から導かれる派生物として扱い、内容が異なれば原本の
# 内容で上書きする。配置先を編集しても次回の実行で失われるため、環境ごとの追加
# は配置先ではなく原本側で管理すること。

# 環境が symlink を作れるかを実測する。結果は LINK_MODE に入れる。
detect_link_mode() {
  [ -n "${LINK_MODE:-}" ] && return 0
  local probe_dir probe_src probe_dst
  probe_dir="$(mktemp -d)"
  probe_src="${probe_dir}/src"
  probe_dst="${probe_dir}/dst"
  : > "${probe_src}"
  if ln -s "${probe_src}" "${probe_dst}" 2>/dev/null && [ -L "${probe_dst}" ]; then
    LINK_MODE="symlink"
  else
    LINK_MODE="copy"
  fi
  rm -rf "${probe_dir}"
  export LINK_MODE
}

# link_rule <原本の絶対パス> <配置先の絶対パス>
#
# コピーの場合、内容が異なれば原本の内容で上書きする。上流の更新を配置先へ届ける
# ためである。警告を出して更新を拒む作りにすると、原本を更新しても配置先が古い
# ままになり、それに気づけない。
link_rule() {
  local src="$1"
  local dst="$2"
  local name
  name="$(basename "${dst}")"

  detect_link_mode

  if [ "${LINK_MODE}" = "copy" ]; then
    if [ ! -e "${src}" ]; then
      echo "  [warn] 原本が見つからない: ${src}"
      return 0
    fi
    if [ -f "${dst}" ] && diff -q "${src}" "${dst}" >/dev/null 2>&1; then
      echo "  [skip] コピー済み: ${name}"
    elif [ -e "${dst}" ]; then
      cp -f "${src}" "${dst}"
      echo "  [run ] 原本の内容で更新した: ${name}"
    else
      cp "${src}" "${dst}"
      echo "  [run ] コピーした: ${name} (この環境は symlink 非対応)"
    fi
    return 0
  fi

  if [ ! -e "${src}" ]; then
    echo "  [warn] 原本が見つからない: ${src}"
    return 0
  fi

  if [ -L "${dst}" ]; then
    if [ "$(readlink "${dst}")" = "${src}" ]; then
      echo "  [skip] symlink 済み: ${name}"
    else
      ln -sfn "${src}" "${dst}"
      echo "  [run ] symlink の向き先を修正した: ${name}"
    fi
  elif [ ! -e "${dst}" ]; then
    ln -sfn "${src}" "${dst}"
    echo "  [run ] symlink を作成した: ${name}"
  elif diff -q "${src}" "${dst}" >/dev/null 2>&1; then
    rm "${dst}"
    ln -sfn "${src}" "${dst}"
    echo "  [run ] 同内容の実体を symlink に置き換えた: ${name}"
  else
    echo "  [warn] symlink ではない実体ファイルが原本と異なるため変更しない: ${name}"
    echo "         差分の確認: diff '${src}' '${dst}'"
    echo "         内容を原本へ取り込んだうえで、配置先のファイルを削除して再実行すること"
  fi
}

# ディレクトリ名と内容を照合する。空ディレクトリやリンクを含む配置は更新しない。
skill_digest() (
  set -o pipefail
  cd "$1" || exit 1
  local extra file
  extra="$(find . \( ! -type d ! -type f \) -o \( -type d -empty \))" || exit 1
  [ -z "$extra" ] || exit 1
  find . -type f -print | LC_ALL=C sort | while IFS= read -r file; do
    printf '%s\0' "$file"
    git hash-object --stdin < "$file" || exit 1
  done | git hash-object --stdin
)

# 全件の照合をルールの配置より先に済ませる。
check_skill() {
  local src="$1" dst="$2" name="${1##*/}" digest state
  state="${CLAUDE_DIR}/.iroha-skills/$name"
  [ -f "$src/SKILL.md" ] && [ ! -L "$src" ] || return 1
  if [ -L "$dst" ]; then
    [ -d "$dst" ] && [ "$(readlink "$dst")" = "$src" ] || return 1
    return 0
  fi
  [ ! -L "$state" ] && { [ ! -e "$state" ] || [ -f "$state" ]; } || return 1
  [ -e "$dst" ] || return 0
  [ -d "$dst" ] && [ "$LINK_MODE" = copy ] || return 1
  digest="$(skill_digest "$dst")" || return 1
  if [ -f "$state" ]; then
    [ "$(cat "$state")" = "$digest" ] || return 1
  else
    grep -Fqx "$name $digest" "$(dirname "${BASH_SOURCE[0]}")/skills-d2e3884.txt" || return 1
  fi
}

link_dir() {
  local src="$1" dst="$2" name="${1##*/}" stage digest result
  check_skill "$src" "$dst" || return 1
  if [ -L "$dst" ]; then
    echo "  [skip] スキルのリンクを確認した: $name"
    return 0
  fi
  if [ "$LINK_MODE" = symlink ]; then
    ln -s "$src" "$dst" && [ -L "$dst" ] || return 1
    echo "  [run ] スキルのリンクを作成した: $name"
    return 0
  fi
  mkdir -p "${CLAUDE_DIR}/.iroha-skills" || return 1
  result="[skip] スキルのコピーを確認した"
  digest="$(skill_digest "$src")" || return 1
  if ! diff -rq "$src" "$dst" >/dev/null 2>&1; then
    result="[run ] スキルをコピーした"
    stage="$(mktemp -d "${CLAUDE_DIR}/.iroha-skills/update.XXXXXXXX")" || return 1
    cp -R "$src" "$stage/new" || return 1
    diff -rq "$src" "$stage/new" >/dev/null || return 1
    if [ -d "$dst" ]; then
      result="[run ] スキルのコピーを更新した"
      mv "$dst" "$stage/old" || return 1
    fi
    if ! mv "$stage/new" "$dst"; then
      if [ -d "$stage/old" ]; then mv "$stage/old" "$dst"; fi
      return 1
    fi
    rm -rf "$stage" || return 1
  fi
  printf '%s\n' "$digest" > "${CLAUDE_DIR}/.iroha-skills/$name" || return 1
  echo "  $result: $name"
}

# remove_retired_rule <原本ディレクトリの絶対パス> <配置先の絶対パス>
#
# 廃止したルールの配置を取り除く。symlink は、向き先が原本ディレクトリの配下に
# あるものと、向き先のファイルが無くなったものを取り除く。リポジトリを更新すると
# 廃止したファイルが消え、以前の配置はリンク先を失うためである。実在するほかの
# ファイルを指す symlink は利用者が張ったものなので触らない。
# コピーで配置する環境では、配置先は原本から導かれる派生物として扱っているため、
# 同名の実体ファイルを取り除く。symlink で配置する環境にある実体ファイルは、
# 利用者が置いたものと区別できないため、警告だけを出す。
remove_retired_rule() {
  local src_dir="$1"
  local dst="$2"
  local name
  name="$(basename "${dst}")"

  detect_link_mode

  if [ -L "${dst}" ]; then
    case "$(readlink "${dst}")" in
      "${src_dir}"/*)
        rm "${dst}"
        echo "  [run ] 廃止したルールの symlink を取り除いた: ${name}"
        ;;
      *)
        if [ ! -e "${dst}" ]; then
          rm "${dst}"
          echo "  [run ] リンク先を失った廃止ルールの symlink を取り除いた: ${name}"
        else
          echo "  [warn] 廃止した名前の symlink が別の場所を指しているため変更しない: ${name}"
        fi
        ;;
    esac
  elif [ -f "${dst}" ]; then
    if [ "${LINK_MODE}" = "copy" ]; then
      rm "${dst}"
      echo "  [run ] 廃止したルールのコピーを取り除いた: ${name}"
    else
      echo "  [warn] 廃止した名前の実体ファイルが残っている。不要なら削除すること: ${dst}"
    fi
  fi
}
