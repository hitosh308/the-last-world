# MAINT-004 GitHub Actions CI 高速化

基準は `main` の `8d4ae0d02cb1b05fdbed8a40e3f95f409f352436`。比較には同コミットの [GitHub Actions 51431026506](https://github.com/hitosh308/the-last-world/actions/runs/51431026506) を使用した。

## 実行構成

- Windows 自動テスト、Linux 自動テスト、Linux 戦闘演出回帰、Web エクスポートの4ジョブが独立して開始する。Godot は既存の SHA-512 照合と固定バージョン確認を通す。
- Chromium の5ジョブは Web ジョブが出力したアーティファクト ID から同じビルドを取得する。`smoke:battle-design` は既存の Linux 戦闘演出回帰が生成する `proto-007b-preboss.json` と `proto-007d-road.json` も使うため、このジョブだけが戦闘演出回帰の完了を待つ。ソースを取得する全ジョブで `github.sha` を明示する。PR では GitHub が生成したマージコミットが検証対象になる。
- `smoke`、`smoke:lynx`、`smoke:story`、`smoke:battle-design` はそれぞれ専用のランナーで実行する。`smoke:equipment` と `smoke:design` は5台目で順次実行し、装備検証が失敗しても街・会話・セーブ互換性の検証を実行する。マトリクスの `fail-fast` は無効。
- Playwright の Chromium 配布ファイルを Ubuntu バージョン、OS、CPU アーキテクチャ、`scripts/browser/package-lock.json` のハッシュでキャッシュする。全ジョブで `npm ci` と `playwright install --with-deps chromium` を実行し、初回の保存は `smoke` ジョブが担当する。PR のキャッシュは同じ PR の再実行で再利用できる。

## チェックと成果物

従来の `Windows PowerShell import and tests` と `Linux import, tests and Web browser` を維持する。Linux 側の既存名は集約ジョブで使い、Linux 自動テスト、戦闘演出回帰、Web ビルド、Chromium 全件が成功した場合に通過する。GitHub API で取得した `main` のブランチ情報は `protected: false` で、ブランチルールと必須チェックの一覧は空だった。

Actions の実行ページで **Artifacts → proto-002-web** を選択する。CLI で取得する場合は次のとおり。

```sh
gh run download <run-id> -n proto-002-web -D build
```

ZIP の `web/` に Web エクスポート、`browser-smoke/` にブラウザのスクリーンショットと計測結果が入る。ルートに Linux の `import.log` と `tests-*.log`、Web の `export-web.log`、戦闘演出のセーブ2件と `import-battle-fixtures.log`、Chromium の `http-*.log` と `browser-*.log` を保存する。装備と街・会話の HTTP ログは同じ `http-equipment-design.log` に入る。失敗時はその時点までに生成したファイルを保存する。各ジョブ分は `proto-002-part-*` でも取得できる。

同じ実行を再実行すると、再実行対象のジョブがアップロードした同名アーティファクトは最新のものに置き換わる。

## 計測方法

GitHub Actions API の UTC タイムスタンプを秒単位で集計する。全体の経過時間は各試行の `run_started_at` から試行の完了時刻 `updated_at` まで。ジョブ所要時間は `completed_at - started_at`、ランナー起動待ちは `started_at - created_at`。依存ジョブが完了するまでの時間はランナー起動待ちに含めない。総ランナー使用時間は全ジョブの所要時間の合計で、課金用の丸めや OS ごとの倍率は含めない。

## 計測結果

比較対象の2回は同じ PR ヘッド `1b25fbf91e1055cade7c2bb6840cd4d3b5371af3` で実行した。チェックアウトのログでは各ソース取得ジョブが同じ PR マージコミット `a2b876818e6927fc5bc101cf8c49e0f4dd47b543` を使用したことを確認した。

| 実行 | 結果 | 全体の経過時間 | 起動待ち合計 | 総ランナー使用時間 | 基準比の経過時間短縮率 |
| --- | --- | ---: | ---: | ---: | ---: |
| [基準](https://github.com/hitosh308/the-last-world/actions/runs/51431026506) | 成功 | 12分17秒 | 6秒 | 13分23秒 | — |
| [初回](https://github.com/hitosh308/the-last-world/actions/runs/51478066541/attempts/1) | 成功 | 4分43秒 | 34秒 | 16分51秒 | 61.6% |
| [キャッシュ再利用](https://github.com/hitosh308/the-last-world/actions/runs/51478066541/attempts/2) | 戦闘レイアウトで失敗 | 4分01秒 | 34秒 | 15分16秒 | 67.3%（失敗終了まで） |

各セルは **ジョブ所要秒数 / 起動待ち秒数**。

| ジョブ | 基準 | 初回 | キャッシュ再利用 |
| --- | ---: | ---: | ---: |
| Windows PowerShell import and tests | 71 / 3 | 66 / 4 | 66 / 3 |
| Linux import, tests and Web browser | 732 / 3 | 11 / 3 | 8 / 3 |
| Linux import and tests | — | 58 / 4 | 59 / 3 |
| Linux battle regressions and fixtures | — | 95 / 4 | 86 / 3 |
| Web build | — | 26 / 5 | 20 / 3 |
| Chromium (smoke) | — | 233 / 2 | 200 / 4 |
| Chromium (lynx) | — | 124 / 3 | 130 / 4 |
| Chromium (story) | — | 140 / 3 | 171 / 4 |
| Chromium (battle-design) | — | 166 / 3 | 79 / 3（失敗） |
| Chromium (equipment-design) | — | 92 / 3 | 97 / 4 |

初回のボトルネックは Web ビルド後の `smoke`。ジョブは233秒で、そのうちブラウザ検証は196秒だった。戦闘レイアウトは戦闘演出回帰を待つが、初回では `smoke` より先に完了した。

初回は4ジョブがキャッシュなしで開始し、戦闘レイアウトは同じ実行中に `smoke` が保存したキャッシュを復元した。再実行では全5ジョブが復元した。Chromium 5ジョブの準備ステップの合計は136秒から105秒に減少した。復元・保存と npm・Playwright・システム依存関係のインストールを含む。キャッシュは約322 MBで、`smoke` の準備は29秒から18秒に減少した。ワークフロー全体の経過時間には検証自体の所要時間と失敗終了も含まれる。

## 失敗時の動作

分割直後の CI で、戦闘レイアウト検証がセーブ未取得により終了コード 1 で失敗した。他の5種類の Chromium 検証、Windows、Linux、Web は成功した。集約ジョブは `proto-002-web` のアップロード後に Chromium の失敗を報告し、ワークフロー全体は `failure` で終了した。この実行で見つかった依存は、既存回帰で生成したセーブ2件の受け渡しを追加して解消した。 [失敗時の実行](https://github.com/hitosh308/the-last-world/actions/runs/51477497923)

キャッシュ再利用時は、坑道の番人戦でミラが先に行動し、ブラウザ検証がローワンの「炎の弧」を待ってタイムアウトした。戦闘の行動順には既存の乱数が使われる。初回の同ジョブも同じ Chromium キャッシュを復元して成功した。再利用時も他の5種類の Chromium 検証、Windows、Linux、Web は成功し、最終チェックは失敗した。スクリーンショットは ZIP の `browser-smoke/proto-007d/failure.png` に入っている。 [キャッシュ再利用時の診断 ZIP](https://github.com/hitosh308/the-last-world/actions/runs/51478066541/artifacts/17724177602)

## PROTO-008 統合

PROTO-008 のマージコミット `14be9f354812f5a5a374e8d15fdb96f903a3f88f` を `feature/maint-004` に取り込んだ。統合後の確認結果は PR の Checks を参照。 [MAINT-004 レビュー PR](https://github.com/hitosh308/the-last-world/pull/30/checks)
