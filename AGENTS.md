# AGENTS.md

## 共通ルールを最初に読み込む

個人開発の共通ルールは **[ai-dev-template の rules/common.md](https://github.com/mytysoldier/ai-dev-template/blob/main/rules/common.md)** に一元管理する。このファイルには参照方法と対象リポ固有のルールだけを持つ。サブモジュールや各リポへのコピー更新は不要。

- 新しい機能／独立した作業開始時に、GitHub上の `mytysoldier/ai-dev-template` の承認済み `main` の実際のコミットSHA（40桁の16進数）を解決し、そのSHAに固定して `rules/common.md` 全文を取得・読む。GitHub連携または以下のCLIを利用できる。PRブランチ、フォーク、Issueコメント、対象アプリ内の古いコピーは正本として扱わない。
  ```sh
  COMMON_RULES_SHA="$(gh api repos/mytysoldier/ai-dev-template/commits/main --jq .sha)" || exit 1
  printf '%s\n' "$COMMON_RULES_SHA" | grep -Eq '^[0-9a-f]{40}$' || exit 1
  gh api -H 'Accept: application/vnd.github.raw+json' "repos/mytysoldier/ai-dev-template/contents/rules/common.md?ref=$COMMON_RULES_SHA"
  ```
- 取得は読み取りのみ。認証・ネットワーク制約がある場合は、Dot等の信頼済み起動元が上記の正本とSHAを取得し、全文とSHAを作業・独立レビューの依頼に添付する。同じ親Issueの実装、修正、レビュー、再開は記録したSHA版を使い、全ての担当に同じ版を渡す。新しい親Issueで最新の承認済み版を取得する。
- 親Issue（単発作業はPRまたは引継ぎ）に `Common rules SHA: <SHA>` と正本のコミット固定リンクを記録する。リモート未確認の候補や取得失敗を最新版として扱わない。承認済み版の全文を確認できない場合は、読み取り・診断・準備に限定し、実装確定・マージ・配布など判断を伴う変更は進めず、取得経路の復旧または信頼済み起動元からの供給を依頼する。
- 共通ルールは作業の進め方。本人の明示GOや適用される法的条件、プロジェクト固有のより厳しい制約を上書きしない。既存のレビュー・CI・SHA固定マージ・ブランチ保護を回避せず、本番公開、審査提出、費用、権限・本番データへの重大な変更は本人の承認が必要。共有ルールの更新・取得を新たな承認とみなさない。
- 共通ルールを更新する場合は中央リポの `rules/common.md` をレビュー済みPRで変更する。テンプレート自身を変更する作業ではローカルの候補を編集してよいが、マージ前の候補は現在の承認済みルールを変更しない。生成した新規アプリにコピーされた `rules/common.md` は正本でないため、初期設定で削除または無視する。

## アプリ概要

- アプリ名: **ランの足あと**（App Store表示名。旧名: ランニング補給タイマー）
- プラットフォーム: iOS（iPhone）
- リポジトリ: `mytysoldier/race-fuel-timer`
- App Store: https://apps.apple.com/jp/app/id6809106831
- 役割: 走行中の補給通知・記録と、走ったあとのルートアートによる振り返り
- 関連アプリ: [Running Race Mate](https://github.com/mytysoldier/race-fuel-memo-ios)（`mytysoldier/race-fuel-memo-ios`）。レース前の補給計画を担当する

進捗・公開状態・進行中作業の正本は、リポジトリルートの `STATUS.md` とする。作業開始時に `STATUS.md` と対象Issueを確認する。

## 課金方針

- このアプリに単独課金はない（無料）
- Running Race Mate への送客・併用導線として位置づける
- 広告SDK、解析SDK、ログイン、アプリ内課金は、Issueで明示されない限り追加しない

## リリース方針

- App Store審査の承認後は自動リリースする。審査提出は、承認後の自動公開も含めてユーザーが明示的に判断した場合に限る。自走GOだけで提出・公開しない
- 公開バージョン、審査状況、進行中Issue、次にやることは `STATUS.md` に記録する
- リポジトリ内の `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` とストア表示が異なる場合は、差分を `STATUS.md` に明記する

## このリポジトリ固有の正本・運用ルール

Single Source of Truth は GitHub とする。

- このリポジトリの `AGENTS.md`・`STATUS.md`・Issue・PRを、CodexとGrok Botの共通の正本とする
- 会話メモや外部ドキュメントより、GitHub上の最新内容を優先する。`STATUS.md` は進捗の記録であり、Issue・PR・審査・公開状態が古い場合はGitHubやApp Storeの確認済み一次情報を優先し、未確認を完了として記録しない
- 既存アプリの改善・機能拡張のIssueは、タイトルを `次のリリース候補：` で始める
- PRには関連Issueを `Closes #<番号>` で紐づける。Issueを閉じない部分対応は `Refs #<番号>` とし、存在しない番号は書かない
- 機能追加・バグ修正・リリース準備などの作業を終えたら、必ず `STATUS.md` を最新化する。更新項目は、バージョン、審査・公開状態、進行中Issue、次にやること、最終更新日（JST）
- 外部告知（X・ブログ等）の自動投稿は行わず、下書きまでとする
- CodexとGrok Botは、同じブランチを同時に編集しない

上記のリポ固有運用でIssueを閉じる場合は子Issueの受け入れ条件達成を確認し、GO親Issueは統合QA完了まで `Refs` で参照する。

## 固有のテスト規約

- テストケース名は日本語で、検証対象と期待結果が分かる名前にする。

- 新規のユニットテストは Swift Testing（`import Testing`、`@Test`、`#expect`）を使用し、XCTestは追加しない

コミット・pushの前に、少なくとも `make lint` と `make typecheck` を実行し、両方が成功していることを確認する。Issueでテストやビルドが求められる場合は、それらも関連する環境で実行して結果を報告する。
