"""Clean the current weighted explorer surface and build rigged concept wardrobe meshes.

blender -b manN_hats.blend --python-exit-code 1 -P expedition_wardrobe.py -- OUT.blend [clean|wardrobe|organize]
"""
import math
import os
import sys

import bmesh
import bpy
from mathutils import Vector
from mathutils.kdtree import KDTree

body = bpy.data.objects["Explorer"]
rig = bpy.data.objects["Rig"]
scene = bpy.context.scene
height = max(v.co.z for v in body.data.vertices)
neck = rig.data.bones["head"].head_local.z
shoulder = rig.data.bones["upper_arm.L"].head_local
elbow = rig.data.bones["forearm.L"].head_local
wrist = rig.data.bones["hand.L"].head_local
hip = rig.data.bones["hips"].head_local.z
knee = rig.data.bones["shin.L"].head_local.z
ankle = rig.data.bones["foot.L"].head_local.z

def clean():
    mesh = body.data
    bm = bmesh.new()
    bm.from_mesh(mesh)
    before = len(bm.verts)
    bmesh.ops.remove_doubles(bm, verts=list(bm.verts), dist=0.000006)
    bmesh.ops.dissolve_degenerate(bm, edges=list(bm.edges), dist=0.000004)
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    bmesh.ops.recalc_face_normals(bm, faces=list(bm.faces))
    origin = {v: v.co.copy() for v in bm.verts}
    for strength in (0.41, -0.37, 0.31, -0.28):
        updates = {}
        for v in bm.verts:
            p = origin[v]
            if v.is_boundary or len(v.link_edges) < 3 or p.z < 0.035:
                continue
            face = p.z > neck and p.y < -0.045
            fingers = abs(p.x) > abs(wrist.x) - 0.032
            limit = 0.002 if face or fingers else 0.006
            nearby = [e.other_vert(v).co for e in v.link_edges]
            average = sum(nearby, Vector()) / len(nearby)
            change = v.co + (average - v.co) * strength - p
            if change.length > limit:
                change = change.normalized() * limit
            updates[v] = p + change
        for v, p in updates.items():
            v.co = p
    for f in bm.faces:
        f.smooth = True
    print(f"Cleaned {body.name}: {before} to {len(bm.verts)} vertices; max displacement "
          f"{max((v.co-origin[v]).length for v in bm.verts):.4f} m")
    bm.to_mesh(mesh)
    bm.free()
    if mesh.has_custom_normals:
        mesh.normals_split_custom_set([(0, 0, 0)] * len(mesh.loops))
    mesh.update()

def material(name, hex_color, roughness=0.84):
    mat = bpy.data.materials.new("Expedition " + name)
    mat.use_nodes = True
    color = [int(hex_color[i:i+2], 16) / 255 for i in (0,2,4)]
    shader = mat.node_tree.nodes["Principled BSDF"]
    shader.inputs["Base Color"].default_value = (*[((v+0.055)/1.055)**2.4 if v>0.04045 else v/12.92 for v in color], 1)
    shader.inputs["Roughness"].default_value = roughness
    return mat

def bind(obj, bone=None):
    obj.parent = rig
    if bone:
        vg = obj.vertex_groups.new(name=bone)
        vg.add(list(range(len(obj.data.vertices))), 1.0, "REPLACE")
    arm = obj.modifiers.new("Armature", "ARMATURE")
    arm.object = rig
    return obj

def surface_radius(center, direction, following):
    at = center + direction * 0.9
    hit, loc, _, _ = body.ray_cast(at, -direction)
    distance = (loc-center).dot(direction) if hit else 0.10
    return min(following, max(0.07, distance))

def tube(verts, faces, centers, u, v, offset, cap_radius, count=32, open_front=0, closed=False):
    start = len(verts)
    # A filtered cross-section retains each person's proportions while
    # skipping broken triangles and removing the scan's surface chatter.
    for index, center in enumerate(centers):
        dirs = [u*math.cos(i*math.tau/count)+v*math.sin(i*math.tau/count) for i in range(count)]
        raw = [surface_radius(center,d,cap_radius(index,d)) for d in dirs]
        for i,d in enumerate(dirs):
            radius = max(raw[i]*0.82, (raw[(i-2)%count]+2*raw[(i-1)%count]+3*raw[i]+2*raw[(i+1)%count]+raw[(i+2)%count])/9)
            clearance = offset(d) if callable(offset) else offset
            bend = math.sin(i*4.4+index*0.79)*0.0025 if len(centers)>6 else 0
            verts.append(center+d*(radius+clearance+bend))
    for row in range(len(centers)-1):
        for i in range(count):
            midpoint=(i+0.5)*math.tau/count
            if open_front and math.sin(midpoint)<-0.84 and abs(math.cos(midpoint))<open_front:
                continue
            a=start+row*count+i
            b=start+row*count+(i+1)%count
            faces.append((a,b,b+count,a+count))
    if closed:
        faces.append(tuple(reversed(range(start,start+count))))
        last=start+(len(centers)-1)*count
        faces.append(tuple(range(last,last+count)))

def skin_weights(obj, region=None):
    groups = {}
    for v in obj.data.vertices:
        sources = tree.find_n(v.co, 5)
        accum = {}
        for _, index, distance in sources:
            source = 1.0 / max(0.008, distance)**2
            for weight in body.data.vertices[index].groups:
                name = body.vertex_groups[weight.group].name
                if region:
                    if not region(name):
                        continue
                    if v.co.z < hip - 0.025 and abs(v.co.x) > 0.055:
                        opposite = ".R" if v.co.x > 0 else ".L"
                        if name.endswith(opposite):
                            continue
                accum[name]=accum.get(name,0.0)+source*weight.weight
        filtered = sorted(accum.items(),key=lambda entry:entry[1],reverse=True)[:4]
        if not filtered:
            filtered=[("chest",1.0)]
        total=sum(w for _,w in filtered)
        for name,weight in filtered:
            if name not in groups:
                groups[name]=obj.vertex_groups.new(name=name)
            groups[name].add([v.index],weight/total,"REPLACE")

def sewn(name, verts, faces, textile, region=None):
    obj = geometry(name, verts, faces, [textile])
    # Arms, torsos and mirrored legs can have different winding.
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.recalc_face_normals(bm,faces=list(bm.faces))
    bm.to_mesh(obj.data)
    bm.free()
    skin_weights(obj,region)
    shell = obj.modifiers.new("Turned fabric edges", "SOLIDIFY")
    shell.thickness=0.008
    shell.offset=-1
    obj.modifiers.move(1,0)
    return obj

