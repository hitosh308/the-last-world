# BGM-006-PREP 検証結果

基準は実装前に確認した最新の `main`、`c56d89fa1ea7125ad6f59b5ebca585ae83623fb4`。同じSHAの既存CIは22ジョブすべて成功。 [main CI #201](https://github.com/hitosh308/the-last-world/actions/runs/52034349888)

## 実測

Godot 4.8.stable.official.6b1d9928d、Linux、Chromium 156.0.8078.79で確認。

| 検証 | 結果 |
| --- | --- |
| 音響基盤の独立ネイティブテスト | 61件成功。素材ID解決、欠落、48 kHzとPCM形式、WAVとVorbisのループ設定と実ミキサーの折り返し、フェード中の再切替・停止、4カテゴリの音量、同時発音と再トリガー上限、実際の単発音終了、古い再生要求と終了通知の破棄を検証。 |
| 音響基盤の独立Webテスト | Chromiumで初回操作前のAudioContext停止、合成マウス操作で解除されないこと、実クリックと実キー入力の各経路でAudioContextが動き、最新のBGMと環境音だけの再生位置が進むことを検証。 |
| 既存プロトタイプとVSLのネイティブ回帰 | `./scripts/check.sh` 成功。既存の戦闘・探索・イベント・セーブ・起動・UIの回帰を実行。 |
| Astera G1のネイティブ回帰 | Astera 02の109件、G1契約35件、Astera演出185件、正式経路の起動プローブ成功。 |
| 配布用Webの回帰 | Webエクスポートと既存の配布PCK検査に成功。VSLテストと観測スクリプトの除外を検査。 |
| Astera G1のWeb回帰 | Chromiumの1120×704／DPR 1で既存ルートを完走。敗北、保存地点からの復旧、勝利、演出の再試行とオート・手動両方の保存枠の再ロードを検証。 |

独立テストではメモリ上の無音WAVと、検証時に生成する1秒の無音Vorbisを使用。生成物の出力先はGit対象外の `build/`。正式音源での試聴は素材承認後の接続時に行う。

## 再現手順

リポジトリで指定されているGodot本体と、Webの検証にはGodot Webエクスポートテンプレートを用意する。独立ネイティブテストにはlibvorbis対応のFFmpeg、ブラウザーテストにはNode.jsとPlaywrightのChromiumまたは既設Chromiumが必要。

```sh
tests/vsl/audio/check.sh
npm ci --prefix scripts/browser
BROWSER_EXECUTABLE=/usr/bin/chromium tests/vsl/audio/check_web.sh

./scripts/check.sh
./scripts/check-astera.sh
"$GODOT_BIN" --headless --path . --script res://tests/vsl/contracts/boot.gd -- --probe=astera --mode=vsl
"$GODOT_BIN" --headless --path . --max-fps 60 res://tests/vsl/astera-presentation/fixture.tscn -- --self-test
./scripts/check.sh web
node scripts/browser/vsl-contract-pack.mjs
./scripts/check.sh astera-web
BROWSER_EXECUTABLE=/usr/bin/chromium ASTERA_VIEWPORT=1120x704x1 ASTERA_ROUTE=full-with-layout \
    ASTERA_DEFEAT=1 node scripts/browser/astera-route.mjs
```

独立テストのログは `build/vsl-audio.*/native.log` と `build/vsl-audio-web.*/chromium.log` に出力される。
