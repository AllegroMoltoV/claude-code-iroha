# GitHub の操作手順

利用可能な GitHub 連携の機能を確認する。必要な操作を提供していない場合は GitHub CLI を使う。以下の `OWNER/REPO` と番号は実際の対象に置き換える。操作に必要な権限がなければ未実施の範囲を伝える。

## 検索

`gh issue list --repo OWNER/REPO --state all --search 'in:title,body,comments "検索語"'` で、画面名・エラー原文・旧名称などを変えて検索する。取得上限に達した場合は期間で分けるなどして残りを調べる。既存の本文とコメントから、発生条件・期待結果・対象バージョンを比較する。解決済みの事象が再発した場合は元の Issue を参照し、再発した版と差分を明記する。

## 起票と更新

- 起票には `gh issue create --repo OWNER/REPO --title '題名' --body-file -` で文案を標準入力から渡せる。組織の Issue Type を利用する場合は対象の型を確認し、対応する連携機能や REST API を使う。同じ分類のラベルを重ねない。
- 更新直前に本文を再取得する。他者の編集と手元の変更を照合し、依頼箇所だけを反映した全文を `gh issue edit 123 --repo OWNER/REPO --body-file -` に渡す。ラベルだけの変更で本文を送らない。
- 書込み後に対象を再取得し、変更結果と URL を報告する。応答が途切れたら、検索や再取得で反映状況を調べる。結果が不明なまま再送しない。

## ラベル

`gh api --paginate repos/OWNER/REPO/labels` で全ページの名前・説明・色を調べ、同義のラベルを再利用する。新設の依頼があり、既存の分類で表せない場合に限り命名・配色を合わせて作成する。説明に適用条件を書く。例示の色や名前を共通の既定値にしない。

```sh
gh label create needs-triage --repo OWNER/REPO --color FBCA04 --description '再現条件の調査が必要な報告'
gh issue edit 123 --repo OWNER/REPO --add-label needs-triage
```

作成と付与は別の操作である。付与だけを依頼され、該当ラベルがなければ新設案を示す。`--force` による上書きやラベル一覧の一括置換を避ける。解除には対象名を指定した `--remove-label` を使う。

## 親子関係と依存関係

既存の親・子・依存先を確認し、二重登録や循環を避ける。複数の新規 Issue を結ぶ場合は、先に親や前提となる Issue を起票して実際の番号を取得する。

REST API では `gh api repos/OWNER/REPO/issues/456 --jq .id` で関連先の数値 ID を取得する。下表のパスを `repos/OWNER/REPO/issues/123/` に続ける。本文の値に Issue 番号や文字列を使わず、取得した整数を JSON で送る。

| 意図 | POST 先 | 本文のキーと値 |
| --- | --- | --- |
| #123 に子 #456 を追加 | `sub_issues` | `sub_issue_id` に子の ID |
| #456 が #123 の着手を妨げる | `dependencies/blocked_by` | `issue_id` に先行課題の ID |

同じパスの GET で登録先と方向を照合する。リンクを本文に記しただけの状態と GitHub 上の関係設定を区別する。
