extends RefCounted

const STORY_PATH := "res://data/story/mine_investigation_ja.json"

const REGIONS := {
	"ashford": ["アッシュフォード", "湿地のほとりにある静かな市場町。"],
	"reedmarch": ["リードマーシュ", "水に囲まれた低地を抜ける古い街道。"],
	"hollow_mine": ["虚ろの坑道", "丘の下に消えない灯がともる廃坑。"],
}
const KINDS := {"town": "街", "field": "街道", "dungeon": "坑道"}
const EVENTS := {
	"ashford_guide": "マラ",
	"ashford_chart": "街の道標",
	"reedmarch_chart": "街道の道標",
	"roadside_chest": "街道の宝箱",
	"mine_entrance": "坑道の入口",
	"mine_chart": "坑道の道標",
	"mine_return": "リードマーシュへの階段",
	"warden_seal": "ランタンの封印",
}
const ACTIONS := {"accept": "依頼を受ける", "report": "討伐を報告する"}
const NOTICES := {
	"Found  ·  Copper token": "銅のトークンを手に入れた。",
	"The chest is empty.": "宝箱は空だ。",
	"That region is unavailable.": "その地域には移動できない。",
	"Speak to Mara before entering the mine.": "坑道に入る前に、マラに話しかけよう。",
	"No more encounter numbers are available.": "これ以上、遭遇を記録できない。",
	"The encounter could not start.": "戦闘を開始できなかった。",
	"Checkpoint restored.": "チェックポイントから再開した。",
	"Party fully restored in Ashford.": "アッシュフォードで一行が全回復した。",
	"Progress": "進行状況",
	"Autosave": "自動保存",
	"Manual save": "手動保存",
	"Manual load": "手動保存の読込",
	"Autosave load": "自動保存の読込",
	"Town return": "街へ戻る",
}
