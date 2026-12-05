"""Fit backpack straps and pocket roots on an assembled Explorer."""

from math import atan2, ceil, cos, pi, sin

import bmesh
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from mathutils.kdtree import KDTree


def smooth(a, b, value):
    t = max(0., min(1., (value - a) / (b - a)))
    return t * t * (3. - 2. * t)


def bounds(mesh):
    return [Vector([axis(v.co[i] for v in mesh.vertices) for i in range(3)]) for axis in (min, max)]


def surface(mesh, excluded=()):
    return BVHTree.FromPolygons([v.co.copy() for v in mesh.vertices],
                                [tuple(p.vertices) for p in mesh.polygons if p.material_index not in excluded])


def front(tree, x, z):
    origin = Vector((x, -2., z))
    point, _, _, _ = tree.ray_cast(origin, Vector((0., 1., 0.)), 4.)
    return point


WAIST_SAMPLES = 48
WAIST_ORIGIN = Vector((0., .02))


def radius(tree, direction, height):
    start = WAIST_ORIGIN + direction * 1.2
    hit, _, _, _ = tree.ray_cast(Vector((*start, height)), Vector((-direction.x, -direction.y, 0.)), 1.2)
    return (hit.xy - WAIST_ORIGIN).length if hit is not None else None


def waist_profile(tree, band, clearance, material_extra):
    heights = []
    radii = []
    directions = [Vector((cos(i * 2*pi / WAIST_SAMPLES), sin(i * 2*pi / WAIST_SAMPLES)))
                  for i in range(WAIST_SAMPLES)]
    for direction in directions:
        # Sample down from the opening until the waistband has a full outward-facing surface.
        candidates = [(height, radius(tree, direction, height))
                      for height in (.616 - i * .006 for i in range(23))]
        top = next((height for height, outer in candidates if outer is not None and outer > .12), .54)
        center = top - .022
        outer = radius(tree, direction, center) or radius(tree, direction, center - .024)
        previous = radius(band, direction, .576)
        heights.append(center)
        radii.append((outer + clearance + material_extra - previous) if outer is not None and previous is not None else 0.)
    return [(sum(heights[(i + k) % WAIST_SAMPLES] for k in (-1, 0, 1)) / 3,
             sum(radii[(i + k) % WAIST_SAMPLES] for k in (-1, 0, 1)) / 3) for i in range(WAIST_SAMPLES)]


def around_waist(profile, radial):
    index = (atan2(radial.y, radial.x) % (2*pi)) / (2*pi) * WAIST_SAMPLES
    lower = int(index) % WAIST_SAMPLES
    upper = (lower + 1) % WAIST_SAMPLES
    fraction = index % 1.
    return tuple(a + (b - a) * fraction for a, b in zip(profile[lower], profile[upper]))


def fit_trouser_waist(meshes, shorts):
    """Use the approved shorts' opening and upper-hip profile for the trousers."""
    trousers = surface(meshes["Pants"])
    reference = surface(shorts)
    reference_profile = waist_profile(reference, trousers, 0., 0.)
    trouser_profile = waist_profile(trousers, trousers, 0., 0.)
    for name in ("Pants", "Pants_cargo_pockets"):
        for vertex in meshes[name].vertices:
            point = vertex.co
            blend = smooth(.423, .562, point.z)
            if blend <= 0.:
                continue
            radial = point.xy - WAIST_ORIGIN
            direction = radial.normalized()
            short_height, _ = around_waist(reference_profile, radial)
            trouser_height, _ = around_waist(trouser_profile, radial)
            new_z = point.z + (short_height - trouser_height) * blend
            previous = radius(trousers, direction, min(point.z, trouser_height))
            target = radius(reference, direction, min(new_z, short_height))
            if previous is not None and target is not None:
                delta = max(-.045, min(.045, target + .008 - previous))
                point.xy += direction * delta * blend
            point.z = new_z
        meshes[name].update()


