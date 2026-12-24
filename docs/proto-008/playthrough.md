# 指定Web設定での通しプレイ

保存済みCloudのLinuxで基準コミットからWeb版を出力し、新規Chromium永続プロファイルで `?prototype=006&exploration_art=1&battle_fx=1` を開いた。Chromium 156.0.8078.79、1120×704、DPR 1、ヘッドレス、ANGLE/SwiftShader。Playwrightでキーボードとマウスを操作した。手動・自動枠が初回に空であることを確認し、ゲームがUI操作に応じて作った保存値を読み取って進行を照合した。ブラウザのページエラーとエラーコンソールは0件。 [操作スクリプト](playthrough.mjs) [時刻と確認値のログ](evidence/playthrough.json)

| 区間 | 開始からの時刻 | 前区間から | 確認した挙動 |
| --- | ---: | ---: | --- |
| 起動とアッシュフォード描画 | 0:13.045 | 13.045秒 | 新規開始、保存枠は両方空。 [初期画面](evidence/screenshots/01-ashford.png) |
| マラに話して受注 | 0:28.156 | 15.111秒 | 受注により自動枠世代1、調査中。 [マラの依頼](evidence/screenshots/02-mara-request.png) |
| リードマーシュに移動 | 0:54.613 | 26.457秒 | 道標の地域選択から到達。 [リードマーシュ](evidence/screenshots/03-reedmarch.png) |
| 通常戦の勝利 | 2:05.498 | 70.885秒 | 街道の遭遇で2コマンド、勝利して探索へ復帰。 [通常戦のリザルト](evidence/screenshots/04-normal-victory.png) |
| リンクス育成の確認 | 2:12.401 | 6.903秒 | ローワンとミラにEXP 11が入った。育成画面で成長を確認。 [育成画面](evidence/screenshots/05-growth.png) |
| 装備の取得・比較・変更 | 2:33.792 | 21.391秒 | 鬼火の杖と葦のお守りが報酬で増加。お守りを比較しローワンの装飾品1へ装備。初期所持の葦原の剣も比較・装備。手動保存値で双方の装備IDを照合。 [お守り比較](evidence/screenshots/06-drop-comparison.png) [剣の比較](evidence/screenshots/07-weapon-comparison.png) |
| 虚ろの坑道に到達 | 2:54.766 | 20.974秒 | 入口を調べて坑道へ入り、自動枠世代2の地図を確認。 [坑道](evidence/screenshots/08-hollow-mine.png) |
| 番人戦開始 | 3:08.804 | 14.038秒 | ランタンの封印を調べ、番人と沼地の狐が出現。 [戦闘開始](evidence/screenshots/09-warden.png) |
| 番人撃破・探索復帰 | 4:19.731 | 70.927秒 | 5コマンドで4:17.151に勝利。探索へ戻って番人の大槌を取得し、自動枠世代3に撃破が入った。 [番人撃破](evidence/screenshots/11-warden-victory.png) [探索復帰](evidence/screenshots/12-exploration-return.png) |
| マラに報告・完了 | **4:45.405** | 25.674秒 | 街へ戻りマラに報告。自動枠世代4のクエストが完了。 [マラへの報告](evidence/screenshots/13-mara-report.png) [クエスト完了](evidence/screenshots/14-quest-complete.png) |
| 手動保存・ページ再読み込み・両枠ロード | **5:25.079** | 39.674秒 | 手動枠世代4を保存。ページ再読み込み後、手動・自動枠の双方を個別にロードし、完了済みの探索画面と両枠の永続化を確認。 [手動ロード](evidence/screenshots/15-load-manual.png) [自動ロード](evidence/screenshots/15-load-auto.png) |

時刻の起点はChromium起動後のナビゲーション開始。自動操作、画面判定・撮影の待ち、途中の確認用の手動保存を含む。測定中は007Fまたは007Eのブラウザ検証と重なる区間があった。画面が初めて確認できてから報告までは4分32.360秒。15分は当初の試遊目安であり、オーナーの人間操作によるクリア時間は未測定。

