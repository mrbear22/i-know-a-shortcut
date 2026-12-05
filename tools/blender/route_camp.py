"""Camps and the finish arch shared by the walking level exporters.

A camp is a campfire with tents behind it. Standing by the fire restores health, and
interacting there brings lost teammates back. The expedition's gear lies on the ground
around the fires: the level exporter writes one ground slot per item place, and the
runtime fills the first camp first and spreads surplus units over the later ones.

Each camp is (name, x, z, side): the fire position and the side (+1 or -1 along X)
toward which its tents stand, away from the walking line.
"""
from math import atan2, cos, pi, sin

HEAL_PER_SECOND = 8.0
RADIUS = 2.6
START_SLOTS = 8
CAMP_SLOTS = 4


def _slots(x, z, side, count):
    # Items lie radially around the fire in two fans, ahead and behind it, clear of
    # the tents and of the walking line.
    for k in range(count):
        fan = -1.0 if k % 2 == 0 else 1.0
        spread = (k // 2 - (count // 2 - 1) * 0.5) * 0.42
        angle = atan2(fan, 0.0) + spread * fan * side
        reach = 1.85
        yield (k, x + cos(angle) * reach, z + sin(angle) * reach, atan2(cos(angle), sin(angle)))


def nodes(add, marker, ground, camps):
    """Write the Equipment slots and the Campfires markers."""
    add("Equipment")
    for index, (name, x, z, side) in enumerate(camps):
        add(name, parent="Equipment")
        for k, sx, sz, yaw in _slots(x, z, side, START_SLOTS if index == 0 else CAMP_SLOTS):
            marker(f"Slot{k}", sx, sz, f"Equipment/{name}", ground(sx, sz) + 0.02, (f"rotation = Vector3(0, {yaw:.4f}, 0)",))
    add("Campfires")
    for name, x, z, _side in camps:
        marker(name, x, z, "Campfires", fields=(
            f"metadata/radius = {RADIUS}", f"metadata/heal_per_second = {HEAL_PER_SECOND}",
            "metadata/revive_distance = 1.4", "metadata/revive_health = 0.42"))
        add("Glow", "OmniLight3D", f"Campfires/{name}", (
            "position = Vector3(0, 0.7, 0)", "light_color = Color(1, 0.62, 0.3, 1)",
            "light_energy = 1.8", "omni_range = 6.5", "omni_attenuation = 1.4"))


def dressing(plant, camps, finish, ground):
    """Plant the fires, tents and the finish arch into the level's dressing node."""
    for name, x, z, side in camps:
        plant(f"{name}Fire", "Bonfire_Fire", x, z, 1.0, 0.0, collision="solid", y=ground(x, z) - 0.04)
        for k, (dx, dz) in enumerate(((2.9, -1.6), (2.7, 2.0))):
            tx, tz = x + side * dx, z + dz
            # The tent's door faces the fire.
            plant(f"{name}Tent{k}", "Tent", tx, tz, 1.0, atan2(x - tx, z - tz) + pi, collision="solid", y=ground(tx, tz) - 0.05)
    x, z = finish
    plant("FinishArch", "finish_arch", x, z, 1.0, 0.0, collision="solid", y=ground(x, z))