def fit_waistband(meshes, shorts):
    parts = ("Belt", "Belt_buckle", "Hip_pouches")
    original = surface(meshes["Belt"])
    for name in parts:
        meshes[name + "_trousers"] = meshes[name].copy()
    for host, suffix, material_extra in ((shorts, "", 0.), (meshes["Pants"], "_trousers", .024)):
        tree = surface(host)
        profile = waist_profile(tree, original, .009, material_extra)
        for name in parts:
            target = meshes[name + suffix]
            for vertex in target.vertices:
                point = vertex.co
                radial = point.xy - WAIST_ORIGIN
                height, shift = around_waist(profile, radial)
                point.xy += radial.normalized() * shift
                point.z += height - .576
                if name == "Belt":
                    point.z -= .22 * (point.z - height)

    # Tuck the hem under both waistbands while keeping the approved shirt above their upper edge.
    short_tree = surface(shorts)
    trouser_tree = surface(meshes["Pants"])
    for vertex in meshes["Shirt"].vertices:
        point = vertex.co
        if point.z >= .602:
            continue
        radial = point.xy - WAIST_ORIGIN
        direction = radial.normalized()
        hits = [radius(tree, direction, point.z) for tree in (short_tree, trouser_tree)]
        inside = min((hit for hit in hits if hit is not None), default=radial.length) - .014
        tuck = 1. - smooth(.535, .590, point.z)
        point.xy -= direction * max(0., radial.length - inside) * tuck


def fit_vest_trim(parts):
    tree = surface(parts["Vest"].data)
    for name in ("Vest_binding_L", "Vest_binding_R"):
        mesh = parts[name].data
        neighbors = KDTree(len(mesh.vertices))
        shifts = []
        for vertex in mesh.vertices:
            point = vertex.co
            radial = point.xy - WAIST_ORIGIN
            outer = radius(tree, radial.normalized(), point.z)
            shift = max(-.080, min(.040, outer + .008 - radial.length)) if outer is not None else 0.
            shifts.append(radial.normalized() * shift)
            neighbors.insert(point, vertex.index)
        neighbors.balance()
        for vertex in mesh.vertices:
            nearby = [(i, 1. - distance / .026) for _, i, distance in neighbors.find_range(vertex.co, .026)]
            shift = sum((shifts[i] * weight for i, weight in nearby), Vector((0., 0.)))
            vertex.co.xy += shift / sum(weight for _, weight in nearby)
        mesh.update()


def fit_vest_lining(shirt, vest):
    """Keep the front of the shirt inside the vest behind its pocket panels."""
    tree = surface(vest)
    for vertex in shirt.vertices:
        point = vertex.co
        panel = (1. - smooth(.245, .295, abs(point.x))) * (1. - smooth(.735, .800, point.z))
        if panel <= 0. or point.y >= -.10:
            continue
        radial = point.xy - WAIST_ORIGIN
        direction = radial.normalized()
        outer = radius(tree, direction, point.z)
        if outer is None:
            continue
        below = radius(tree, direction, point.z - .010)
        above = radius(tree, direction, point.z + .010)
        edge = 1. if below is not None and above is not None else .60
        point.xy -= direction * min(.055, max(0., radial.length - outer + .019)) * edge * panel
    shirt.update()



def skin_under_sleeves(parts, rig):
    """Keep the covered shoulder under the fitted sleeve while preserving the base skin."""
    shirt = parts["Shirt"].data
    shell = surface(shirt)
    lo, hi = bounds(shirt)
    width = max(-lo.x, hi.x)
    height = hi.z - lo.z
    skin = parts["Fitted_skin"]
    covered = skin.copy()
    covered.data = skin.data.copy()
    covered.name = "Fitted_skin_with_sleeves"
    skin.users_collection[0].objects.link(covered)
    bones = rig.data.bones
    for vertex in covered.data.vertices:
        point = vertex.co
        across = abs(point.x) / width
        level = (point.z - lo.z) / height
        overlap = (smooth(.375, .527, across) * (1. - smooth(.816, .975, across))
                   * smooth(.384, .549, level) * (1. - smooth(.921, 1.036, level)))
        if overlap <= 0.:
            continue
        side = "L" if point.x > 0. else "R"
        joint = bones["upper_arm." + side]
        t = max(0., min(1., (point.x - joint.head_local.x) / (joint.tail_local.x - joint.head_local.x)))
        center = joint.head_local.lerp(joint.tail_local, t)
        center.x = point.x
        radial = point - center
        outward = radial.normalized()
        hit, _, _, _ = shell.ray_cast(center + outward * .48, -outward, .48)
        if hit is None:
            continue
        clearance = min(.082, max(.048, radial.length - (hit - center).length + .050))
        point -= outward * clearance * overlap
    covered.data.update()

    jacket = parts["Shirt_long"].data
    outer_shell = surface(jacket)
    jacket_lo, jacket_hi = bounds(jacket)
    end = max(-jacket_lo.x, jacket_hi.x)
    long_sleeves = covered.copy()
    long_sleeves.data = covered.data.copy()
    long_sleeves.name = "Fitted_skin_with_long_sleeves"
    skin.users_collection[0].objects.link(long_sleeves)
    for vertex in long_sleeves.data.vertices:
        point = vertex.co
        x = abs(point.x)
        overlap = smooth(width * .78, width, x) * (1. - smooth(end * .91, end * .985, x))
        if overlap <= 0.:
            continue
        side = "L" if point.x > 0. else "R"
        upper = bones["upper_arm." + side]
        joint = upper if x <= abs(upper.tail_local.x) else bones["forearm." + side]
        along = (point.x - joint.head_local.x) / (joint.tail_local.x - joint.head_local.x)
        center = joint.head_local.lerp(joint.tail_local, max(0., min(1., along)))
        center.x = point.x
        radial = point - center
        outward = radial.normalized()
        hit, _, _, _ = outer_shell.ray_cast(center + outward * .48, -outward, .48)
        if hit is not None:
            clearance = min(.065, max(.035, radial.length - (hit - center).length + .042))
            point -= outward * clearance * overlap
    long_sleeves.data.update()
    return covered, long_sleeves


