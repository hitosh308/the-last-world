# 検証ログ

Godot 4.8.stable.official.6b1d9928d と Chromium 156.0.8078.79 を使用。

## ネイティブ

`./scripts/check.sh vsl-test` の主要結果を抜粋。

```text
HORIZON BATTLE UI: 187 passed, 0 failed, 187 total
VSL BATTLE: 228 passed, 0 failed, 228 total
VSL EVENT RUNNER BATTLE CONTRACT: 72 passed, 0 failed, 72 total
VSL SAVE: 118 passed, 0 failed, 118 total
VSL LAUNCH base: 38 passed, 0 failed
VSL LAUNCH random: 7 passed, 0 failed
VSL LAUNCH defeat: 8 passed, 0 failed
VSL LAUNCH fixed-defeat: 8 passed, 0 failed
VSL LAUNCH reinforcement: 7 passed, 0 failed
VSL LAUNCH input: 11 passed, 0 failed
VSL NATIVE ISOLATION: 20 passed, 0 failed
```

正式アセットと固定戦を含む `tests/vsl/astera-presentation/fixture.tscn -- --self-test` は185件成功。初回PRのLinuxジョブで検出された通常ルクスアイコンの接続を修正した後に実行した。 [初回ジョブ](https://github.com/hitosh308/the-last-world/actions/runs/52026349247/job/160862133708)

ローカルの `./scripts/check.sh` は旧PROTOのLYNX INTEGRATIONで67件成功・2件失敗。未変更の基準SHAを別の保存領域でインポートし、同じ2件の失敗を再現した。後続の装備、保存、ストーリー、デザイン8スイートは個別に実行し、全スイートの終了コードが0だった。

```text
FAIL: E03 retry resets start resources, field and exact context with a new attempt and the same seed
FAIL: E03 identical input reproduces result and event sequence
```

## GitHub Actions

着手前の通常CI #195は22/22成功。最終の通常CIと完全CIの対象SHAおよび結果はPR本文に掲載する。 [基準CI](https://github.com/hitosh308/the-last-world/actions/runs/52022916844) · [PR #59](https://github.com/hitosh308/the-last-world/pull/59)
