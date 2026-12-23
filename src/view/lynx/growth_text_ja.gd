extends RefCounted

const BattleText := preload("res://src/view/battle/battle_text_ja.gd")
const FONT := preload("res://assets/lynx/design/NotoSansJP-Growth.ttf")

const UI := {
	"Overview": "状態",
	"Link & evolve": "リンク・進化",
	"Inheritance": "アーツ継承",
	"Formation": "編成",
	"Growth & Formation": "育成・装備",
	"Close": "探索へ戻る",
	"Party": "仲間",
	"Owned Lynxes": "所持リンクス",
	"Equipment": "装備",
	"Arrows / Tab   Navigate     Enter   Confirm     Esc   Cancel confirmation": "矢印キー・Tab で移動　Enter で決定　Esc で取消",
	"Confirm change": "変更の確認",
	"Confirm": "決定",
	"Waiting for growth data": "育成データを読み込み中",
	"Formation editing available": "育成・編成を変更できます",
	"Read only  ·  Formation editing locked": "閲覧のみ（変更できません）",
	"Reserve": "控え",
	"Slot %d": "出場枠 %d",
	"Unlinked": "未リンク",
	"Level %d   ·   EXP %s": "レベル %d　·　経験値 %s",
	"Job  ·  %s": "ジョブ　·　%s",
	"Link gauge %d/%d     Pair sync %s     Inheritance capacity %d/%d": "リンクゲージ %d/%d　　シンクロ %s　　継承容量 %d/%d",
	"No equipment configured.": "装備なし",
	"Compatible": "有効",
	"Kept in settings  ·  ": "設定を保持　·　",
	"%s  ·  Stage %d": "%s　·　成長段階 %d",
	"Linked to ": "リンク相手　",
	"Job %s   ·   Pair sync %s": "ジョブ %s　·　シンクロ %s",
	"Learning data %s   ·   Evolution %s": "学習データ %s　·　進化 %s",
	"Link choices": "リンク候補",
	"Link choices for ": "リンク候補　",
	"Evolution candidates": "進化候補",
	"Active slots": "出場メンバー",
	"Empty": "空き",
	"Slot %d  ·  %s": "出場枠 %d　·　%s",
	"Reserves": "控え",
	"None": "なし",
	"Formation changes": "編成の変更",
	"Exchange with ": "交換相手　",
	"No choices available.": "候補なし",
	"%s  ·  Inheritance capacity %d/%d": "%s　·　継承容量 %d/%d",
	"Configured arts in priority order": "継承設定（優先順）",
	"No inheritance settings.": "継承設定なし",
	"Other arts & learning progress": "その他のアーツと習得進捗",
	"Learned": "習得済み",
	"Progress %d/%d": "進捗 %d/%d",
	"Capacity %d": "必要容量 %d",
	"Active": "有効",
	"Kept in settings": "設定を保持",
	"Inherit": "継承する",
	"Earlier": "上へ",
	"Later": "下へ",
	"Remove": "外す",
	"\nExchange links between %s and %s?": "\n%sと%sのリンクを交換しますか？",
	"Materials  ": "必要素材　",
	"Shared inventory": "共有所持品",
	"Equip selected item": "選んだ品を装備",
	"%s  ·  Equipment": "%s　·　装備",
	"  ·  Inactive": "　·　効果無効",
	"  ·  Locked": "　·　変更不可",
	"Unequip": "装備を外す",
	"No equipment slots available.": "装備枠なし",
	"Select a candidate to compare.": "候補を選ぶと比較できます。",
	"Current": "現在の装備",
	"After change": "変更後の装備",
	"Unequip item": "装備を外す",
	"Stat changes": "能力値の変化",
	"No stat changes listed.": "比較できる能力値の変化はありません。",
	"Effects inactive": "効果無効",
	"Base modifiers": "基本補正",
	"Affixes": "追加効果",
	"Change applied.": "変更を反映しました。",
	"Equipment data changed. Review the refreshed choices.": "装備情報が変わりました。候補を選び直してください。",
	"Unsupported growth view version.": "この育成データには対応していません。",
}

const REASONS := {
	"not_learned": "未習得",
	"not_inheritable": "継承不可",
	"native_art": "現在のジョブで使えるアーツです",
	"incompatible": "このジョブでは使用不可",
	"incompatible_equipment": "このジョブでは装備不可",
	"over_capacity": "継承容量が不足",
	"insufficient_materials": "素材が不足",
	"insufficient_learning": "学習データが不足",
	"battle_active": "戦闘中は変更できません",
	"already_evolved": "進化済み",
	"last_active_member": "出場メンバーが最低1人必要",
	"no_link_to_swap": "交換元のリンクがありません",
	"already_in_slot": "別の出場枠に編成済み",
	"invalid_equipment_slot": "この装備枠は使用できません",
	"equipment_not_owned": "共有所持品にありません",
	"wrong_equipment_slot": "装備枠が異なります",
	"equipment_in_use": "別の枠に装備中",
	"stale_view": "育成画面の状態が変わりました。候補を選び直してください。",
	"stale_revision": "編成が変わりました。候補を選び直してください。",
	"stale_request": "編成が変わりました。候補を選び直してください。",
	"invalid_growth_command": "変更を受け付けられませんでした。",
	"growth_option_disabled": "この候補は利用できなくなりました。",
}

const STATS := {
	"max_hp": "最大HP",
	"max_ap": "最大AP",
	"physical_attack": "物理攻撃",
	"physical_defense": "物理防御",
	"art_power": "アーツ威力",
	"art_resistance": "アーツ耐性",
	"speed": "素早さ",
}

const ART_ORIGINS := {
	"native": "ジョブ固有",
	"inherited": "継承",
	"protocol": "習得候補",
}

const SLOTS := {
	"weapon": "武器",
	"armor": "防具",
	"accessory_1": "装飾品1",
	"accessory_2": "装飾品2",
}

const RARITIES := {
	"common": "一般",
	"uncommon": "上質",
	"rare": "希少",
	"epic": "逸品",
	"legendary": "伝説",
}

const EVOLUTIONS := {
	"evolve_flare_guard": "炎護士",
	"evolve_flare_sage": "炎導士",
}

const MATERIALS := {
	"warden_core": "番人の核",
}


static func name_of(label: String) -> String:
	return BattleText.NAMES.get(label, label)