def torso(name, low, top, width, offset, textile, sleeves=None):
    verts, faces = [], []
    for_belt = name == "Belt"
    zs = [low+(top-low)*i/(3 if for_belt else 11) for i in range(4 if for_belt else 12)]
    tube(verts,faces,[Vector((0,torso_y,z)) for z in zs],Vector((1,0,0)),Vector((0,1,0)),offset,
         lambda i,d: width/max(0.52,abs(d.x)), open_front=0.25 if name=="Vest" else 0)
    if sleeves:
        for side in (-1,1):
            centers=[]
            for i in range(9):
                x = abs(shoulder.x)*0.79 + (sleeves-abs(shoulder.x)*0.79)*i/8
                f = max(0.0,(x-abs(shoulder.x))/(abs(elbow.x)-abs(shoulder.x)))
                centers.append(Vector((side*x,shoulder.y*(1-f)+elbow.y*f,shoulder.z*(1-f)+elbow.z*f)))
            tube(verts,faces,centers,Vector((0,side,0)),Vector((0,0,1)),offset+0.004,
                 lambda i,d: 0.174 if i < 4 else 0.158,24)
    return sewn(name,verts,faces,textile)

def legs(name, low, top, offset, textile, waist=False):
    verts, faces = [], []
    for side in (-1,1):
        b=rig.data.bones["thigh."+("L" if side>0 else "R")].head_local
        y=rig.data.bones["foot."+("L" if side>0 else "R")].head_local.y
        centers=[Vector((b.x,y,low+(top-low)*i/9)) for i in range(10)]
        tube(verts,faces,centers,Vector((1,0,0)),Vector((0,1,0)),offset,
             lambda i,d: abs(b.x)*0.92 if side*d.x<0 else 0.19,32)
    if waist:
        centers=[Vector((0,torso_y,top-0.104+i*0.022)) for i in range(7)]
        tube(verts,faces,centers,Vector((1,0,0)),Vector((0,1,0)),offset+0.012,lambda i,d:0.40)
    return sewn(name,verts,faces,textile,lambda n: n in ("hips","spine","root") or n.startswith(("thigh.","shin.","foot.")))

def geometry(name, verts, faces, mats, indices=None, bone=None):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    scene.collection.objects.link(obj)
    for mat in mats:
        mesh.materials.append(mat)
    for i, face in enumerate(mesh.polygons):
        face.use_smooth = True
        if indices:
            face.material_index = indices[i]
    return bind(obj, bone)

def trim_skin_inside_footwear():
    name = "Explorer_under_footwear"
    if not bpy.data.objects.get(name):
        split_footwear_skin(name)
    hidden = bpy.data.objects[name]
    if hidden.get("collar_weights_applied"):
        return
    # The exposed ankle shares the collar's shin anchor during deep foot flexion.
    for vertex in body.data.vertices:
        if not 0.1329 <= vertex.co.z < 0.176:
            continue
        side = "L" if vertex.co.x > 0 else "R"
        shin = body.vertex_groups["shin." + side]
        blend = min(1.0, (0.176 - vertex.co.z) / 0.033)
        previous = [(weight.group, weight.weight) for weight in vertex.groups]
        for group, weight in previous:
            body.vertex_groups[group].add([vertex.index], weight * (1.0 - blend), "REPLACE")
        shin_weight = dict(previous).get(shin.index, 0.0)
        shin.add([vertex.index], shin_weight * (1.0 - blend) + blend, "REPLACE")
    hidden["collar_weights_applied"] = True


def split_footwear_skin(name):
    hidden = body.copy()
    hidden.data = body.data.copy()
    hidden.name = name
    scene.collection.objects.link(hidden)
    for obj, lower in ((body, True), (hidden, False)):
        mesh = bmesh.new()
        mesh.from_mesh(obj.data)
        bmesh.ops.bisect_plane(mesh, geom=[*mesh.verts, *mesh.edges, *mesh.faces],
                              dist=0.00001, plane_co=(0, 0, 0.133), plane_no=(0, 0, 1),
                              clear_inner=lower, clear_outer=not lower)
        loose = [vertex for vertex in mesh.verts if not vertex.link_faces]
        bmesh.ops.delete(mesh, geom=loose, context="VERTS")
        mesh.to_mesh(obj.data)
        mesh.free()
    hidden.hide_set(True)


