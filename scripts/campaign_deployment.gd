class_name CampaignDeployment
extends RefCounted
## Opening orders pair the player's ride with a roster already moving to the objective.


static func muster(war: War, target: int) -> Battle:
	for existing: Battle in war.operations.values():
		if (
			existing.node == target
			and existing.attacker == 0
			and existing.phase != Battle.Phase.RETURN
		):
			return existing
	var base: War.Base = war.bases[0]
	var enemy: War.Base = war.bases[target]
	if base.faction != 0 or enemy.faction < 1 or enemy.ledger == null:
		return null
	if base.ledger == null or base.ledger.fit_count() < 4:
		return null
	var legs: Array[SupplyNet.Trip] = war.route(0, Journey.Ride.TRUCK, 0, target)
	if legs.is_empty():
		return null
	var truck: War.Vehicle = null
	for candidate: War.Vehicle in war.vehicles:
		if (
			candidate.at == 0
			and candidate.faction == 0
			and candidate.mode == Journey.Ride.TRUCK
			and candidate.state == War.State.IDLE
		):
			truck = candidate
			break
	if truck == null:
		return null
	var route: SupplyNet.Trip = SupplyNet.Trip.new()
	route.from = 0
	route.to = target
	route.mode = Journey.Ride.TRUCK
	var elapsed: float = 0.0
	for leg: SupplyNet.Trip in legs:
		for i: int in range(0 if route.path.is_empty() else 1, leg.path.size()):
			route.path.append(leg.path[i])
			route.times.append(elapsed + leg.times[i])
		elapsed += leg.seconds()
		route.metres += leg.metres
		route.climb += leg.climb
	return Battle.launch(war, route, truck)
