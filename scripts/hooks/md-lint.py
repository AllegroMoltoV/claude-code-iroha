#!/usr/bin/env python3
"""PostToolUse フック (Write、Edit)。表記の規則のうち、字句で判定できるものを検査する。

作業中のディレクトリの配下にある .md ファイルでは、formatting.md の次の規則を検査する。

- 全角かっこ (（ ）) と全角コロン (：)
- 日本語の文字に隣接する ASCII のダブルクオート

.appendix/BLOGS/ の配下にある *-draft.md では、technical-blog-writing スキルの「語と表記」の
次の規則も検査する。ブログの原稿だけに適用する規則のため、ほかの .md では検査しない。

- ひらがなで書く語 (無い、付く、付ける、合う、合わせる)
- 置き換える語 (成り立たせる、要る、道具、確かめる、エラーに示される、エラーに出る)

Write は書いた本文全体、Edit は置き換えた後の文字列を見る。既存の箇所までは遡らない。
フロントマター、コードブロック、インラインコードは除く。設定値やコードの中の記号は規則の対象外のため。

PostToolUse は書き込みを取り消さない。違反があれば終了コード 2 で箇所を標準エラーに出し、
Claude に修正させる。
"""
import json
import re
import sys
from pathlib import Path

JA = r"[぀-ヿ㐀-鿿々ー]"
KANJI = r"[㐀-鿿々]"
CHECKS = [
    (re.compile(r"[（）]"), "全角かっこ"),
    (re.compile(r"："), "全角コロン"),
    (re.compile(rf'{JA}"|"{JA}'), "日本語に隣接するダブルクオート"),
]

# 「付」「合」は、直前が行頭・助詞・読点・空白のものだけを拾う。「受け付ける」「組み合わせ」「裏付け」の
# ような複合語は直前が連用形か漢字になり、単独の動詞と同じ規則を当ててよいと字句では判定できないため。
WORD_HEAD = r"(?:^|(?<=[がをはもにへでと、。\s]))"
DRAFT_CHECKS = [
    (re.compile(r"無(?:い|く|かっ|けれ|さそう)"), "「無い」はひらがなで書く"),
    (re.compile(WORD_HEAD + r"付(?:[かきくけこ]|い[たて])"), "「付く」「付ける」はひらがなで書く"),
    (re.compile(WORD_HEAD + r"(?<!間に)合(?:[わいうえお]|っ[たて])"), "「合う」「合わせる」はひらがなで書く"),
    (re.compile(r"成り立たせ"), "「成り立たせる」は「成立させる」と書く"),
    # 「必要らしい」のように、漢字に続く「要」は別の語である
    (re.compile(rf"(?<!{KANJI})要(?:[るらり]|っ[たて])"), "「要る」は「必要だ」と書く"),
    (re.compile(r"道具"), "「道具」は「ツール」と書く"),
    (re.compile(r"確かめ"), "「確かめる」は「確認する」、「確かめ方」は「確認方法」と書く"),
    (re.compile(r"エラーに(?:示され|出[るたてま])"), "「エラーメッセージに表示される」と書く"),
]
INLINE_CODE = re.compile(r"`[^`]*`")
FENCE = re.compile(r"^\s*(```|~~~)")


def prose_lines(text):
    lines = text.split("\n")
    start = 0
    if lines and lines[0].strip() == "---":
        for i in range(1, len(lines)):
            if lines[i].strip() == "---":
                start = i + 1
                break
    in_fence = False
    for line in lines[start:]:
        if FENCE.match(line):
            in_fence = not in_fence
            continue
        if not in_fence:
            yield line


def within(path, root):
    try:
        path.resolve().relative_to(root.resolve())
        return True
    except ValueError:
        return False


def is_blog_draft(file_path):
    # Windows は大文字と小文字を区別しないため、ディレクトリ名は小文字にそろえて比べる
    parts = [part.lower() for part in re.split(r"[\\/]+", file_path)]
    if not parts[-1].endswith("-draft.md"):
        return False
    return any(a == ".appendix" and b == "blogs" for a, b in zip(parts, parts[1:-1]))


def main():
    # Claude Code は UTF-8 で渡し、UTF-8 で読む。Windows の既定 (cp932) のままだと日本語を読み違え、違反を見逃す
    sys.stdin.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")
    try:
        data = json.load(sys.stdin)
    except json.JSONDecodeError:
        return 0
    tool_input = data.get("tool_input") or {}
    file_path = tool_input.get("file_path") or ""
    if not file_path.endswith(".md"):
        return 0
    cwd = data.get("cwd") or ""
    if not cwd or not within(Path(file_path), Path(cwd)):
        return 0
    text = tool_input.get("content") or tool_input.get("new_string") or ""
    draft = is_blog_draft(file_path)
    checks = CHECKS + DRAFT_CHECKS if draft else CHECKS

    findings = []
    for line in prose_lines(text):
        prose = INLINE_CODE.sub("", line)
        for pattern, label in checks:
            if pattern.search(prose):
                findings.append(f"- {label}: {line.strip()[:80]}")
    if not findings:
        return 0
    print(f"{file_path} に表記の規則に反する箇所があります。外部の文章を原文のまま引用した箇所を除き、修正してください。", file=sys.stderr)
    print("記号の規則は formatting.md にあります。", file=sys.stderr)
    if draft:
        print("語とひらがなの規則は technical-blog-writing スキルの「語と表記」にあります。", file=sys.stderr)
    for finding in findings[:10]:
        print(finding, file=sys.stderr)
    if len(findings) > 10:
        print(f"- ほか {len(findings) - 10} 件", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main())
