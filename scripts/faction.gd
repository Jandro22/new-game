class_name Faction
extends RefCounted
## Stage 6: Physically grounded faction doctrine parameters (numbers-first).
## Strictly separates food/daily upkeep from ammunition fire-discipline.
## No unbuilt air strikes, night convoys, or armored vehicles are assumed here.

enum Id { BLUE, RED, BLACK }


class Profile:
	extends RefCounted
	var id: Id
	var name: String
	## Daily food/upkeep burn multiplier (affects siege/cutoff endurance, never bullets).
	var upkeep_burn: float = 1.0
	## Morale loss % threshold at which a unit yields or breaks off.
	var break_loss_pct: float = 0.30
	## Fire-discipline multiplier: < 1.0 holds fire for high-probability close range.
	var fire_discipline: float = 1.0
	## Effective engagement range multiplier tied to fire discipline.
	var engagement_range: float = 1.0
	## Coastal stealth / recon quality used by Stage 8 Intel.
	var recon_skill: float = 1.0
	## Demolition / pack-trail effectiveness used by Stage 9 MapMutation.
	var demolition_skill: float = 1.0
	var spoils: float = 0.5
	var description: String = ""

	func risk_aversion(mode: int) -> float:
		if id == Id.BLUE:
			return 2.0
		if id == Id.RED:
			return 0.75 if mode in [Journey.Ride.BOAT, Journey.Ride.SHIP] else 1.5
		return 0.0 if mode == Journey.Ride.TRUCK else 1.5

	func handling_multiplier(mode: int) -> float:
		if id == Id.RED and mode in [Journey.Ride.BOAT, Journey.Ride.SHIP]:
			return 1.25
		if id == Id.BLUE and mode == Journey.Ride.PLANE:
			return 1.25
		return 1.0


static func profile(id: Id) -> Profile:
	var p: Profile = Profile.new()
	p.id = id
	match id:
		Id.BLUE:
			p.name = "Blue"
			p.upkeep_burn = 1.05
			p.break_loss_pct = 0.28
			p.fire_discipline = 1.25
			p.engagement_range = 1.15
			p.recon_skill = 1.0
			p.demolition_skill = 0.9
			p.description = "Suppressive volume, steady logistics, withdraws near 28% losses."
		Id.RED:
			p.name = "Red"
			p.spoils = 0.65
			p.upkeep_burn = 1.0
			p.break_loss_pct = 0.32
			p.fire_discipline = 1.0
			p.engagement_range = 1.0
			p.recon_skill = 1.35
			p.demolition_skill = 1.0
			p.description = "Balanced infantry with strong coastal recon and beachhead staging."
		Id.BLACK:
			p.name = "Black"
			p.upkeep_burn = 0.72
			p.break_loss_pct = 0.45
			p.fire_discipline = 0.68
			p.engagement_range = 0.75
			p.recon_skill = 0.95
			p.demolition_skill = 1.4
			p.description = "Lower food upkeep, stubborn pass defense, tight fire discipline."
	return p


static func all_profiles() -> Array[Profile]:
	return [profile(Id.BLUE), profile(Id.RED), profile(Id.BLACK)]