def rebuild_footwear():
    for obj in list(scene.objects):
        if obj.type == "MESH" and (obj.name.startswith("Footwear_") or obj.name in ("Boots", "Boot_soles", "Shoe_laces")):
            bpy.data.objects.remove(obj, do_unlink=True)
    trim_skin_inside_footwear()
    for name, upper, tread, welt, cord, collar, sole in [
        ("field", "604231", "30251e", "6d5037", "d2ad80", 0.167, 0.039),
        ("hiker", "c1a06a", "41352b", "9b794f", "f0d096", 0.196, 0.052),
        ("sneaker", "334271", "4a474a", "d5c3a0", "e7dcc4", 0.147, 0.047),
    ]:
        verts, faces, slots = [], [], []
        sections = []
        count = 32
        for side in ("L", "R"):
            start = len(verts)
            foot = rig.data.bones["foot." + side].head_local
            direction = 1 if side == "L" else -1
            width = min(0.132, abs(foot.x) - 0.030)
            # A long toe box, narrower heel and tucked-in ankle define the side profile.
            profile = [
                (0.008, 0.91, 0.234, 0.108, 1),
                (0.017, 1.00, 0.253, 0.123, 1),
                (sole - 0.014, 1.00, 0.254, 0.126, 2),
                (sole, 0.96, 0.249, 0.122, 0),
                (sole + 0.030, 0.91, 0.236, 0.115, 0),
                (sole + 0.054, 0.80, 0.172, 0.107, 0),
                (collar - 0.018, 0.98, 0.171, 0.142, 0),
                (collar, 1.00, 0.159, 0.137, 2),
                (collar + 0.004, 0.81, 0.135, 0.116, 2),
                (collar - 0.012, 0.78, 0.129, 0.112, 0),
            ]
            if name == "sneaker":
                profile[4:6] = [(0.074, 0.87, 0.224, 0.110, 0), (0.092, 0.79, 0.162, 0.104, 0)]
            if name == "hiker":
                profile[5] = (sole + 0.053, 0.86, 0.184, 0.111, 2)
            for z, span, toe, heel, slot in profile:
                for i in range(count):
                    t = i * math.tau / count
                    forward = math.cos(t)
                    across = math.sin(t)
                    tip_lift = (0.009 if name == "hiker" else 0.015) * max(0, forward)**5
                    lug = 0.006 if name == "hiker" and z < 0.022 and i % 4 in (1, 2) else 0.0
                    verts.append(Vector((
                        foot.x + (width * span + lug) * across * (0.96 + 0.10 * forward) + direction * 0.020 * max(0, forward),
                        foot.y - forward * ((toe if forward > 0 else heel) + lug),
                        z + tip_lift * (1.0 if z < 0.11 else 0.30),
                    )))
            faces.append(tuple(range(start + count - 1, start - 1, -1)))
            slots.append(1)
            for row in range(len(profile) - 1):
                for i in range(count):
                    a = start + row * count + i
                    b = start + row * count + (i + 1) % count
                    faces.append((a, b, b + count, a + count))
                    slots.append(profile[row][4])
            # Laces sit on the sloped instep between the toe cap and the tongue.
            def lace_point(z, angle):
                for low, high in zip(profile, profile[1:]):
                    if low[0] <= z <= high[0]:
                        mix = (z-low[0])/(high[0]-low[0])
                        span = low[1] + (high[1] - low[1]) * mix
                        toe = low[2] + (high[2] - low[2]) * mix
                        return Vector((foot.x + width * span * math.sin(angle) + direction * 0.019,
                                       foot.y - toe * math.cos(angle) - 0.006, z + 0.003))
                raise ValueError(f"Invalid lace height for {name}: {z}")

            for index in range(3 if name == "sneaker" else 4):
                t = index / (2 if name == "sneaker" else 3)
                z = (0.081 if name == "sneaker" else sole + 0.041) + t * (0.025 if name == "sneaker" else collar - sole - 0.065)
                skew = 0.006 * (-1)**index
                a = lace_point(z, -0.46)
                b = lace_point(z + skew, 0.46)
                center = lace_point(z + skew * 0.5, 0.0)
                base = len(verts)
                for point in (a, center, b):
                    verts.extend(point + Vector((0, math.cos(i*math.tau/8), math.sin(i*math.tau/8))) * 0.0055 for i in range(8))
                for row in range(2):
                    for i in range(8):
                        j = base + row*8+i
                        k = base + row*8+(i+1)%8
                        faces.append((j,k,k+8,j+8))
                        slots.append(3)
            sections.append((side, foot.y, start, len(verts)))
        obj = geometry("Footwear_" + name, verts, faces, [
            material(name + " upper", upper, 0.90), material(name + " tread", tread),
            material(name + " welt", welt), material(name + " laces", cord),
        ], slots)
        for side, heel_center, start, end in sections:
            foot_group = obj.vertex_groups.new(name="foot." + side)
            shin_group = obj.vertex_groups.new(name="shin." + side)
            for index in range(start, end):
                p = verts[index]
                ankle_weight = min(1.0, max(0.0, (p.z - 0.092) / 0.041))
                if p.z < collar - 0.018 and p.y < heel_center - 0.165:
                    ankle_weight *= max(0.0, 1.0 + (p.y - heel_center + 0.165) / 0.08)
                foot_group.add([index], 1 - ankle_weight, "REPLACE")
                if ankle_weight > 0:
                    shin_group.add([index], ankle_weight, "REPLACE")
        obj.hide_set(name != "field")

def patches(name, specs, mats, rigid=None):
    verts, faces, slots = [], [], []
    for center, size, slot in specs:
        start = len(verts)
        verts.extend(tuple(center[k] + sign[k]*size[k]/2 for k in range(3))
                     for sign in ((-1,-1,-1),(1,-1,-1),(1,1,-1),(-1,1,-1),(-1,-1,1),(1,-1,1),(1,1,1),(-1,1,1)))
        faces.extend(tuple(start+j for j in f) for f in ((3,2,1,0),(0,1,5,4),(1,2,6,5),(2,3,7,6),(3,0,4,7),(4,5,6,7)))
        slots.extend([slot]*6)
    obj = geometry(name, verts, faces, mats, slots, rigid)
    if not rigid:
        groups = {}
        for v in obj.data.vertices:
            _, index, _ = tree.find(v.co)
            for weight in sorted(body.data.vertices[index].groups, key=lambda w: w.weight, reverse=True)[:4]:
                key = body.vertex_groups[weight.group].name
                group = groups.get(key)
                if group is None:
                    group = obj.vertex_groups.new(name=key)
                    groups[key] = group
                group.add([v.index], weight.weight, "REPLACE")
    bevel = obj.modifiers.new("Rounded stitched edges", "BEVEL")
    bevel.width = 0.026 if name.startswith(("Backpack","Vest","Shirt","Hip")) else 0.012
    bevel.segments = 3
    bevel.affect = "EDGES"
    obj.modifiers.move(len(obj.modifiers)-1, 0)
    return obj

def front(x, z):
    hit, pos, _, _ = body.ray_cast(Vector((x,-2,z)), Vector((0,1,0)))
    return pos.y if hit else -0.13

def garment_front(name, x, z):
    surface = bpy.data.objects[name]
    hit, pos, _, _ = surface.ray_cast(Vector((x, -2, z)), Vector((0, 1, 0)))
    return pos.y if hit else front(x, z) - 0.029


def rebuild_bandana():
    global head_x, head_y
    for obj in list(scene.objects):
        if obj.type == "MESH" and obj.name.startswith("Bandana"):
            bpy.data.objects.remove(obj, do_unlink=True)
    z = neck + (height - neck) * 0.60
    section = [v.co for v in body.data.vertices if abs(v.co.z - z) < 0.034]
    head_x = (min(v.x for v in section) + max(v.x for v in section)) * 0.5
    head_y = (min(v.y for v in section) + max(v.y for v in section)) * 0.5
    if "bandana_drape" not in rig.data.bones:
        bpy.context.view_layer.objects.active = rig
        bpy.ops.object.mode_set(mode="EDIT")
        bones = rig.data.edit_bones
        drape = bones.new("bandana_drape")
        drape.parent = bones["chest"]
        drape.head = (head_x, head_y, neck)
        drape.tail = (head_x, head_y, neck - 0.12)
        bpy.ops.object.mode_set(mode="OBJECT")
    bandana(material("scarf", "bd3a30"))
    for obj in scene.objects:
        if obj.type != "MESH" or not obj.name.startswith("Bandana"):
            continue
        bpy.context.view_layer.objects.active = obj
        for modifier in list(obj.modifiers):
            if modifier.type == "SOLIDIFY":
                bpy.ops.object.modifier_apply(modifier=modifier.name)


