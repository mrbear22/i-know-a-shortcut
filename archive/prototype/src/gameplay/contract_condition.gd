class_name ContractCondition extends RefCounted
## Evaluate a condition against subjects already visible to the recording camera.

static func matches_event(need: Dictionary, event_type: String) -> bool:
	return event_type in need.get("event", [])

static func matches_frame(need: Dictionary, people: Array, ents: Array, holder: Node) -> bool:
	var ok := false
	if need.has("pov"):
		ok = holder != null and holder.kind == need["pov"]
	elif need.has("near"):
		var n: Dictionary = need["near"]
		for pd in people:
			var p: Node = pd[0]
			if n.has("anim") and p.anim != PlayerModel.A.get(String(n["anim"]).to_upper(), -1):
				continue
			var cnt := 0
			for a in ents:
				if a is Animal and a.species == n["species"] and a.global_position.distance_to(p.global_position) < float(n["dist"]):
					if not n.has("state") or a.state in n["state"]:
						cnt += 1
			if cnt >= int(n.get("count", 1)):
				ok = true
				break
	return ok
