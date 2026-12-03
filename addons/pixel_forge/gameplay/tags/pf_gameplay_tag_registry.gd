@tool
class_name PFGameplayTagRegistry
extends Resource
## Опциональный реестр Gameplay Tags для автодополнения, иерархического просмотра и валидации в редакторе.
## Система тегов остаётся полностью открытой: любые пользовательские теги работают без регистрации в реестре.

@export var registry_name: String = "Default Pixel Forge Tags"
## Элементы: { "tag": String, "description": String, "category": String }
@export var entries: Array[Dictionary] = []


func register_tag(raw_tag: String, description: String = "", category: String = "") -> bool:
	var tag: String = PFGameplayTagContainer.normalize_tag(raw_tag)
	if not PFGameplayTagContainer.is_valid_tag(tag):
		return false
	for e in entries:
		if String(e.get("tag", "")) == tag:
			if description != "":
				e["description"] = description
			return true
	var cat: String = category if category != "" else tag.split(".")[0]
	entries.append({
		"tag": tag,
		"description": description,
		"category": cat,
	})
	return true


func unregister_tag(raw_tag: String) -> bool:
	var tag: String = PFGameplayTagContainer.normalize_tag(raw_tag)
	for i in range(entries.size() - 1, -1, -1):
		if String(entries[i].get("tag", "")) == tag:
			entries.remove_at(i)
			return true
	return false


func has_registered_tag(raw_tag: String) -> bool:
	var tag: String = PFGameplayTagContainer.normalize_tag(raw_tag)
	for e in entries:
		if String(e.get("tag", "")) == tag:
			return true
	return false


func get_all_tags() -> PackedStringArray:
	var arr: Array[String] = []
	for e in entries:
		var t: String = String(e.get("tag", ""))
		if t != "":
			arr.append(t)
	arr.sort()
	var out := PackedStringArray()
	for s in arr:
		out.append(s)
	return out


func search(query: String) -> PackedStringArray:
	var q: String = query.strip_edges().to_lower()
	var out := PackedStringArray()
	for t in get_all_tags():
		if q.is_empty() or String(t).find(q) >= 0:
			out.append(String(t))
	return out


func build_hierarchy_tree() -> Dictionary:
	var root: Dictionary = {}
	for t in get_all_tags():
		var parts: PackedStringArray = String(t).split(".")
		var cur: Dictionary = root
		for p in parts:
			if not cur.has(p):
				cur[p] = {}
			cur = cur[p] as Dictionary
	return root


func validate() -> Array[String]:
	var errs: Array[String] = []
	var seen: Dictionary = {}
	for i in entries.size():
		var raw: String = String(entries[i].get("tag", ""))
		var norm: String = PFGameplayTagContainer.normalize_tag(raw)
		if not PFGameplayTagContainer.is_valid_tag(norm):
			errs.append("Entry %d: invalid tag '%s'" % [i, raw])
			continue
		if seen.has(norm):
			errs.append("Entry %d: duplicate tag '%s'" % [i, norm])
		else:
			seen[norm] = true
	return errs


static func create_default_registry() -> PFGameplayTagRegistry:
	var reg := PFGameplayTagRegistry.new()
	var defaults: Array[Array] = [
		["state.alive", "Actor is alive"],
		["state.dead", "Actor is dead"],
		["state.grounded", "Actor is standing on floor"],
		["state.airborne", "Actor is in mid-air"],
		["state.dashing", "Actor is performing a dash"],
		["state.attacking", "Actor is performing an attack"],
		["state.attacking.light", "Light melee or resonance attack"],
		["state.attacking.heavy", "Heavy telegraphed strike"],
		["state.invulnerable", "Actor ignores incoming damage"],
		["state.stunned", "Actor is stunned and cannot act"],
		["state.casting", "Actor is casting an ability"],
		["state.busy", "Actor is occupied by an exclusive action"],
		["status.burning", "Periodic fire damage over time"],
		["status.poisoned", "Stacking poison damage over time"],
		["status.haste", "Increased movement speed"],
		["status.shielded", "Protective barrier active"],
		["status.wet", "Soaked by rain or water"],
		["status.shocked", "Electrified stagger status"],
		["status.regenerating", "Passive resource regeneration active"],
		["status.regen_paused", "Regeneration temporarily paused after taking damage"],
		["ability.dash", "Mobility dash ability"],
		["ability.dash.fire", "Flame-infused mobility dash"],
		["ability.attack", "Offensive ability family"],
		["ability.attack.resonance", "Resonance tuning-fork strike"],
		["ability.attack.heavy", "Heavy watchman strike"],
		["ability.attack.electric", "Lightning/electric ability"],
		["ability.heal", "Restoration ability"],
		["ability.buff", "Beneficial status ability"],
		["ability.buff.haste", "Speed buff ability"],
		["ability.buff.shield", "Protective shield ability"],
		["ability.debuff.poison", "Poison infliction ability"],
		["ability.passive.regen", "Passive regeneration ability"],
		["cooldown.dash", "Dash cooldown tag"],
		["cooldown.dash.group", "Shared dash family cooldown group"],
		["cooldown.attack", "Attack cooldown tag"],
		["cooldown.heal", "Heal cooldown tag"],
		["cooldown.haste", "Haste cooldown tag"],
		["cooldown.shield", "Shield cooldown tag"],
		["cooldown.poison", "Poison cooldown tag"],
		["cooldown.electric", "Electric ability cooldown tag"],
		["damage.physical", "Physical impact damage"],
		["damage.resonance", "Harmonic resonance damage"],
		["damage.fire", "Fire damage"],
		["damage.poison", "Poison damage"],
		["damage.electric", "Electric/shock damage"],
		["event.damage.received", "Fired when actor takes damage"],
		["event.damage.dealt", "Fired when actor deals damage"],
		["event.actor.died", "Fired when actor health reaches zero"],
		["event.strike.hit", "Fired on melee/resonance impact frame"],
		["event.dash.started", "Fired when dash begins"],
		["cue.dash", "Dash trail & whoosh cue"],
		["cue.fire_dash", "Fire dash light, trail & flames cue"],
		["cue.resonance_strike", "Resonance tuning-fork impact cue"],
		["cue.heal", "Healing glow & chime cue"],
		["cue.haste", "Speed trail & tint cue"],
		["cue.poison", "Stacking poison droplets cue"],
		["cue.shield", "Protective shield aura cue"],
		["cue.wet", "Rain-soaked sheen cue"],
		["cue.electric", "Electric arc shock cue"],
		["cue.hurt", "Hit flash & camera micro-shake cue"],
		["team.player", "Player faction"],
		["team.enemy", "Hostile faction"],
		["team.neutral", "Neutral / environmental faction"],
		["target.destructible", "Destructible prop target"],
		["target.creature", "Procedural creature target"],
	]
	for item in defaults:
		reg.register_tag(String(item[0]), String(item[1]))
	return reg
