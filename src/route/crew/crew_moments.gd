extends RefCounted
## Host ledger of filmed moments: recent incidents worth filming, and the moments credited
## to the crew for settlement.
##
## State: host only. Incidents live for three seconds of physics time; each is credited at
## most once, and each moment kind up to its definition's limit.
## Lifetime: one per world; the expedition report reads `filmed` when the route settles.

const INCIDENT_LIFETIME: float = 3.0

## Moment kind -> times credited.
var filmed: Dictionary = {}
## Incident id -> [kind, physics clock].
var _incidents: Dictionary = {}
var _serial: int = 0

## Registers an incident and returns its id.
func open(kind: String, clock: float) -> int:
	for id: int in _incidents.keys():
		if clock - float(_incidents[id][1]) > INCIDENT_LIFETIME:
			_incidents.erase(id)
	_serial += 1
	_incidents[_serial] = [kind, clock]
	return _serial

func is_open(id: int) -> bool:
	return _incidents.has(id)

## Closes the incident and credits its moment. Returns the credited kind, or "" when the
## moment kind has reached its limit.
func credit(id: int) -> String:
	var kind: String = _incidents[id][0]
	_incidents.erase(id)
	var moment: Dictionary = Content.definition("moment", kind)
	if int(filmed.get(kind, 0)) >= int(moment.get("limit", 0)):
		return ""
	filmed[kind] = int(filmed.get(kind, 0)) + 1
	return kind
