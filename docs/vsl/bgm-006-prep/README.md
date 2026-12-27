# BGM-006-PREP VSL音響再生基盤

G1と本編から共用できるVSL専用の `AudioDirector` と素材IDリゾルバー。呼び出し元が確定した画面や操作のスコープを渡して再生を指示する。ゲーム側への接続は後続作業。

## 公開API

| API | 動作 |
| --- | --- |
| `AssetResolver.new()` | 素材IDの台帳を作る。 |
| `register_path(id, path, begin_frame = -1, end_frame = -1)` | 素材IDと `res://` 内の `.ogg` / `.wav` を登録する。重複ID、空ID、不正な範囲は `false`。読み込みは解決時に行う。 |
| `register_stream(id, stream, begin_frame = -1, end_frame = -1)` | メモリ上の `AudioStream` を同じ規則で登録する。 |
| `resolve(id, looping)` | 再生設定を適用したストリームを返す。ID、素材、形式、ループ範囲に問題があれば `null`。 |
| `AudioDirector.new(resolver, one_shot_limit = 8, cooldown_msec = 75, require_gesture = false)` | 任意のVSLノードの子に追加する。Webでは操作待ちで開始する。`require_gesture` はネイティブでも操作待ちを再現するために使える。 |
| `begin_scope(preserve_music = false) -> int` | 保留要求と再トリガー制限を破棄し、再生を停止して新しいスコープを返す。`true` の場合は現在選択中のBGMを次のスコープに引き継ぐ。 |
| `play_music(id, scope, fade_seconds = 0.35)` / `play_ambience(...)` | ループを開始し、別のIDへの切り替えではクロスフェードする。同じIDは再開せず、フェードアウト中の同じIDへの切り替えは再生位置を維持する。 |
| `stop_music(scope, fade_seconds = 0.35)` / `stop_ambience(...)` | 対象カテゴリの再生と保留を停止する。停止対象があれば `true`。フェード指定が0秒なら即時停止する。 |
| `play_sfx(id, scope)` / `play_ui(id, scope)` | 単発再生する。同じIDの同時発音と、開始から75ms未満の再トリガーを抑制する。既定の8声をSFXとUIで共用する。 |
| `set_volume(channel, linear)` / `get_volume(channel)` | `Channel.MUSIC` / `AMBIENCE` / `SFX` / `UI` の音量を0～1で管理する。フェード中も乗算で即時反映される。 |
| `is_playback_locked()` / `unlock_from_gesture()` | ブラウザーで初回操作を待つ。ユーザー操作から同期的に解除すると、各カテゴリで最後に受理したループが再生される。待機中の単発音は破棄する。 |

再生結果は `Result.STARTED`（開始）、`QUEUED`（操作待ち）、`DUPLICATE`（同じID）、`LOCKED`（単発音の操作待ち）、`STALE`（失効スコープ）、`UNAVAILABLE`（素材欠落や無効な設定など）、`VOICE_LIMIT`（同時発音上限）、`COOLDOWN`（再トリガー待ち）。ゲーム側の進行は再生結果と独立させる。

フェードは線形ゲインで補間する。1カテゴリにつき最大2声を使い、短時間でさらに切り替わった場合は旧音のうちゲインが高い方をフェードアウトに使う。カテゴリ別音量はVSLのプレーヤーごとに適用する。

## 素材とループ点

- 素材のサンプルレートは48,000 Hz。Ogg VorbisまたはPCM WAVを使う。WAVのインポートでサンプルレート変更、トリム、非PCM圧縮を有効にしない。
- ループは0始まりのPCMフレームで `[begin_frame, end_frame)` として登録する。ステレオでも1フレームは左右1組。両端を省略すると全体をループする。単発音は素材全体を1回再生する。
- WAVの `loop_begin` / `loop_end` にそのままフレームを設定する。ファイル途中の排他的終端も指定できる。
- Ogg Vorbisは開始フレームを秒へ変換してGodotの `loop_offset` に設定し、ファイル終端で折り返す。任意の排他的終端を使う場合は、書き出し時にそのフレームでOggを切りそろえるか、PCM WAVを使う。Godotの拍ベースループは終端後のサンプルを次周へ混ぜるため、リゾルバーはファイル途中で終わるOggループ指定を無効として扱う。
- Webでもループ位置と動的な音量を扱えるよう、プレーヤーはGodotのストリーム再生を使う。

## 後続の接続手順

1. 採用承認済みの再生用ファイルをGodotにインポートし、場面や効果が参照する素材ID、パス、ループ点をVSL側の台帳で対応させる。AudioDirectorにリゾルバーを渡し、VSLの所有ノードへ1インスタンスを追加する。
2. 初回スコープを `begin_scope()` で取得し、対象場面のBGMと環境音を指定する。戦闘UIや演出には素材IDとスコープを渡す。
3. 画面遷移、ロード、再戦、取消の境界では、遅延通知を受け付ける前に `begin_scope()` で以前のスコープを失効させる。通知を登録した時点のスコープをコールバックへ値として束縛し、到着時に最新スコープへ付け替えない。ロードが失敗して元の画面に留まる場合は、新しいスコープで必要な音を再指定する。場面をまたいでBGMを継続する場合は `begin_scope(true)` を選べる。
4. Web起動経路では、最初の有効なキー・クリック・タッチ操作から `unlock_from_gesture()` を同期的に呼ぶ。タッチは終了イベントを使う。音量スライダーは `set_volume()` に0～1を渡し、音量設定の保存は呼び出し側が担当する。
5. 承認済み素材の接続後、対象ブラウザーとネイティブ実機でループ継ぎ目、音量バランス、画面遷移時の同期を試聴する。

## 変更ファイル

| ファイル | 内容 |
| --- | --- |
| `src/game/vsl/audio/asset_resolver.gd`、`.gd.uid` | 素材ID登録、形式・サンプルレートの検証、ループ変換。 |
| `src/game/vsl/audio/audio_director.gd`、`.gd.uid` | フェード、4カテゴリの音量、発音制限、Webの操作待ち、スコープ失効。 |
| `tests/vsl/audio/run.gd`、`.gd.uid`、`check.sh` | ネイティブテストと無音Vorbisの生成。 |
| `tests/vsl/audio/silent_stream.gd`、`.gd.uid` | メモリ上の無音PCM WAV。 |
| `tests/vsl/audio/web_probe.gd`、`.gd.uid`、`check_web.sh`、`chromium.mjs` | 独立したGodot Web出力とChromium上での再生検証。 |
| `docs/vsl/bgm-006-prep/README.md`、`verification.md` | 公開API、接続手順、変更ファイル、検証結果。 |

[検証結果と再現コマンド](verification.md)