この通しプレイは番人戦の初戦で勝利した。敗北後の安全帰還は007E専用検証、セーブ枠を保った安全帰還・全快・追加育成・再挑戦は既存006Dヘッドレス統合、実Webでの即時再戦と入力復帰は007D Chromiumの証跡で確認した。 [006D統合テスト](../../tests/story/integration/run.gd) [007D試遊・結果](../art/proto-007d/README.md) [基準CI](https://github.com/hitosh308/the-last-world/actions/runs/51431026506)

## 専用の再現検証

| 機能 | 根拠と観測 | 条件 |
| --- | --- | --- |
| リンクチェンジ | 007F Chromiumで取消時に組が維持され、決定後にローワンとミラのリンク先IDが入れ替わることを確認した。 | 007F専用保存。両画面サイズ |
| アーツ継承 | 007F Chromiumで既習得アーツの優先順変更を確認し、手動保存に `pulse`、`mend` の順で反映された。004Bでは継承希望の設定・解除、有効枠とリンク切替後の構成、戦闘用アーツ候補への反映を検証。 | 007F専用保存とヘッドレスの検証データ |
| リンクアーツ・法則ブレイク | 007B/Dで炎の弧を番人に当て、ゲージ消費1回、異界場の破壊、溜め・飛翔・着弾・破砕の順を確認。007D Chromiumで橙の弧と水色の破砕を観測。 | Sync 30、ゲージ52の番人戦データ |
| 異界場の復元 | 004戦闘ドメインのC04で第4ラウンド開始時に場が30/30に戻るイベントと、戦闘不能の敵の場が戻らないケースを確認。004 UIの模擬セッションで場のゲージとログの更新を確認。 | ヘッドレス・UIモック。通しプレイ中の観測はなし |
| 演出と入力復帰 | 007B/Dで多重入力の無効化、再生後に入力が戻ること、再戦と探索復帰で残留FXがないことを確認。007D Chromiumで実Webの入力ロックと復帰・敗北・再戦を確認。 | ヘッドレスと007D専用Chromium |

[007F Chromiumログ](evidence/browser-007f.txt) · [007B/Dヘッドレス](../../tests/battle/fx/run.gd) · [004戦闘ドメイン](../../tests/battle/lynx_domain/run.gd) · [004 UI](../../tests/lynx/ui/run.gd) · [炎の弧](../art/proto-007d/screenshots/cinder-arc.png) · [法則ブレイク](../art/proto-007d/screenshots/law-break.png)

### 007Eの1024×768での追加確認

既存テストはマラへの接近中に対象色の完全一致が6ピクセル以上必要だった。失敗時はプレイヤーの表示とマラが重なり、対象色は3ピクセルだった。画面には会話可能を示す「E マラ」が出ていた。既存テストを対象サイズだけで再実行して同じ失敗を確認した。 [失敗画面](evidence/screenshots/007e-1024-marker-failure.png) [再試行ログ](evidence/browser-007e-retry-1024.txt)

補助検証は既存スクリプトの一時コピーを使用した。マラへの接近時に限り、元の色判定の手前でHUDの範囲（1120×704換算で左886、上462、右985、下486）に色 (250, 212, 145) ±35の画素が20個を超えれば接近済みとした。以降の操作・検証は元の手順で、Eから実際に会話し、閉じた後の入力復帰と依頼の自動保存を確認した。続いてリードマーシュ・坑道へ移動し、番人戦での敗北から街へ帰還。坑道到達時の自動枠が保持された。 [再確認した会話](evidence/screenshots/007e-1024-mara-rechecked.png) [再確認した帰還画面](evidence/screenshots/007e-1024-town-return-rechecked.png) [補助検証ログ](evidence/browser-007e-prompt-1024.txt) [007Eの検証コード](../../scripts/browser/exploration-art.mjs)