def seat_pockets(obj, host):
    tree = surface(host.data)
    region = bmesh.new()
    region.from_mesh(obj.data)
    bmesh.ops.remove_doubles(region, verts=list(region.verts), dist=.00005)
    unseen = set(region.verts)
    while unseen:
        initial = unseen.pop()
        pending = [initial]
        island = [initial]
        while pending:
            current = pending.pop()
            for edge in current.link_edges:
                neighbor = edge.other_vert(current)
                if neighbor in unseen:
                    unseen.remove(neighbor)
                    pending.append(neighbor)
                    island.append(neighbor)
        offsets = []
        for vertex in island:
            outer = front(tree, vertex.co.x, vertex.co.z)
            if outer is not None:
                offsets.append(outer.y - vertex.co.y)
        if len(offsets) < max(3, len(island) // 2):
            continue
        offsets.sort()
        inward = min(.055, max(0., offsets[len(offsets) // 5] - .006))
        if inward:
            for vertex in island:
                vertex.co.y += inward
    region.to_mesh(obj.data)
    region.free()
    obj.data.update()


def strap_mesh(obj, hosts, pockets, pack, tank):
    host = hosts[-1]
    lo, hi = bounds(host.data)
    pack_lo, pack_hi = bounds(pack.data)
    _, pocket_hi = bounds(pockets.data)
    height = hi.z - lo.z
    width = .52 * (hi.x - lo.x)
    tank_lo, tank_hi = bounds(tank.data)
    side_limit = max(abs(tank_lo.x), abs(tank_hi.x)) + .015
    # Side rays must hit the torso, rather than the outer end of a wide sleeve.
    layers = []
    for layer in hosts:
        vertices = [v.co.copy() for v in layer.data.vertices]
        tree = BVHTree.FromPolygons(vertices, [tuple(p.vertices) for p in layer.data.polygons
                                    if max(abs(vertices[i].x) for i in p.vertices) <= side_limit])
        indices = KDTree(len(vertices))
        for i, point in enumerate(vertices):
            indices.insert(point, i)
        indices.balance()
        layers.append((layer, tree, indices))
    lead = min(width * .73, pocket_hi.x + width * .085)
    gap = max(.022, width * .050)
    strap_width = width * .064
    front_layers = [tree for _, tree, _ in layers] + [surface(pockets.data)]
    shape = bmesh.new()
    armature_weights = shape.verts.layers.deform.verify()
    obj.vertex_groups.clear()
    group_indices = {}

    def group(name):
        if name not in group_indices:
            group_indices[name] = obj.vertex_groups.new(name=name).index
        return group_indices[name]

    def nearest(point):
        candidates = [(*tree.find_nearest(point), layer, indices) for layer, tree, indices in layers]
        return min(candidates, key=lambda hit: hit[3])

    for side in (-1., 1.):
        def clear_front(point):
            hits = [front(tree, point.x, point.z) for tree in front_layers]
            outside = min((hit.y for hit in hits if hit is not None), default=point.y + gap)
            point.y = min(point.y, outside - max(.031, gap))
            return point

        def sample(x, level, facing):
            z = lo.z + height * level
            outward = Vector((side * facing[0], facing[1], facing[2])).normalized()
            start = Vector((side * x, (lo.y + hi.y) * .12, z))
            hits = [tree.ray_cast(start + outward * 1.2, -outward, 2.4) for _, tree, _ in layers]
            available = [hit for hit in hits if hit[0] is not None]
            if available:
                hit, normal, _, _ = min(available, key=lambda candidate: candidate[3])
            else:
                hit, normal, *_ = nearest(start + outward * .12)
            if normal.dot(outward) < 0.:
                normal = outward
            return hit + normal * gap

        pack_x = max(abs(pack_lo.x), abs(pack_hi.x))
        pack_z = pack_hi.z - pack_lo.z
        points = [
            Vector((side * pack_x * .52, pack_lo.y + .033, pack_hi.z - pack_z * .08)),
            sample(lead * .77, .89, (0., 1., .67)),
            sample(lead * .77, .90, (0., 0., 1.)),
            clear_front(Vector((side * lead * .82, 0., lo.z + height * .85))),
            clear_front(Vector((side * lead * .87, 0., lo.z + height * .72))),
            clear_front(Vector((side * lead, 0., lo.z + height * .58))),
            sample(0., .51, (1., -.17, 0.)),
            sample(0., .48, (1., .70, 0.)),
            Vector((side * pack_x * .82, pack_lo.y + .049, pack_lo.z + pack_z * .25)),
        ]
        route = []
        for index in range(len(points) - 1):
            a, b, c, d = [points[min(len(points) - 1, max(0, i))] for i in range(index-1, index+3)]
            steps = max(3, ceil((c-b).length / .010))
            for step in range(steps):
                t = step / steps
                point = .5 * (2*b + (c-a)*t + (2*a-5*b+4*c-d)*t*t + (3*b-a-3*c+d)*t*t*t)
                if 0 < index < len(points) - 2:
                    for _, tree, _ in layers:
                        near, normal, _, distance = tree.find_nearest(point)
                        if near is not None and distance < .082:
                            depth = (point-near).dot(normal)
                            if depth < gap:
                                point += normal * min(.06, gap-depth)
                if index in (3, 4) or index in (2, 5) and point.y < -.14:
                    clear_front(point)
                route.append(point)
        route.append(points[-1])
        rings = []
        for index, point in enumerate(route):
            tangent = (route[min(index+1, len(route)-1)]-route[max(0, index-1)]).normalized()
            hit, normal, _, _, layer, indices = nearest(point)
            across = tangent.cross(normal).normalized()
            if across.length < .5:
                across = Vector((1., 0., 0.))
            outward = across.cross(tangent).normalized()
            ring = [shape.verts.new(point + across * w + outward * t) for w, t in (
                (-strap_width*.5, 0.), (strap_width*.5, 0.), (strap_width*.5, .006), (-strap_width*.5, .006))]
            # The shoulder follows the cloth while the ends stay fixed to the chest-mounted pack.
            position = index / (len(route)-1)
            fabric_influence = .28*smooth(.08,.23,position)*(1.-smooth(.39,.61,position))
            _, vertex_index, _ = indices.find(hit)
            weights = {"chest": 1. - fabric_influence}
            for assignment in layer.data.vertices[vertex_index].groups:
                name = layer.vertex_groups[assignment.group].name
                weights[name] = weights.get(name, 0.) + assignment.weight * fabric_influence
            for vertex in ring:
                strongest = sorted(weights.items(), key=lambda entry: entry[1], reverse=True)[:4]
                total = sum(value for _, value in strongest)
                for name, value in strongest:
                    if value > 0.:
                        vertex[armature_weights][group(name)] = value / total
            rings.append(ring)
        for a, b in zip(rings, rings[1:]):
            for k in range(4):
                shape.faces.new((a[k], a[k-1], b[k-1], b[k]))
        shape.faces.new(rings[0])
        shape.faces.new(rings[-1][::-1])
    bmesh.ops.recalc_face_normals(shape, faces=list(shape.faces))
    for face in shape.faces:
        face.smooth = True
    material = obj.data.materials[0]
    shape.to_mesh(obj.data)
    shape.free()
    obj.data.materials.clear()
    obj.data.materials.append(material)
    obj.data.update()


def fit_wearables(parts):
    for pocket, host in (("Shirt_details", "Shirt"), ("Vest_details", "Vest")):
        seat_pockets(parts[pocket], parts[host])
    fit_vest_trim(parts)
    for strap, host, pockets in (("Pack_straps", "Shirt", "Shirt_details"),
                                ("Pack_straps_vest", "Vest", "Vest_details")):
        hosts = [parts["Shirt"], parts["Vest"]] if host == "Vest" else [parts["Shirt"]]
        strap_mesh(parts[strap], hosts, parts[pockets], parts["Backpack"], parts["Shirt_tank"])
