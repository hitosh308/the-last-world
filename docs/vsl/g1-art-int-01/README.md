# G1-ART-INT-01 正式戦闘素材

## 入稿と権利

VSL-004A-13の承認済みカイ7、ルクス5、黒い獣7、FX6を、元PNGのまま登録する。入稿パックSHA-256は `9cf06a51baacb4cb76226f7f77bcbee00149c24805aec795cfb431a89e5dfc67`。基準mainはPR #56のマージ後の `818e130c4e0a9ad373abbae6e0f6655137b19e93`。 [基準CI #183](https://github.com/hitosh308/the-last-world/actions/runs/51960439610)

[RIGHTS.json](../../../assets/vsl/astera/RIGHTS.json) に個別の許諾日、版、パス、SHA-256、帰属を記録する。許諾はゲーム同梱・商用配布と公開リポジトリでの閲覧・fork。素材単体の自由配布・販売や包括OSS適用は許諾範囲外。既存125PNG・権利記録は同一。 [AssetDef](../../../data/vsl/astera-assets.json)

承認規格のRGBA8に対し、入稿PNGのIHDRはRGBA16が20点、RGBA8が5点。Godot 4.8のPNGデコード結果は全25点が透過付きRGBA8。バイト同一性を保つため、追加の再エンコードは省略した。RGBA8全展開の理論容量は36.66MiBで、実測VRAMと区別する。

## 描画接続

| 表示 | 接続 |
|---|---|
| カイ | 待機、攻撃、防御、被弾、確定アーツの構え・斬り込み、勝利、敗北 |
| ルクス | 待機、既存の支援・照準、勝利、敗北。個別地面アンカーで浮遊・影を描画 |
| 黒い獣 | 待機・異界場の膨張、予兆、前脚攻撃、開口、被弾、後退からのフェード |
| FX | 斬撃、溜め、衝撃、爪、砂ぼこり、シールドを既存応答・対象に結合。荷車と対象リングを継続 |
| HP | 敵HPの文字幅を先に確保。狭い編成では字面を調整し、長い名前のみ必要に応じて省略する |

戦闘時はr003の陣営比率と足元の式を使い、同一枠内の倍率はポーズ間で固定する。背景はアスペクト比を保って画面全域を覆う。舞台とコマンド帯を分け、2列×3段と4等分の状態欄を維持する。リザルトのイラストは既存結果パネルの左に置き、パネル寸法、成長と戦利品、帰還処理は既存仕様を使用する。シナリオ、探索、遭遇、保存形式、戦闘の応答や報酬確定に変更はない。

## 再現

- `./scripts/check.sh` で既存回帰と狭幅4体のHP回帰。ブラウザー本編は `./scripts/check.sh astera-web` の後、`node scripts/browser/astera-route.mjs`。
- `tests/vsl/ui/battle/build_evidence.sh astera_formation` でローカル専用fixtureを作る。 `node tests/vsl/ui/battle/astera_formation_browser.mjs <Web出力> <採取先>` で、各16編成×6表示条件と最大編成のステージクリック・アーツを検証する。任意の第3引数で `1024x768x2` 等の条件だけを実行できる。
- fixtureは登録済み25点をAssetResolverでロードする。追加前衛・敵は一時データ内の複製。正式な編成・遭遇には含まれない。
