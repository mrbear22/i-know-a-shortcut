"""Refine the baked face locally without replacing the explorer's atlas or expression."""
import math
import os
import sys

import bpy
import numpy as np
from mathutils import Vector

args = sys.argv[sys.argv.index("--") + 1:]
out, character = args
body = bpy.data.objects["Explorer"]
rig = bpy.data.objects["Rig"]
mesh = body.data
neck = rig.data.bones["head"].head_local.z
# Center and dimensions follow each original face projection measured in rest pose.
profiles = {
    "man1": (-0.071, 0.070, 0.140, 0.023, 0.036),
    "man3": (-0.063, 0.059, 0.161, 0.022, 0.042),
    "man4": (-0.058, 0.064, 0.151, 0.022, 0.045),
}
left, right, eye_height, eye_width, eye_length = profiles["man3" if character == "man5" else character]
eye_z = neck + eye_height

material = mesh.materials[0]
shader = next(n for n in material.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
image_node = shader.inputs["Base Color"].links[0].from_node
original = image_node.image
width, height = original.size
pixels = np.empty(width*height*4, dtype=np.float32)
original.pixels.foreach_get(pixels)
pixels = pixels.reshape((height,width,4))
updated = pixels.copy()
coverage = np.zeros((height,width), dtype=np.float32)
uvs = mesh.uv_layers.active.data
mesh.calc_loop_triangles()
triangles = {}
for tri in mesh.loop_triangles:
    triangles.setdefault(tri.polygon_index, []).append(tri)

def lookup(x, z):
    hit, loc, _, index = body.ray_cast(Vector((x,-2,z)), Vector((0,1,0)))
    if not hit:
        return None
    for tri in triangles.get(index, []):
        a,b,c = [mesh.vertices[k].co for k in tri.vertices]
        u,v,t = b-a,c-a,loc-a
        det = u.dot(u)*v.dot(v)-u.dot(v)**2
        if abs(det) < 1e-15:
            continue
        j = (t.dot(u)*v.dot(v)-t.dot(v)*u.dot(v))/det
        k = (t.dot(v)*u.dot(u)-t.dot(u)*u.dot(v))/det
        if min(1-j-k,j,k) < -0.02:
            continue
        A,B,C = [uvs[k].uv for k in tri.loops]
        uv = A*(1-j-k)+B*j+C*k
        return pixels[int(uv.y*(height-1)),int(uv.x*(width-1)),:3]
    return None

reference = []
for x in (-0.115,-0.105,-0.013,0.0,0.013,0.105,0.115):
    for z in (eye_z-0.015,eye_z,eye_z+0.025,eye_z+0.052):
        color = lookup(x,z)
        if color is not None and color[0] > 0.48:
            reference.append(color)
if len(reference) < 7:
    raise RuntimeError("Unable to sample a reliable skin tone")
skin = np.median(reference, axis=0)

def smooth(lo, hi, data):
    t = np.clip((data-lo)/(hi-lo),0,1)
    return t*t*(3-2*t)

for tri in mesh.loop_triangles:
    a,b,c = [mesh.vertices[k].co for k in tri.vertices]
    center=(a+b+c)/3
    if abs(center.x)>0.215 or abs(center.z-eye_z)>0.12 or center.y>-0.052:
        continue
    A,B,C=np.array([uvs[k].uv[:] for k in tri.loops])*[width,height]-0.5
    u,v=B-A,C-A
    den=u[0]*v[1]-u[1]*v[0]
    if abs(den)<1e-6:
        continue
    x0=max(0,math.floor(min(A[0],B[0],C[0]))); x1=min(width,math.ceil(max(A[0],B[0],C[0]))+1)
    y0=max(0,math.floor(min(A[1],B[1],C[1]))); y1=min(height,math.ceil(max(A[1],B[1],C[1]))+1)
    if x1<=x0 or y1<=y0:
        continue
    Y,X=np.mgrid[y0:y1,x0:x1]
    dx,dy=X-A[0],Y-A[1]
    j=(dx*v[1]-dy*v[0])/den
    k=(u[0]*dy-u[1]*dx)/den
    pad_j=1.3*np.linalg.norm(v)/abs(den)
    pad_k=1.3*np.linalg.norm(u)/abs(den)
    pad_sum=1.3*np.linalg.norm(v-u)/abs(den)
    inside=(j>=-pad_j)&(k>=-pad_k)&(j+k<=1+pad_sum)
    x=a.x+j*(b.x-a.x)+k*(c.x-a.x)
    z=a.z+j*(b.z-a.z)+k*(c.z-a.z)
    fade=(1-smooth(0.111,0.198,np.abs(x)))*(1-smooth(0.061,0.088,np.abs(z-eye_z)))
    valid=inside & (fade>coverage[y0:y1,x0:x1])
    if not valid.any():
        continue
    base=pixels[y0:y1,x0:x1,:3]
    shade=0.975+0.037*np.exp(-((x/0.10)**2+((z-eye_z)/0.095)**2))
    rose=0.014*np.exp(-(((np.abs(x)-0.089)/0.040)**2+((z-eye_z+0.037)/0.027)**2))
    clean=skin*shade[...,None]+rose[...,None]*np.array([1,-0.3,-0.4])
    color=base*(1-fade[...,None])+clean*fade[...,None]
    updated[y0:y1,x0:x1,:3][valid]=np.clip(color[valid],0,1)
    coverage[y0:y1,x0:x1][valid]=fade[valid]

if np.count_nonzero(coverage) < 500:
    raise RuntimeError("Face texture did not capture the expected mesh area")
image = bpy.data.images.new("Expedition_Face_" + character, width=width, height=height, alpha=True)
image.colorspace_settings.name = original.colorspace_settings.name
image.pixels.foreach_set(updated.ravel())
image.pack()
image_node.image=image
# Keep eye outlines independent of UV seams and texture filtering. The
# curved patches retain the original two flat, ink-like cartoon ovals.
def make_eyes():
    verts, faces = [], []
    steps, rings = 40, 4
    for center_x in (left, right):
        origin = len(verts)
        samples = []
        for i in range(16):
            angle=i*math.tau/16
            dx=math.cos(angle)*eye_width*1.08
            dz=math.sin(angle)*eye_length*1.05
            hit, point, _, _=body.ray_cast(Vector((center_x+dx,-2,eye_z+dz)),Vector((0,1,0)))
            if hit:
                samples.append((dx,dz,point.y))
        matrix=np.array([[1.0,x,z] for x,z,_ in samples])
        heights=np.array([y for _,_,y in samples])
        plane=np.linalg.lstsq(matrix,heights,rcond=None)[0]
        clearance = list(heights-matrix@plane)
        for radius in (0.0, 0.34, 0.68, 0.88):
            for i in range(1 if radius == 0.0 else 16):
                angle=i*math.tau/16
                dx=math.cos(angle)*eye_width*radius
                dz=math.sin(angle)*eye_length*radius
                hit, point, _, _=body.ray_cast(Vector((center_x+dx,-2,eye_z+dz)),Vector((0,1,0)))
                if hit:
                    clearance.append(point.y-(plane[0]+dx*plane[1]+dz*plane[2])+0.007*(1-radius**2))
        adjustment=min(0.0,min(clearance)) - 0.006

        def vertex(dx,dz,radius):
            y=plane[0]+dx*plane[1]+dz*plane[2]+adjustment-0.007*(1-radius**2)
            return (center_x+dx,y,eye_z+dz)

        verts.append(vertex(0,0,0))
        for ring in range(1,rings+1):
            for i in range(steps):
                angle=i*math.tau/steps
                q=ring/rings
                verts.append(vertex(math.cos(angle)*eye_width*q*1.09,math.sin(angle)*eye_length*q*1.04,q))
        for i in range(steps):
            faces.append((origin,origin+1+i,origin+1+(i+1)%steps))
        for row in range(rings-1):
            start=origin+1+row*steps
            for i in range(steps):
                j=(i+1)%steps
                faces.append((start+i,start+steps+i,start+steps+j,start+j))
    eyes=bpy.data.meshes.new("Explorer eyes")
    eyes.from_pydata(verts,[],faces)
    eyes.update()
    obj=bpy.data.objects.new("Explorer_eyes",eyes)
    bpy.context.scene.collection.objects.link(obj)
    mat=bpy.data.materials.new("Expedition ink")
    mat.use_nodes=True
    bsdf=mat.node_tree.nodes["Principled BSDF"]
    bsdf.inputs["Base Color"].default_value=(0.017,0.012,0.009,1.0)
    bsdf.inputs["Roughness"].default_value=0.56
    obj.data.materials.append(mat)
    for face in obj.data.polygons:
        face.use_smooth=True
    obj.parent=rig
    weights=obj.vertex_groups.new(name="head")
    weights.add(list(range(len(verts))),1.0,"REPLACE")
    arm=obj.modifiers.new("Armature","ARMATURE")
    arm.object=rig

previous = bpy.data.objects.get("Explorer_eyes")
if previous:
    bpy.data.objects.remove(previous,do_unlink=True)
make_eyes()
print(character, "retouched face pixels:", np.count_nonzero(coverage))
bpy.context.preferences.filepaths.save_version = 0
bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(out))
