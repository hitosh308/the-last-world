# VSL-CI-01 CI 実行構成

着手点は PR #55 のマージコミット `10423b734bce111b05a921bec9bb35028ad2dd53`。同コミットの main CI が成功した。 [PR #55](https://github.com/hitosh308/the-last-world/pull/55) · [main CI](https://github.com/hitosh308/the-last-world/actions/runs/51949004490)

## 実行方法

通常 CI は main 宛ての PR の更新と main への push で実行する。PR では従来どおり GitHub が作るマージコミットを検証する。

完全 CI は同じワークフローを手動実行する。ワークフロー定義を読み込むブランチを `--ref` で選び、チェックアウトするコミットを40桁の `target_sha` で渡す。レビュー中は `codex/vsl-ci-01` を指定する。対象 SHA には、この構成で利用するテストスクリプトが含まれている必要がある。

```sh
gh workflow run proto-002.yml --ref codex/vsl-ci-01 -f target_sha=<40桁のコミットSHA>
```

## 従来の検証との対応

| 従来の検証 | 通常 CI | 完全 CI |
| --- | --- | --- |
| Linux・Windows のインポートと既存回帰 | 従来のジョブとテストを実行。Linux の Astera 契約、演出 fixture、正式 manifest がある状態での隔離検証を含む | 同左 |
| PROTO-007B/D 戦闘回帰とセーブ fixture | ネイティブ回帰、生成された fixture を使う Chromium battle-design | 同左 |
| Web 出力・PCK 同梱・フォント計測・G1 ZIP | 配布用 Web ジョブで従来の検証と ZIP の整合性確認 | 同左 |
| Chromium の探索、戦闘、育成、装備、ストーリー、町・会話・保存互換性 | smoke、lynx、story、equipment-design、PROTO-007C design | 同左 |
| VSL の UI・イベント・保存・復旧・従来版との分離 | integration、wide、compact の全3ジョブと IndexedDB/Godot 保存プローブ | 同左 |
| アステラ序章の通し試験 | 1120×704 DPR 1。勝利・成長、敗北・再戦・復旧、演出再試行、手動／自動保存の再起動ロードを含む | 同じ試験を含め、従来の3解像度×DPR 1/2 全6条件 |
| アステラ残り5条件の主要画面・入力 | 1024×768 DPR 1/2、1120×704 DPR 2、1920×1080 DPR 1/2 で、タイトル、冒頭 CG、対話、港、保存メニュー。論理幅・キャンバスの CSS サイズと実ピクセル・ボタン座標、キーボード移動、クリック、メニューによる移動抑止と復帰を検証 | 同じ短時間検証を通し試験の前半に組み込む |
| HORIZON 戦闘・戦闘リザルト（レビュー追加） | 全6条件で4人の戦闘表示と勝利リザルトを実描画・操作。HP/AP欄の4等分とコマンドの2列×3段を実測 | 同左。従来の6条件の通し試験も実行 |
| 起動ロゴ | 既存ネイティブ検証と配布 PCK 照合に加え、Chromium で6条件の配置・縦横比、タイトル移行、入力、再読込・保存枠確認遅延を検証 | 同左 |

配布用 Web、Astera 経路観測用 Web、VSL fixture 用 Web を用途別に一度ずつ生成する。各消費ジョブは同じランで払い出したアーティファクト ID を指定する。IndexedDB 保存プローブは独立した入口を持ち integration のみで生成する。テスト用 Web のビルドログは各生成ジョブの成果物に、シナリオの証跡は各ブラウザジョブの成果物に収録する。

既存のチェック名、権限と依存バージョンの固定、使用する Godot 配布物の SHA-512 照合を維持する。Linux 集約チェックは依存ジョブすべての結果が `success` の場合に合格する。Windows は従来どおり独立したチェックとして判定する。


## 戦闘とリザルトの証跡

UI-IMP-05 の4人用 fixture を既存の専用 Web エクスポートで一度生成し、全6ジョブで共有する。Chromium の実キャンバスで6条件の CSS サイズ・DPR、4人分の等幅 HP/AP カードとゲージ描画、6コマンドの座標と文字描画を検査する。キー操作で攻撃の対象選択と取消を行い、クリックで攻撃と対象を選ぶ。UI が発行した要求を fixture が受け、決定的な勝利投影を実際のリザルト画面に渡す。4人の成長行、成長詳細と戦利品の領域、勝利パネル、帰還ボタンを検査し、スクロールと帰還操作まで確認する。戦闘セッション・報酬確定・復旧の検証は従来のネイティブ回帰とアステラ通し試験で実行する。

各ランの `astera-g1-<解像度>-dpr<DPR>` 成果物に、`battle-layout/battle-4.png`、`result-4.png`、`layout.json` を保存する。PNG は Chromium の実ピクセル解像度。ファイルは条件別のディレクトリに収録する。

```sh
site="$(bash tests/vsl/ui/battle/build_evidence.sh)"
mkdir -p build/horizon-battle-web
cp "$site/"* build/horizon-battle-web/
npm ci --prefix scripts/browser
ASTERA_BATTLE_LAYOUT=1 node scripts/browser/astera-route.mjs
```

## 共有 Web の照合

各ビルドジョブはチェックアウトした `HEAD` が `TARGET_SHA` と一致することを確認し、用途と Web ディレクトリ内の全ファイルの SHA-256 をマニフェストに記録する。通常 CI の `TARGET_SHA` は push の SHA または PR の GitHub マージ SHA、完全 CI は入力された SHA。各消費ジョブは同一ラン内の生成ジョブが返すアーティファクト ID を使用し、固定済み download-artifact v8 で ZIP の SHA-256 不一致をエラーにする。展開後にもチェックアウト、用途、ファイル一覧と内容の SHA-256 が一致した場合にブラウザ検証へ進む。マニフェストと照合結果は各ランの成果物とジョブログに残る。

| 用途 | 出力 | 消費ジョブ |
| --- | --- | --- |
| `release` | `build/web` | 従来 Chromium、battle-design、VSL、publisher |
| `vsl-fixture` | `build/vsl-web` | VSL integration、wide、compact |
| `astera-verification` | `build/astera-browser-web` | Astera 全6条件、publisher |
| `horizon-battle-layout` | `build/horizon-battle-web` | Astera 全6条件の戦闘・リザルト |

配布用 PCK では従来の同梱検証がテスト専用ファイルの除外も確認する。正式 ZIP の検査と Godot 配布物の SHA-512 照合を継続する。

## 時間比較

GitHub Actions API の `run_started_at` から最終ジョブの `completed_at` までを実行時間とし、全ジョブの `completed_at − started_at` の合計を総ランナー時間とする。ランの待ち時間と課金上の OS 係数・丸めは含めない。変更後の実測とランへのリンクはレビュー PR に記載する。

基準の CI #51941732863 は19ジョブ成功、実行時間11分52秒、総ランナー時間66分02秒。1920×1080 DPR 2 のアステラジョブは11分30秒で、通し試験のステップが10分16秒を占める。 [基準ラン](https://github.com/hitosh308/the-last-world/actions/runs/51941732863)

初回の通常 CI は6分32秒。初回の完全 CI では1920×1080 DPR 2 が14分58秒で終了し、15分上限に近かった。完全 CI のアステラジョブは20分を上限とし、追加のレイアウト計測は短時間検証と同じ序盤に限定する。 [初回の通常 CI](https://github.com/hitosh308/the-last-world/actions/runs/51951472748) · [初回の完全 CI](https://github.com/hitosh308/the-last-world/actions/runs/51951481287)