def bandana(cloth):
    verts, faces, slots = [], [], []
    segments, rows = 64, 16
    head_span = height - neck
    for row in range(rows + 1):
        v = row / rows
        for i in range(segments):
            t = i * math.tau / segments
            forward = max(0, math.cos(t - 0.10))
            top = neck + head_span * (0.14 + 0.15 * forward)
            bottom = neck - head_span * (0.23 + 0.46 * forward**4)
            bottom += head_span * 0.037 * math.sin(t * 3)
            z = top + (bottom-top) * v
            radial = Vector((math.sin(t),-math.cos(t),0))
            at = Vector((head_x, head_y, max(z, neck + head_span * 0.10)))
            hit, loc, _, _ = body.ray_cast(at + radial, -radial)
            radius = (loc - at).dot(radial) if hit else head_span * 0.63
            if z < neck:
                radius += min(neck - z, head_span * 0.20) * 0.23
            diagonal = v + math.sin(t * 2 - 0.35) * 0.095 * v
            folds = math.sin(math.tau * (diagonal * 2.35 + 0.05)) * 0.008
            folds += math.sin(t * 9 - v * 3) * 0.004 * v
            p = at + radial * (radius + 0.034 + folds)
            p.z = z
            if z < neck and forward > 0.35:
                for garment in ("Shirt", "Shirt_long", "Vest", "Shirt_collar"):
                    obj = bpy.data.objects.get(garment)
                    if obj:
                        hit, surface, _, _ = obj.ray_cast(Vector((p.x, -2, z)), Vector((0, 1, 0)))
                        if hit:
                            clearance = 0.060 + 0.033 * v * forward
                            p.y = min(p.y, surface.y - clearance - folds * 0.35)
            verts.append(p)
    for row in range(rows):
        for i in range(segments):
            a = row*segments+i
            b = row*segments+(i+1)%segments
            faces.append((b,a,a+segments,b+segments))
            slots.append(0)
    def bind_cloth(obj):
        groups = [obj.vertex_groups.new(name=name) for name in ("head", "chest", "bandana_drape")]
        for vertex in obj.data.vertices:
            z = vertex.co.z
            blend = min(1.0, max(0.0, (neck + head_span * 0.13 - z) / (head_span * 0.47)))
            blend = blend * blend * (3 - 2 * blend)
            hem = min(1.0, max(0.0, (neck - z) / (head_span * 0.55)))
            for group, weight in zip(groups, (1 - blend, blend * (1 - hem), blend * hem)):
                if weight > 0:
                    group.add([vertex.index], weight, "REPLACE")
        return obj

    bib = bind_cloth(geometry("Bandana",verts,faces,[cloth],slots))
    sol = bib.modifiers.new("Folded scarf edge","SOLIDIFY")
    sol.thickness = 0.008
    bib.modifiers.move(1,0)

    def sample(column, row):
        column *= segments / 48
        c = math.floor(column)
        row *= rows / 4
        r = min(rows - 1, math.floor(row))
        f, g = column-c, row-r
        left = verts[r*segments+c%segments].lerp(verts[(r+1)*segments+c%segments],g)
        right = verts[r*segments+(c+1)%segments].lerp(verts[(r+1)*segments+(c+1)%segments],g)
        p = left.lerp(right,f)
        p.y -= 0.009
        return p
    print_verts, print_faces = [],[]
    for column,row in [(-6.0,0.9),(-3.9,1.65),(-1.9,0.85),(0,1.75),(2.05,0.8),(4,1.55),(6,0.9),(-1.45,2.65),(1.55,2.7)]:
        base = len(print_verts)
        print_verts.extend(sample(column+dx,row+dy) for dx,dy in [(0,-0.43),(-0.63,0),(0,0.39),(0.63,0)])
        print_faces.append((base,base+1,base+2,base+3))
    bind_cloth(geometry("Bandana_pattern",print_verts,print_faces,[material("scarf print","dca395")]))


    motifs = {
        "Bandana_flowers": [(-0.35,-0.12),(-0.26,-0.30),(0,-0.22),(0.24,-0.31),
                            (0.36,-0.08),(0.23,0.10),(0.18,0.29),(-0.13,0.28),(-0.23,0.12)],
        "Bandana_leaves": [(-0.32,-0.26),(-0.03,-0.27),(0.27,-0.09),
                           (0.34,0.24),(0.10,0.28),(-0.24,0.10)],
    }
    for name, shape in motifs.items():
        inks, designs = [], []
        for column,row in [(-6,0.86),(-3.7,1.53),(-2,0.85),(0,1.77),
                           (2,0.82),(4.0,1.56),(6,0.90),(-1.6,2.67),(1.5,2.68)]:
            base = len(inks)
            inks.extend(sample(column + x, row + y) for x,y in shape)
            designs.append(tuple(range(base, base + len(shape))))
        bind_cloth(geometry(name, inks, designs, [material(name, "d8ab82")]))

    checker, checks = [],[]
    for row in range(1,4):
        for column in range(-7,7):
            if (row+column)%2:
                continue
            base=len(checker)
            checker.extend(sample(column+dx,row+dy) for dx,dy in [(-0.45,-0.40),(-0.45,0.40),(0.45,0.40),(0.45,-0.40)])
            checks.append((base,base+1,base+2,base+3))
    bind_cloth(geometry("Bandana_checks",checker,checks,[material("checker print","ffc247")]))
    emblem=[sample(x,y) for x,y in [(-1.05,1.23),(-1.45,1.59),(-1.38,2.03),(-0.73,2.23),(-0.68,2.65),
           (0.68,2.65),(0.73,2.23),(1.38,2.03),(1.45,1.59),(1.05,1.23)]]
    skull_faces=[tuple(range(10))]
    skull_slots=[0]
    for dx in (-0.64,0.64):
        base=len(emblem)
        for x,y in [(0,-0.17),(-0.27,0),(0,0.17),(0.27,0)]:
            p=sample(x+dx,y+1.86)
            p.y-=0.007
            emblem.append(p)
        skull_faces.append((base,base+1,base+2,base+3))
        skull_slots.append(1)
    obj=bind_cloth(geometry("Bandana_skull",emblem,skull_faces,[material("skull ivory","e8ddf7"),material("skull cutouts","4c3275")],skull_slots))
    for slot in obj.data.materials:
        slot.use_backface_culling=False

    # The rear overlap pinches into a knot with two folded fabric ends.
    knot = verts[segments * 4 + segments // 2].copy()
    knot.y += 0.012
    knot_verts, knot_faces = [], []
    tube(knot_verts, knot_faces, [knot + Vector((x, 0, 0)) for x in (-0.029, -0.012, 0.012, 0.029)],
         Vector((0, 1, 0)), Vector((0, 0, 1)), 0.0,
         lambda row, direction: (0.012, 0.029, 0.025, 0.010)[row], count=12, closed=True)
    bind_cloth(geometry("Bandana_knot", knot_verts, knot_faces, [cloth]))
    tail_verts, tail_faces = [], []
    for side in (-1, 1):
        base = len(tail_verts)
        for row in range(7):
            t = row / 6
            for across in (-1, 0, 1):
                tail_verts.append(knot + Vector((
                    side * (0.015 + t * 0.042) + across * (0.018 - t * 0.012),
                    0.017 + t * 0.029 + (1 - abs(across)) * 0.007,
                    -t * (0.087 if side < 0 else 0.065) + across * 0.006 * t,
                )))
        for row in range(6):
            for col in range(2):
                a = base + row * 3 + col
                tail_faces.append((a, a + 3, a + 4, a + 1))
    tails = bind_cloth(geometry("Bandana_tails", tail_verts, tail_faces, [cloth]))
    solid = tails.modifiers.new("Cloth thickness", "SOLIDIFY")
    solid.thickness = 0.005
    tails.modifiers.move(1, 0)


def hat(name, profile, crown, strap):
    verts, faces, slots = [], [], []
    n = 48
    for row, (rx, ry, z, _) in enumerate(profile):
        for i in range(n):
            t = i*math.tau/n
            edge = max(0, 1.0 - row * 0.40)
            if name == "Hat_bucket":
                curve = edge * (0.052 * max(0.0, math.cos(t)) - 0.032 * math.cos(2*t + 0.5)
                                + 0.016 * math.sin(3*t - 0.2))
            elif name == "Hat_ranger":
                curve = edge * -0.040 * math.cos(2*t) - (1.0-edge) * 0.019 * math.cos(2*t)
            elif name in ("Hat_pith", "Hat_navy"):
                curve = edge * -0.019 * math.cos(t)
            else:
                curve = 0.0
            verts.append((head_x+rx*math.sin(t), head_y-ry*math.cos(t), z+curve))
    for row in range(len(profile)-1):
        for i in range(n):
            a = row*n+i
            b = row*n+(i+1)%n
            faces.append((a,b,b+n,a+n))
            slots.append(profile[row][3])
    faces.append(tuple(range((len(profile)-1)*n,len(profile)*n)))
    slots.append(0)
    obj = geometry(name,verts,faces,[crown,strap],slots,"head")
    sol = obj.modifiers.new("Headwear thickness","SOLIDIFY")
    sol.thickness = 0.019
    obj.modifiers.move(1,0)
    return obj

def rebuild_hats():
    global head_x, head_y
    for obj in list(scene.objects):
        if obj.type == "MESH" and obj.name.startswith("Hat_"):
            bpy.data.objects.remove(obj, do_unlink=True)
    z = neck + (height-neck)*0.60
    heads = [v.co for v in body.data.vertices if abs(v.co.z-z)<0.034]
    head_x = (min(v.x for v in heads)+max(v.x for v in heads))*0.5
    head_y = (min(v.y for v in heads)+max(v.y for v in heads))*0.5
    rx = (max(v.x for v in heads)-min(v.x for v in heads))*0.5
    ry = (max(v.y for v in heads)-min(v.y for v in heads))*0.5
    leather = material("hat straps", "48382b")
    brass = material("hat buckles", "b9945c", 0.52)
    olive = material("cap embroidery", "69734a")
    eyewear("Hat_goggles", z + 0.169, rx, leather, material("goggle lenses", "566375", 0.31), ry * 1.26)
    for name, color, brim, drop, rise in [
        ("Hat_pith", "d4ba82", 1.62, 0.069, 0.115),
        ("Hat_ranger", "82553a", 1.85, 0.027, 0.128),
        ("Hat_bucket", "69754a", 1.63, 0.091, 0.082),
        ("Hat_navy", "494f65", 1.43, 0.080, 0.105),
    ]:
        seat = z + (0.027 if name == "Hat_pith" else 0.015)
        top = max(height + rise, seat + 0.24)
        rings = [(1.20, 1.21, 0.043), (1.15, 1.15, 0.085)]
        if name == "Hat_pith":
            rings += [(1.10,1.11,0.42), (1.00,1.01,0.61), (0.83,0.83,0.79),
                      (0.61,0.61,0.92), (0.33,0.35,0.98), (0.08,0.09,1.0)]
        elif name == "Hat_ranger":
            rings += [(1.08,1.10,0.45), (1.00,1.03,0.76), (0.86,0.90,0.96),
                      (0.70,0.79,1.0), (0.44,0.64,0.98), (0.14,0.32,0.96)]
        else:
            rings += [(1.07,1.11,0.46), (0.99,1.03,0.71), (0.91,0.96,0.87),
                      (0.81,0.85,0.97), (0.58,0.65,1.0), (0.13,0.14,1.0)]
        profile = [(rx * brim, ry * (brim - 0.04), seat - drop, 0),
                   (rx * (brim - 0.05), ry * (brim - 0.09), seat - drop + 0.014, 0),
                   (rx * rings[0][0], ry * rings[0][1], seat + rings[0][2], 1),
                   (rx * rings[1][0], ry * rings[1][1], seat + rings[1][2], 0)]
        profile.extend((rx*w, ry*d, seat + (top-seat)*h, 0) for w,d,h in rings[2:])
        hat(name, profile, material(name, color), leather)
        buckle_y = head_y - ry * 1.18
        patches(name + "_buckle", [((head_x,buckle_y,seat+0.062),(0.076,0.025,0.044),0),
                                    ((head_x,buckle_y-0.014,seat+0.062),(0.042,0.016,0.023),1)],
                [brass,leather], "head")

    cap = material("cap red","ae4035")
    cap_front = material("cap front","e8dbbc")
    cap_obj = hat("Hat_cap", [(rx*1.07,ry*1.06,z,0),(rx*1.05,ry*1.06,z+0.05,0),
                    (rx*1.01,ry*1.01,height+0.012,0),(rx*0.84,ry*0.87,height+0.079,0),(rx*0.55,ry*0.60,height+0.106,0),(rx*0.13,ry*0.15,height+0.117,0)],cap,cap_front)
    for face in cap_obj.data.polygons:
        y = sum(cap_obj.data.vertices[i].co.y for i in face.vertices) / len(face.vertices)
        if y < head_y - ry * 0.43:
            face.material_index = 1
    logo_y=head_y-ry*1.074
    logo_z=z+0.104
    points=[(-0.032,0.006),(-0.019,0.007),(-0.030,0.025),(-0.015,0.025),(0,0.049),
            (0.015,0.025),(0.03,0.025),(0.019,0.007),(0.032,0.006),(0.009,0.006),(0.008,-0.014),
            (-0.008,-0.014),(-0.009,0.006)]
    geometry("Hat_cap_logo",[(head_x+x,logo_y,logo_z+z) for x,z in points],
             [tuple(reversed(range(len(points))))],[olive],bone="head")
    # A forward visor with its own rounded outline.
    verts = [(head_x,head_y-ry*0.88,z-0.01)]
    for i in range(21):
        t = i*math.pi/20
        verts.append((head_x+rx*0.91*math.cos(t),head_y-ry*(0.79+0.85*math.sin(t)),z-0.017-0.021*math.sin(t)))
    obj = geometry("Hat_cap_visor",verts,[(0,i+1,i) for i in range(1,21)],[cap],bone="head")
    sol = obj.modifiers.new("Visor thickness","SOLIDIFY")
    sol.thickness=0.025
    obj.modifiers.move(1,0)

    for obj in scene.objects:
        if obj.type == "MESH" and obj.name.startswith("Hat_"):
            bpy.context.view_layer.objects.active = obj
            for modifier in list(obj.modifiers):
                if modifier.type in {"BEVEL", "SOLIDIFY"}:
                    bpy.ops.object.modifier_apply(modifier=modifier.name)



def eyewear(name, z, width, tint, lens, hat_depth=0.0):
    front_y = head_y - width * 1.03
    verts, faces, slots = [], [], []
    for side in (-1,1):
        center = (head_x + side * width * 0.38, head_y - hat_depth if hat_depth else front_y, z)
        radius = width * (0.34 if hat_depth else 0.31)
        if hat_depth:
            front_y = center[1] - 0.004
        offset = len(verts)
        for scale, depth in ((1.0, 0), (0.79,-0.015)):
            for i in range(22):
                angle = i * math.tau / 22
                x,y=math.cos(angle),math.sin(angle)
                if name == "Glasses_sun":
                    x,y=math.copysign(abs(x)**0.45,x),math.copysign(abs(y)**0.54,y)*0.72
                swept = abs(center[0] - head_x + x * radius * scale) if hat_depth else 0.0
                verts.append((center[0]+x*radius*scale,center[1]+depth+swept*0.31,center[2]+y*radius*scale))
        for i in range(22):
            j=(i+1)%22
            faces.append((offset+i,offset+j,offset+j+22,offset+i+22))
            slots.append(0)
        if lens:
            faces.append(tuple(range(offset+22, offset+44)))
            slots.append(1)
    obj = geometry(name, verts, faces, [tint, lens or tint], slots, "head")
    sol = obj.modifiers.new("Frame depth","SOLIDIFY")
    sol.thickness = 0.015
    obj.modifiers.move(1,0)
    patches(name+"_bridge", [((head_x,front_y,z+0.013),(width*0.26,0.029,0.018),0)],[tint],"head")

def seam_strip(name, coords, width, textile, garment="Shirt"):
    verts, faces = [], []
    for x,z,offset in coords:
        verts.extend((x+dx,garment_front(garment,x+dx,z)-offset,z) for dx in (-width*0.5,width*0.5))
    for i in range(len(coords)-1):
        j=i*2
        faces.append((j,j+1,j+3,j+2))
    return sewn(name,verts,faces,textile)

def pointed_collar(z, textile):
    verts, faces = [], []
    for side in (-1,1):
        base=len(verts)
        layout=[(0.038,z),(0.11,z+0.014),(abs(shoulder.x)*0.69,z-0.035),
                (abs(shoulder.x)*0.48,z-0.136),(0.062,z-0.082)]
        verts.extend((side*x,garment_front("Shirt",side*x,height)-0.014,height) for x,height in layout)
        order=(0,1,2,3,4) if side>0 else (4,3,2,1,0)
        faces.append(tuple(base+i for i in order))
    return sewn("Shirt_collar",verts,faces,textile)

def sleeve_cuffs(name, end, clearance, textile):
    verts, faces=[],[]
    for side in (-1,1):
        centers=[]
        for i in range(4):
            x=end-0.047 + i*0.017
            f=max(0,(x-abs(shoulder.x))/(abs(elbow.x)-abs(shoulder.x)))
            centers.append(Vector((side*x,shoulder.y*(1-f)+elbow.y*f,shoulder.z*(1-f)+elbow.z*f)))
        tube(verts,faces,centers,Vector((0,side,0)),Vector((0,0,1)),clearance,lambda i,d:0.158,24)
    return sewn(name,verts,faces,textile)

def split_covered_skin(hem, collar, sleeve):
    # Only fully covered triangles are removed from the dressed silhouette.
    # Blender retains every triangle in separate hidden layers for editing.
    predicates=[
        ("Explorer_under_uniform",lambda p: (
          hem+0.060 < p.z < collar-0.11 and abs(p.x)<abs(shoulder.x)*0.78
          or p.z<ankle+0.016
          or knee+0.095<p.z<hem-0.042 and abs(p.x)<0.32
        )),
        ("Explorer_under_long_sleeves",lambda p: sleeve+0.042<abs(p.x)<abs(wrist.x)-0.13),
    ]
    for name,predicate in predicates:
        mesh=body.data
        region=bmesh.new()
        region.from_mesh(mesh)
        face_set=[f for f in region.faces if all(predicate(v.co) for v in f.verts)]
        if not face_set:
            region.free()
            continue
        obj=body.copy()
        obj.data=mesh.copy()
        obj.name=name
        scene.collection.objects.link(obj)
        selected=set(face_set)
        bmesh.ops.delete(region,geom=[f for f in region.faces if f not in selected],context="FACES")
        region.to_mesh(obj.data)
        region.free()
        remainder=bmesh.new()
        remainder.from_mesh(mesh)
        bmesh.ops.delete(remainder,geom=[f for f in remainder.faces if all(predicate(v.co) for v in f.verts)],context="FACES")
        remainder.to_mesh(mesh)
        remainder.free()
        mesh.update()

def restore_skin_sections():
    sections = [bpy.data.objects.get(name) for name in
                ("Explorer_under_uniform", "Explorer_under_long_sleeves", "Explorer_under_footwear")]
    sections = [obj for obj in sections if obj is not None]
    if not sections:
        return
    bpy.ops.object.select_all(action="DESELECT")
    for obj in [body, *sections]:
        obj.hide_set(False)
        obj.select_set(True)
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.join()


def chest_print(hem, collar, textile):
    # The asymmetric spruce emblem follows the shirt surface like a print.
    source = bpy.data.objects["Shirt"]
    center = abs(shoulder.x) * 0.23
    base = hem + (collar - hem) * 0.33
    outline = [(-0.013, 0), (-0.013, 0.027), (-0.055, 0.027), (-0.028, 0.062),
               (-0.047, 0.062), (-0.021, 0.093), (-0.033, 0.093), (0, 0.144),
               (0.033, 0.093), (0.021, 0.093), (0.047, 0.062), (0.028, 0.062),
               (0.055, 0.027), (0.013, 0.027), (0.013, 0)]
    def sample(point):
        x = center + point[0]
        z = base + point[1]
        hit, pos, _, _ = source.ray_cast(Vector((x, -2, z)), Vector((0, 1, 0)))
        return (x, pos.y - 0.007 if hit else front(x, z) - 0.032, z)
    from mathutils.geometry import tessellate_polygon
    vectors = [Vector((x, z, 0)) for x, z in outline]
    triangles = tessellate_polygon([vectors])
    lookup = {tuple(v): index for index, v in enumerate(vectors)}
    faces = [tuple(v if isinstance(v, int) else lookup[tuple(v)] for v in reversed(triangle)) for triangle in triangles]
    # Subdivide before projection so large triangles cannot cut through the curved shirt.
    mesh = bmesh.new()
    points = [mesh.verts.new((x, 0, z)) for x, z in outline]
    for face in faces:
        mesh.faces.new([points[i] for i in face])
    bmesh.ops.subdivide_edges(mesh, edges=list(mesh.edges), cuts=3, use_grid_fill=True)
    mesh.verts.index_update()
    vertices = [sample((vertex.co.x, vertex.co.z)) for vertex in mesh.verts]
    projected_faces = [tuple(vertex.index for vertex in face.verts) for face in mesh.faces]
    mesh.free()
    return sewn("Shirt_tree", vertices, projected_faces, textile)


def wardrobe():
    global tree, head_x, head_y, torso_y
    restore_skin_sections()
    torso_y = rig.data.bones["thigh.L"].head_local.y
    for obj in list(scene.objects):
        if obj.type == "MESH" and obj.name not in (body.name,"Explorer_eyes"):
            bpy.data.objects.remove(obj, do_unlink=True)
    tree = KDTree(len(body.data.vertices))
    for v in body.data.vertices:
        tree.insert(v.co,v.index)
    tree.balance()
    cream = material("canvas", "d8c59e")
    trim = material("collars and cuffs","a38f66")
    edge_canvas = material("turned canvas","c4ae7a")
    dark_trim = material("dark folded trim","68563b")
    olive = material("olive canvas","69734a")
    charcoal = material("blue-black","444959")
    boot = material("leather","70503a",0.72)
    metal = material("brass","b9945c",0.50)
    sleeve = abs(shoulder.x) + (abs(elbow.x) - abs(shoulder.x))*0.57
    hem = hip + 0.022
    collar = neck - 0.045
    torso("Shirt",hem,collar,abs(shoulder.x)*1.04,0.028,cream,sleeve)
    torso("Shirt_long",hem,collar,abs(shoulder.x)*1.04,0.031,cream,abs(wrist.x)-0.085)
    torso("Vest",hem+0.023,collar-0.017,abs(shoulder.x)*1.02,0.055,olive)
    pointed_collar(collar-0.036,edge_canvas)
    sleeve_cuffs("Shirt_cuffs",sleeve,0.039,edge_canvas)
    sleeve_cuffs("Jacket_cuffs",abs(wrist.x)-0.085,0.048,dark_trim)
    seam_strip("Shirt_placket",[(0,hem+0.06+i*(collar-hem-0.105)/12,0.012) for i in range(13)],0.031,dark_trim)
    field_panel = [(0, hem+0.055+i*(collar-hem-0.078)/16, 0.012) for i in range(17)]
    seam_strip("Field_shirt_panel", field_panel, 0.102, charcoal)
    for side,name in ((-1,"Vest_binding_L"),(1,"Vest_binding_R")):
        seam_strip(name,[(side*(0.061+0.038*(i/11)**4),hem+0.07+i*(collar-hem-0.15)/11,0.012)
                         for i in range(12)],0.021,dark_trim,"Vest")
    legs("Shorts",knee+0.008,hem+0.026,0.033,olive,True)
    legs("Pants",ankle+0.031,hem+0.026,0.038,charcoal,True)
    rebuild_footwear()
    legs("Trouser_turnups",ankle+0.041,ankle+0.112,0.053,charcoal)
    chest_print(hem,collar,material("spruce print","536241"))
    torso("Belt",hem-0.014,hem+0.056,0.43,0.056,boot)
    pockets=[]
    for side in ("L","R"):
        x=rig.data.bones["thigh."+side].head_local.x
        z=(knee+hip)*0.50
        pockets.extend([((x,front(x,z)-0.050,z),(0.096,0.032,0.090),0),
                        ((x,front(x,z+0.037)-0.064,z+0.037),(0.113,0.025,0.031),1)])
    patches("Pants_cargo_pockets",pockets,[cream,trim])
    buckle_z = hem+0.023
    patches("Belt_buckle",[((0,front(0,buckle_z)-0.062,buckle_z),(0.108,0.027,0.061),0),
                          ((0,front(0,buckle_z)-0.077,buckle_z),(0.068,0.019,0.030),1)], [metal,boot])
    for name, fabric, garment in [("Shirt_details",cream,"Shirt"),("Vest_details",olive,"Vest")]:
        details = []
        pocket_z = hem + (collar-hem)*0.49
        for side in (-1,1):
            x = side*abs(shoulder.x)*0.55
            details.extend([((x,garment_front(garment,x,pocket_z)-0.015,pocket_z),(0.132,0.017,0.111),0),
                            ((x,garment_front(garment,x,pocket_z+0.047)-0.021,pocket_z+0.047),(0.140,0.020,0.034),1),
                            ((x,garment_front(garment,x,pocket_z+0.023)-0.031,pocket_z+0.023),(0.020,0.013,0.019),2)])
        if name == "Shirt_details":
            for i in range(4):
                z = hem + 0.10 + i*(collar-hem)*0.14
                details.append(((0,garment_front("Shirt",0,z)-0.021,z),(0.023,0.017,0.023),2))
        else:
            for side in (-1,1):
                x=side*abs(shoulder.x)*0.56
                z=hem+0.114
                details.append(((x,garment_front("Vest",x,z)-0.021,z),(0.149,0.026,0.082),0))
        patches(name,details,[fabric,trim,metal])
    zip_parts = []
    for i in range(14):
        z = hem + (collar - hem) * (i + 1) / 16
        zip_parts.append(((0, front(0,z)-0.040,z),(0.025,0.024,0.023),0))
    patches("Jacket_zip", zip_parts, [material("zipper tape","665543")])
    flowers = []
    for side in (-1,1):
        for i in range(3):
            z = hem + (collar-hem)*(0.25+i*0.22)
            x = side * abs(shoulder.x)*(0.27 if i%2 else 0.58)
            for petal in range(5):
                angle = petal*math.tau/5
                px, pz = x+0.021*math.cos(angle),z+0.021*math.sin(angle)
                flowers.append(((px,front(px,pz)-0.034,pz),(0.023,0.013,0.023),0))
            flowers.append(((x,front(x,z)-0.036,z),(0.014,0.015,0.014),1))
    patches("Shirt_flowers",flowers,[material("ivory flowers","f3dfbf"),metal])
    hood_z=collar-0.055
    patches("Jacket_hood", [((0,0.18,hood_z),(abs(shoulder.x)*1.23,0.24,0.17),0)], [cream])
    pack_z=hem+(collar-hem)*0.48
    hit, back, _, _=body.ray_cast(Vector((0,1.4,pack_z)),Vector((0,-1,0)))
    back_y=back.y+0.10 if hit else 0.33
    pack_width=abs(shoulder.x)*1.48
    patches("Backpack", [((0,back_y,pack_z),(pack_width,0.232,0.40),0),
                         ((0,back_y+0.111,pack_z-0.063),(pack_width*0.82,0.103,0.205),1),
                         ((0,back_y+0.153,pack_z+0.026),(pack_width*0.88,0.049,0.074),2),
                         ((0,back_y+0.187,pack_z+0.006),(0.054,0.017,0.038),3)], [boot,olive,dark_trim,metal])
    utility=[]
    for side in (-1,1):
        x=side*abs(shoulder.x)*0.78
        z=hem-0.025
        utility.extend([((x,front(x,z)-0.036,z),(0.104,0.078,0.142),0),
                        ((x,front(x,z+0.059)-0.061,z+0.059),(0.112,0.057,0.046),1)])
    patches("Hip_pouches",utility,[boot,dark_trim])
    for name, garment, depth in [("Pack_straps", "Shirt", 0.018), ("Pack_straps_vest", "Vest", 0.018)]:
        strap_v, strap_f = [], []
        for side in (-1,1):
            start=len(strap_v)
            shoulder_z = collar - 0.02
            for i in range(14):
                t = 1.0 - i / 13
                x = side * abs(shoulder.x) * (0.73 - 0.17 * t)
                z = shoulder_z - (collar - hem) * 0.87 * t
                for edge in (-0.023, 0.023):
                    strap_v.append((x + edge, garment_front(garment, x + edge, z) - depth, z))

            # Continue the same strip across the shoulder to the pack's upper seam.
            source = bpy.data.objects["Shirt"]
            for i in range(1, 13):
                t = i / 12
                x = side * abs(shoulder.x) * (0.73 - 0.12 * t)
                for edge in (-0.023, 0.023):
                    front_y = garment_front(garment, x + edge, shoulder_z) - depth
                    y = front_y + (back_y + 0.02 - front_y) * t
                    z = shoulder_z + (pack_z + 0.16 - shoulder_z) * t + 0.075 * math.sin(math.pi * t)
                    hit, surface, _, _ = source.ray_cast(Vector((x + edge, y, height)), Vector((0, 0, -1)))
                    if hit and 0.06 < t < 0.91:
                        z = max(z, surface.z + 0.018)
                    strap_v.append((x + edge, y, z))
            for i in range(25):
                k = start + i * 2
                strap_f.append((k, k + 1, k + 3, k + 2))
        sewn(name,strap_v,strap_f,boot)
    z = neck+(height-neck)*0.60
    heads = [v.co for v in body.data.vertices if abs(v.co.z-z)<0.034]
    head_x = (min(v.x for v in heads)+max(v.x for v in heads))*0.5
    head_y = (min(v.y for v in heads)+max(v.y for v in heads))*0.5
    rx = (max(v.x for v in heads)-min(v.x for v in heads))*0.5
    ry = (max(v.y for v in heads)-min(v.y for v in heads))*0.5
    rebuild_bandana()
    eyewear("Glasses_round", neck+(height-neck)*0.36, rx, material("ochre frames","e6b640"), None)
    eyewear("Glasses_sun", neck+(height-neck)*0.36, rx, material("dark frame","3a3534"), material("smoked lenses","292e3d",0.35))
    rebuild_hats()
    split_covered_skin(hem,collar,sleeve)
    for obj in list(scene.objects):
        if obj.type != "MESH" or obj == body:
            continue
        bpy.context.view_layer.objects.active = obj
        for modifier in list(obj.modifiers):
            if modifier.type in {"BEVEL", "SOLIDIFY"}:
                bpy.ops.object.modifier_apply(modifier=modifier.name)

def organize_wardrobe():
    visible = {"Explorer", "Rig", "Shirt", "Shirt_details", "Shorts", "Footwear_field",
               "Belt", "Belt_buckle", "Bandana", "Bandana_pattern", "Bandana_knot", "Bandana_tails",
               "Hat_pith", "Hat_pith_buckle", "Backpack", "Pack_straps", "Explorer_eyes",
               "Shirt_collar", "Shirt_cuffs", "Shirt_placket", "Hip_pouches", "Explorer_under_long_sleeves"}
    for obj in scene.objects:
        if obj.type == "MESH":
            obj.hide_set(obj.name not in visible)


args = sys.argv[sys.argv.index("--")+1:]
if args[1] == "clean":
    clean()
elif args[1] == "wardrobe":
    wardrobe()
    organize_wardrobe()
elif args[1] == "bandana":
    rebuild_bandana()
elif args[1] == "footwear":
    rebuild_footwear()
elif args[1] == "hats":
    rebuild_hats()
    if len(args) > 2 and args[2] == "bandana":
        rebuild_bandana()
elif args[1] == "organize":
    organize_wardrobe()
else:
    raise ValueError(args[1])
bpy.context.preferences.filepaths.save_version = 0
bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(args[0]))
