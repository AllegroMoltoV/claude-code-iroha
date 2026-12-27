# claude-code-iroha

[![a11v lab](https://a11v.dev/badge.svg)](https://a11v.dev/my-claude-code-rules)

Claude Code で使用する開発ルール集です。調査と検証、伝え方、操作、言葉づかい、記録と置き場所、Markdown の体裁の規約と、プロジェクト初期セットアップの自動化をまとめています。

共通ルールを `~/.claude/rules/` へ配置します。`CLAUDE.md` の作成は不要です。

## 使い方

2 つのフェーズに分かれます。フェーズ 1 は機械ごとに 1 回、フェーズ 2 はプロジェクトごとです。

### フェーズ 1: グローバルの初回セットアップ

1. 本リポジトリを clone する
2. `~/.claude/settings.json` の `env` に `MY_CLAUDE_RULES` を設定する。値は clone した位置
3. `bash "${MY_CLAUDE_RULES}/scripts/bootstrap.sh" --global-only` を実行する
4. Beads でタスク管理をするなら `bash "${MY_CLAUDE_RULES}/scripts/setup-beads.sh"` も実行する
5. 規約をフックで守らせるなら `bash "${MY_CLAUDE_RULES}/scripts/setup-hooks.sh"` も実行する
6. Claude Code を再起動する

```json
{
  "env": {
    "MY_CLAUDE_RULES": "<clone した位置>"
  }
}
```

`--global-only` はルールとスキルを `~/.claude/` へ配置するだけで、プロジェクトには触りません。

`setup-beads.sh` は `bd` と `jq` を、`setup-hooks.sh` は `jq` と `python3` を必要とします。スクリプトはこれらを導入しません。未導入なら中止するので、導入方法は Claude Code に尋ねてください。

環境変数をシェルの設定ファイルではなく `settings.json` に書く理由は、Claude Code のツール呼び出しが非対話シェルで動くためです。`~/.bashrc` に書いても値が届かないことがあります。

### PC 固有ルールの追加

必要な場合だけ、その PC だけで使うルールを `~/.claude/rules/local.md` に書きます。Claude Code は `~/.claude/rules/` 配下の `.md` を利用者のグローバル指示として自動で読み込むため、共通ルールと同じように効きます。書式も共通ルールと同じで、`formatting.md` のように frontmatter で適用範囲を絞ることもできます。

```markdown
# この PC のルール

この PC でのみ使用するルールを記載します。
```

作成したら新しいセッションを開始してください。読み込みの状態は `/context` で確認できます。解除するときは、ファイルの削除、または別名への変更を行ってください。セットアップの再実行は不要です。

`local.md` は PC 固有ルール専用の名前として予約しています。配置スクリプトが対象にするのは、リポジトリの `rules/*.md` に対応するファイルと、v3.0.0 で廃止した 5 つの名前だけで、`local.md` は再実行しても変更しません。`teardown-beads.sh` も削除しません。リポジトリ側に `rules/local.md` があるとセットアップは中止します。

公開リポジトリの共通ルールへ PC 固有の内容を書いてはいけません。

### フェーズ 2: プロジェクトのセットアップ

1. プロジェクト用のフォルダを作る
2. 本リポジトリの `.prompts/INIT.md` をそのフォルダへコピーする
3. `INIT.md` に要件、前提と制約、完了の定義を書く
4. そのフォルダで Claude Code を起動し、`/project-bootstrap を使って .prompts/INIT.md を実行してください` と頼む

手順 2 と 3 は省略できます。その場合は、手順 4 で `/project-bootstrap で初期設定してください` と頼み、要件、前提と制約、完了の定義を添えてください。Claude Code が `INIT.md` を配置し、依頼文の内容を転記します。`INIT.md` が既にあるときは、記入済みの内容を優先します。

残りは Claude Code が行います。git の初期化、除外設定の追記、作業ディレクトリの作成、Beads の初期化、現状の調査、長期タスクの登録まで進み、不明点を `.prompts/QUESTIONS.md` に書いて回答を待ちます。

### 以前の版からの移行

v3.0.0 でルールのファイル構成を変えました。v2.30.0 以前を導入済みの PC では、次の手順で反映します。

1. 本リポジトリを新しい位置へ clone する。以前の clone とは git の履歴がつながらないため、`git pull` では更新できない
2. `~/.claude/settings.json` の `MY_CLAUDE_RULES` を、新しく clone した位置へ書き換える
3. 新しく clone した位置で `bash scripts/bootstrap.sh --global-only` を実行する
4. Beads のフックを導入済みなら `bash scripts/setup-beads.sh` を、規約フックを導入済みなら `bash scripts/setup-hooks.sh` を同じ位置で実行し、フックの登録先を付け替える
5. Claude Code を再起動する

v3.0.0 以降の以前の clone を使っている PC でも、手順は同じです。以前の clone は、手順を終えてから削除してください。

`bootstrap.sh` は共通ルールとスキルを配置し、廃止した 5 つの名前の配置を `~/.claude/rules/` から取り除きます。シンボリックリンクの環境でもコピーの環境でも手順は同じです。

反映後の `~/.claude/rules/` には、`communication.md`、`formatting.md`、`investigation.md`、`operation.md`、`placement.md`、`wording.md` と、作成済みであれば `local.md` が並びます。読み込みの状態は、新しいセッションの `/context` でも確認できます。

以前のファイルの内容は、次のように移動しました。

| 以前のファイル | 移動先 |
|---|---|
| `working-principles.md` | `investigation.md`、`communication.md`、`operation.md`、`wording.md`、`placement.md` |
| `project.md` | `investigation.md`、`operation.md`、`placement.md`、`formatting.md`。計画の作成と反証の手順は `project-planning` スキル |
| `testing.md` | `investigation.md`。テスト設計の 2 項目は `software-test` スキル |
| `beads.md` | `placement.md`。導入・離脱・同期の手順は `beads-setup` スキル |
| `documentation.md` | `wording.md`、`formatting.md` |

次の箇所は自動では変わらないため、該当する場合は手で直してください。

- `~/.claude/rules/local.md` や自作のスキルが以前のファイル名や節名を参照している場合は、上の表にしたがって書き換える
- `--with-project-rules` でプロジェクトの `.claude/rules/` へ複製した以前のルールは更新されない。残すと以前の版が新しいルールと並んで読み込まれるため、不要なら削除する
- シンボリックリンクの環境で、廃止した名前の実体ファイルが `~/.claude/rules/` に残っている場合、`bootstrap.sh` は警告だけを出す。不要なら削除する

以前の版を使っていたプロジェクトには、古いルールの複製や、以前のファイル名への参照が残っていることがあります。プロジェクトごとに、そのフォルダで Claude Code を起動し、`/project-bootstrap でルールの更新に対応してください` と頼んでください。Claude Code が痕跡を検出し、種類ごとに直します。依頼者の判断が要るものは、内訳を示して指示を待ちます。

検出だけを行うときは、プロジェクトのフォルダで次を実行します。プロジェクトへは何も書き込みません。

```bash
bash "${MY_CLAUDE_RULES}/scripts/detect-legacy.sh"
```

検出する対象は次のとおりです。

| 対象 | 出力 |
|---|---|
| プロジェクトの `.claude/rules/` にある以前の名前のルール。内容が過去の版と一致することの判定を添える | `[warn]` |
| `CLAUDE.md`、`AGENTS.md`、`CLAUDE.local.md`、プロジェクト固有のルールにある、以前のファイル名への参照 | `[warn]` |
| v2.30.0 で改名した `.prompts/DRAFT` | `[warn]` |
| v2.28.0 で廃止した `docs/reports` と `docs/logs`。追跡しているファイルの件数と、このパスを参照するファイルの件数を添える | `[ask ]` |
| `handoff.md` | `[ask ]` |

## 内容物

| パス | 内容 |
|---|---|
| `rules/` | 開発ルール 6 ファイル。調査と検証、伝え方、操作、言葉づかい、記録と置き場所、Markdown の体裁 |
| `skills/project-terminology/` | 製品名・リポジトリ名・公開表示名を決めるとき、概念を命名・改名するとき、同義語を整理するとき、既存の用語を文書や画面に使うときに参照する |
| `skills/ui-writing/` | 画面、ボタン、メニュー、通知、エラー、入力欄の文言や文案を作成・変更するときに使う |
| `skills/documentation/` | README、仕様書、設計書、操作手順の作成・更新、docs の整理、実装と文書の不一致を扱う |
| `skills/decision-recording/` | 製品の決定や暫定値を記録するとき、試行終了や期限到達時、未決事項のある作業の再開時に使う |
| `skills/orchestrator/` | 許可された委譲、並列作業、成果物の確認、中断後の再開に使う |
| `skills/project-planning/` | 計画の作成、保存、反証、見直し、承認の手順のスキル |
| `skills/beads-setup/` | Beads の導入・離脱・同期の手順のスキル |
| `skills/project-bootstrap/` | プロジェクト初期セットアップのスキル |
| `skills/technical-blog-writing/` | 技術ブログの執筆戦略、初稿、改稿、校正のスキル。日本語の記法は `wording.md` と `formatting.md` にしたがう |
| `skills/github-issues/` | GitHub Issue の調査、文案作成、起票、更新、ラベルと課題間の関係、完了判定のスキル。GitHub 公式のスキルを改変したもので、公式のスキルを別に導入する必要はない |
| `skills/software-test/` | シナリオテストと利用者による評価の分担、テストを書く範囲と書かない範囲、アクセス権限のテストの書き方、フィクスチャの仮名、テストランナーの移行の確かめ方のスキル |
| `scripts/` | 配置、Beads と規約フックの導入、検証、取り消しのスクリプト |
| `.prompts/INIT.md` | プロジェクトの入口となる要件シート |
| `exclude` | `.git/info/exclude` の参照用コピー |
| `.gitattributes` | スクリプトと Markdown の改行を LF に固定 |

`rules/` の各ファイルは、主題を表す名詞 1 語を名前にし、1 つの主題だけを扱います。

| ファイル | 主題 | 読み込まれる時点 |
|---|---|---|
| `investigation.md` | 調査と検証 | 毎セッション |
| `communication.md` | 伝え方 | 毎セッション |
| `operation.md` | 外部と履歴に残る操作 | 毎セッション |
| `wording.md` | すべての出力の言葉づかい | 毎セッション |
| `placement.md` | 記録と置き場所。Beads の運用を含む | 毎セッション |
| `formatting.md` | Markdown の体裁 | Markdown を読み書きするとき |

各ファイルは H1 見出しと導入文を置き、節ごとに H2 見出しを置きます。規則は 1 項目あたり規則 1 文と理由 1 文までの箇条書きで書きます。1 ファイルは 200 行未満に収めます。Claude Code の公式ドキュメントが、これを超えると遵守が下がりうるとしているためです。

`formatting.md` の frontmatter は、この規約を `**/*.md` にだけ適用するための意図的な設定です。ターミナル応答やコミットメッセージを含むすべての出力に適用する言葉づかいは、`wording.md` に置いています。

`rules/` に `README.md` を置いてはいけません。`bootstrap.sh` が `rules/*.md` を配置対象にするため、ルールとして読み込まれます。

`scripts/` の内訳は次のとおりです。導入用のスクリプトは POSIX シェルで動き、何度実行しても結果が変わりません。フック本体は、引用符を含むコマンドや Markdown を正確に字句へ分けるため Python で書いています。

| ファイル | 用途 |
|---|---|
| `bootstrap.sh` | ルールとスキルの配置、プロジェクトの初期化 |
| `detect-legacy.sh` | 以前の版がプロジェクトに残した痕跡の検出。何も書き込まない |
| `lib/rules.sh` | 配置の共通処理。シンボリックリンクの可否を実測して切り替える |
| `setup-beads.sh` | Beads のフックを `~/.claude/settings.json` へ追加 |
| `teardown-beads.sh` | Beads の導入を取り消す |
| `verify-skills.sh` | 隔離環境でスキルの配置、更新、競合時の保護と表示を検証する |
| `verify-beads.sh` | Beads の動作を検証する |
| `beads-session-start.sh` | 永続メモリと課題の一覧を渡す SessionStart フック |
| `beads-stop-nudge.sh` | 記録漏れを促す Stop フック |
| `setup-hooks.sh` | 規約フックを `~/.claude/settings.json` へ追加 |
| `hooks/md-lint.py` | Markdown の全角かっこ・全角コロンと、日本語に隣接するダブルクオートを指摘する PostToolUse フック。ブログの原稿では、置き換える語とひらがなで書く語も指摘する |

## 配置の基準

内容物の置き場所は、読み込まれる時点で決めます。

| 置き場所 | 読み込まれる時点 | 置くもの |
|---|---|---|
| `rules/` の `paths` を持たないファイル | 毎セッション。コンテキスト圧縮のあとも再注入される | 必要な場面を Claude が自分では認識できない規則と、見落とすと取り返しがつかない規則 |
| `rules/` の `paths` を持つファイル | 該当するファイルを読み書きするとき。圧縮で失われ、次に該当するファイルを扱うまで戻らない | ファイルの種類で決まる体裁 |
| `skills/` | description に合う作業のとき。description だけは毎ターン読み込まれる | 必要になる場面を Claude が認識できる手順 |
| `scripts/` | 実行したとき | 判断が残らない手順と、字句で判定できる規則のフック |
| `README.md` | 人が読むとき | 目的、使い方、規則の理由の説明、更新履歴 |
| `~/.claude/rules/local.md` | 毎セッション | その PC だけの事実と規約 |

毎セッション読み込むルールに置くものは、思考の癖、判断の基準、すべての出力の言葉づかい、外部への書き込みや破壊的操作の安全、記録の規律です。新しい規則は、それを守る場面の主題に合うファイルへ置きます。

手順をスキルへ移すときは、場面、スキルの名前、守るべき禁止事項をルールに残します。スキルが読み込まれなかった場面でも、禁止事項を働かせるためです。100 文字前後の小さな規則はスキルへ移しません。description が毎ターン読み込まれるため、常時の負担が減らないからです。

外部の資料を取り込むときは、すべての作業に通じる考え方ならルールへ、特定の作業の手順ならスキルへ置きます。既存の規則と重なる内容は取り込まず、要点を既存の規則と同じ文体で書き起こし、取り込み元を「参考」に記します。

Beads、`bd remember`、ルールファイル、`local.md` への記録の振り分けは、`placement.md` の「決定と知見の置き場所」が定めます。

## 補足

配置はシンボリックリンクです。原本を編集すれば即座に反映されます。既存のリンクの向き先が違う場合は現在のリポジトリへ付け替えます。

シンボリックリンクを作れない環境では自動的にコピーになります。その場合は上流の更新が自動では届かないため、`git pull` のあとに `bootstrap.sh --global-only` を再実行してください。内容が異なるファイルは原本の内容で上書きされます。したがって `~/.claude/rules/` にある共通ルールを直接編集しても次回の実行で失われます。上書きの対象はリポジトリの `rules/*.md` に対応するファイルだけで、`local.md` のような管理外のファイルは触りません。

`bootstrap.sh` の出力とログでスキル名ごとに結果を確認できます。`[run ]` はリンクの作成、コピーの新規配置または更新を示します。`[skip]` は既存のリンク先またはコピーの内容が原本に一致した印です。`[fail]` が出たら、照合時の競合と配置中の失敗をメッセージで区別し、対象の配置先を確認してください。

スキルは `skills/` 配下のディレクトリと同じ名前で `~/.claude/skills/` へ配置します。配置の前に全件を照合します。別の原本へのリンク、リンク切れ、管理外の実体、編集済みのコピーを検出すると処理を中止します。コピーの照合にはGitと `~/.claude/.iroha-skills/` の記録を使います。記録のない旧版では、更新前の配布内容に一致するコピーだけを引き継ぎます。競合した場合は内容と参照先を調べ、必要な資産を別名で退避してから再実行してください。

シェルが使えない環境では手動で配置できます。`rules/` のファイルを `~/.claude/rules/` へ、`.prompts/INIT.md` をプロジェクトへコピーし、`.git/info/exclude` に `exclude` の各行を追記してください。追記であって置き換えではありません。

`--with-project-rules` は使わないでください。プロジェクトの `.claude/rules/` へ実体をコピーする機能ですが、上流の更新に追随せず、`~/.claude/rules/` と二重に読み込まれます。コピーした複製は、ルール集を更新したあと `detect-legacy.sh` が以前の版の痕跡として検出します。

Beads の取り消しは `teardown-beads.sh --restore` です。運用ルールの `placement.md` は、Beads を使わないプロジェクトの規約も収めているため削除しません。`settings.json` をバックアップから復元し、`bd` が `CLAUDE.md` へ追記した管理ブロックも取り除きます。匿名利用統計は自動では戻しません。`bd` 本体と各リポジトリの `.beads/` も削除しません。

SessionStart のフックは、`bd prime` の定型文、永続メモリ、課題の一覧の 3 件に分けて登録します。Claude Code がフックの出力を 1 件につき 10,000 文字で制限し、超えた出力の先頭だけを文脈に入れるためです。永続メモリだけで上限を超えるリポジトリでは、本文の代わりにキーの一覧を渡します。入り切らないキーは件数で示します。データベースのロックなどで読み込めないときは再試行し、読み込めなければその事実と手動で読むコマンドを Claude に伝えます。再試行の時間は `BD_SESSION_START_RETRY_SEC` で変えられます。

Stop フックは応答の終了を止めません。`decision: block` を返しますが、Claude Code 2.1.224 ではこれが提案として扱われます。記録を強制する仕組みではなく、記録漏れに気づかせる仕組みです。発火の間隔は `BD_STOP_STALE_SEC` と `BD_STOP_COOLDOWN_SEC` で変えられます。

規約フックが扱うのは、字句で確実に判定できる規則だけです。`md-lint.py` は書き込みを取り消さず、違反の箇所を Claude へ返して修正させます。検査するのは作業中のディレクトリの配下にある `.md` だけで、フロントマターとコードは除きます。`.appendix/BLOGS/` の配下にある `*-draft.md` では、`technical-blog-writing` スキルの「語と表記」が定める、置き換える語とひらがなで書く語も検査します。「付く」と「合う」は、直前が行頭・助詞・読点・空白のものだけを検査します。「受け付ける」のような複合語は、単独の動詞と同じ扱いにしてよいことを字句では判定できないためです。

固定化の条件を絞っている理由を、規約の本文から外してここに置いています。1 回うまくいっただけの手順は、成功した条件がまだ分かっていません。判断が残らない部分をスクリプトや 1 つのコマンドにまとめると、推論とツール呼び出しの往復ごと減らせるため、削減幅が最も大きくなります。スキルは呼び出したときにだけ読み込まれるため、常時注入される場所に手順を置くより安く済みます。前提の変わった近道は毎回の手戻りを生むため、2 回続けて動かなくなったものは直すか捨てます。

## 参考

- [millwright-labs/minto-pyramid-skill](https://github.com/millwright-labs/minto-pyramid-skill): MIT License。`communication.md` の「結論、理由、根拠の順に組み立てる」は、コミット 49d1f58 時点のこのスキルの要点を書き起こしたものです
- [github/awesome-copilot の github-issues](https://github.com/github/awesome-copilot/tree/ff621dadd3b03a0494ee6cc1ed6a51972288839f/skills/github-issues): MIT License。`skills/github-issues/` は、このスキルの操作手順とテンプレートを改変したものです。配布条件は [skills/github-issues/LICENSE](skills/github-issues/LICENSE) を参照してください

## ライセンス

MIT License。詳細は [LICENSE](LICENSE) を参照してください。

## 更新履歴

各版の詳細は [リリース](https://github.com/AllegroMoltoV/claude-code-iroha/releases) を参照してください。

| バージョン | 日付 | 内容 |
|---|---|---|
| v3.8.0 | 2026-12-27 | 利用者が通常の操作で目的を達成できることを確かめるシナリオテストの手順を加えた。正式名称の決め方、外部のスキルや素材の選定条件、依頼者に求める事項の範囲を定めた。`INIT.md` のコピーと記入を省いて初期設定を依頼できるようにした |
| v3.7.0 | 2026-12-24 | 相談と訂正、操作の拒否、画像と PDF の確認に関する規則を改めた。`orchestrator` を追加し、スキルごとに配置結果を表示するようにした |
| v3.6.0 | 2026-12-24 | 用語、画面文案、文書、決定記録のスキルを追加し、管理外の同名スキルと編集済みのコピーを保護した |
| v3.5.2 | 2026-12-22 | 永続メモリが多いリポジトリやデータベースのロック中に、永続メモリがセッションへ渡らない不具合を直した。SessionStart のフックを 3 件に分け、読み込みの再試行と失敗の通知を加えた。Beads のフックを導入済みの PC では `setup-beads.sh` の再実行が必要である |
| v3.5.1 | 2026-12-22 | `software-test` スキルの「フィクスチャの仮名」を、`example-user` のような中立な名前を使う規則へ改めた |
| v3.5.0 | 2026-12-22 | リポジトリを `claude-code-iroha` として作り直した。Codex 版 v1.28.0 の内容を取り込み、GitHub Issue の調査から完了判定までを扱う `github-issues` スキルを追加した。`technical-blog-writing` スキルでは、執筆戦略、検証の目的・条件・結果・判断の接続、提出前の照合を改めた。`wording.md` に「改稿では指示と条件を保つ」を追加し、`formatting.md` の構成の規則を、読み手が最初の判断に必要とする情報を先に置く形へ改めた。`detect-legacy.sh` は、過去の版との一致を同梱のハッシュの一覧で判定する。以前の clone を使っている PC では「以前の版からの移行」の手順が必要である |

---

<img src="https://raw.githubusercontent.com/AllegroMoltoV/a11v-dev/main/site/assets/logo-on-light.svg#gh-light-mode-only" alt="a11v lab" width="120"><img src="https://raw.githubusercontent.com/AllegroMoltoV/a11v-dev/main/site/assets/logo-on-dark.svg#gh-dark-mode-only" alt="a11v lab" width="120">

by [a11v lab](https://a11v.dev/my-claude-code-rules).

a11v lab のロゴは、このリポジトリのライセンスの対象外です。 / The a11v lab logo is not covered by this repository's license.
