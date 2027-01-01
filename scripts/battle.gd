class_name Battle
extends RefCounted
## A battle produced by War for the player to fight in the depot.
## Both sides draw ammunition and mortar bombs from their own base SUPPLIES stock;
## unused stock is returned when the battle finishes.

var node: int = -1
var from_node: int = -1
var attacker: int = 0
var defender: int = 1
var attacker_ledger: Ledger = null
var defender_ledger: Ledger = null
var attacker_ammo_mags: int = 24
var defender_ammo_mags: int = 24
var attacker_mortar_bombs: int = 4
var defender_mortar_bombs: int = 4
var convoy_coming: bool = false
