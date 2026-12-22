# 004Aの検証結果

保存済みCloud環境で取得した基準コミット `8ac90a4229df90cd06cd9ab5882129fafaa3f564` の独立チェックアウトを使用。Godot `4.8.stable.official.6b1d9928d`。

| 検証 | 結果 |
| --- | --- |
| 既存ヘッドレス `./scripts/check.sh` | **2,411件成功、失敗0**。探索・統合110件、戦闘ドメイン2,212件、戦闘UI89件 |
| Web `./scripts/check.sh web` | 成功。 `index.html`、`index.js`、`index.pck`、`index.wasm` を確認 |
| ローカルChromium 156.0.8078.79 | `npm --prefix scripts/browser run smoke` は2回ともReedmarchの下側街道の位置合わせ（`takeLowerRoad`）で停止。両回ともAshfordの移動・衝突・モーダル確認は通過。 `node scripts/browser/smoke.mjs` で既存のPROTO-001を個別実行し、全8移動キーを含め成功 |
| 基準コミットのGitHub Actions | Linuxのテスト・Web・ChromiumとWindows PowerShellテストが成功。 [mainの実行](https://github.com/hitosh308/the-last-world/actions/runs/50995797561) |
| 004AのGitHub Actions | PRの検証欄にPR対象コミットの実行結果を記録 |
| 004Aの文書・サンプル | 参照リンク、JSON構文・キー重複、カタログと状態のID整合性、報酬・ゲージ・リトライ例の値を検証 |

Cloud上の初回実行ではGodotのエディタ設定とnpmキャッシュの書き込み先が利用できなかったため、検証用ディレクトリに書き込み先を指定し、保存済みWebテンプレートを再利用した。Playwright管理のChromeの取得は配布ホストへのアクセス制限で失敗したため、ローカル検証は環境に既設のChromiumで実行した。

## MAINT-002への引継ぎ

既設Chromium 156.0.8078.79 と Node.js 24.22.3 の組み合わせで、`npm --prefix scripts/browser run smoke` の既存 `scripts/browser/exploration.mjs` 内 `takeLowerRoad` が2回同じ位置合わせで停止した。Reedmarchで坑道入口に向かう際に測定値が `31.8 → 6.8 → -17.2 → 6.8` px と推移し、その後は `6.8/-17.2` px 間を往復して10回の上限に達した。Ashfordの検証と個別起動したPROTO-001は成功。Playwright管理ブラウザを取得できなかったため、既設Chromiumでの観測値として扱う。調査時は測定した補正パルスとレンダーフレーム後の実移動量を対照し、同じWebビルドの `npm --prefix scripts/browser run smoke:road` で区間を切り出せる。既存ブラウザシナリオの変更はMAINT-002の範囲で判断する。

## PR #9 レビュー対応後の再確認

- `./scripts/check.sh` は2,411件成功・失敗0。 `./scripts/check.sh web` は成功し、出力4ファイルを確認した。
- サンプルのJSON構文・キー・参照に加え、専用ペアの判定、シンクロによる威力、ネイティブ技の習得条件、装備の再有効化、初期化と既存v1の4枠・控えの例を照合した。
- レビュー対応コミットのCI実行結果は [PR #9の検証欄](https://github.com/hitosh308/the-last-world/pull/9) に記載する。
