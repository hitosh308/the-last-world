# VSL-002A 品質検証版の技術監査・共通インターフェース設計

THE LAST WORLD ― 終焉の彼方 ― の序章から第1章終了まで、約1時間の品質検証版を対象とする。既存 Godot 試作を基に、コンテンツを組む担当が同じ起動・イベント・戦闘・保存契約で作業できるようにする。ここで示すインターフェース、パス、識別子はレビュー用の案。正式な素材規格、シナリオ、調整値はオーナー判断に委ねる。

## 調査基準

| 項目 | 確認結果 |
| --- | --- |
| リポジトリ | `hitosh308/the-last-world` |
| 着手時の `main` と VSL-003 共通基準 | `bd4cc5fd353a1cdf36d3a927d12ad5d4a6ded48b`。依頼で指定された共通 SHA と GitHub 比較、`git ls-remote`、監査用 worktree の HEAD が一致。VSL-003 の実作業ブランチ／PR は照合できていない。 [基準コミット](https://github.com/hitosh308/the-last-world/commit/bd4cc5fd353a1cdf36d3a927d12ad5d4a6ded48b) |
| 基準 CI | push run `51482225119` 成功。Linux/Windows インポート・テスト、戦闘回帰と fixture、Web release、Chromium の smoke・lynx・story・equipment-design・battle-design、集約ジョブを確認。007C 回帰は equipment-design で成功。 [GitHub Actions](https://github.com/hitosh308/the-last-world/actions/runs/51482225119) |
| 作業 | `feature/vsl-002a-contract-audit`。差分は `docs/vsl/vsl-002a/` 内の新規 Markdown。 |

## 設計判断

- 品質検証版の専用入口で既存試作と起動経路を分岐する。戦闘・育成・装備は既存ドメインを使い、検証版の進行管理とカタログ投入を新設する。
- 会話・CG・戦闘は一本のイベント実行器が順に呼び出す。成功時に進行、編成、マップ差分、報酬をまとめて確定し、検証済みの地点からロードできるようにする。
- ネイティブのディレクトリと Web の IndexedDB を品質検証版専用にする。Web の成功判定には現行試作で実績のあるトランザクション完了待ちを使う。
- 論理セル、描画素材、衝突データを分離する。代表区間の制作・プレイ・性能を測定して素材寸法と制作規模を判断する。

## レビュー資料

| 文書 | 内容 |
| --- | --- |
| [既存機能の技術監査](audit.md) | 10領域の再利用区分、ソース根拠、坑道固有処理、試作入口 |
| [構成と共通インターフェース](contracts.md) | 起動、イベント実行、戦闘と加入、状態の所有者 |
| [データ・素材・セーブ管理](data-save.md) | 入稿と検証、座標、保存名前空間、復旧と互換性 |
| [並列開発と検証計画](delivery.md) | 責任分界、統合順序、回帰条件、承認事項、実施済み検証 |
