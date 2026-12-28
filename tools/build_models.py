"""Blender 5.3, X right, +Y forward, Z up. Metric rigid modules, independent axle/hinge pivots."""
import bpy,bmesh,math,sys
from math import sin,cos,pi,tau
from mathutils import Vector,Matrix
from pathlib import Path
BASE=Path(__file__).resolve().parents[1]
OUT=BASE/'mods/night_chase_mod/assets/models'
OUT.mkdir(exist_ok=True,parents=True)
TEX=OUT.parent/'textures'
def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    global mats,parts
    mats={};parts=[]
    for key in ['olive','armor','rubber','tread','leather','webbing','graphite']:
        mat(key,'FFFFFF',tex=key)
    for k,c in dict(dark='1b1c1d',gap='0c0f12',steel='878275',edge='57564d',charcoal='353638',seat='534b40',rust='73533c',red='eb3323',amber='d47e38',lamp='fce4b5',glass='354047',skin='bf8766',lip='874e3b',brow='3A2D26',eye='e7d6bc',iris='352a22',pants='666250',strap='39392d',cap='393b35',green='38b67f').items():
        mat(k,c)
    mat('plate','ffffff',tex='plates')
    mat('display','ffffff',tex='wallpaper')
def mat(k,c,tex=None):
    m=bpy.data.materials.new(k);mats[k]=m;m.use_nodes=True
    nd=m.node_tree.nodes;link=m.node_tree.links.new;s=nd.get('Principled BSDF')
    rgb=tuple((a/255.)**2.2 for a in bytes.fromhex(c))+(1.,)
    s.inputs['Base Color'].default_value=rgb;s.inputs['Roughness'].default_value=.82
    if k in ['steel','edge','rust']:
        s.inputs['Metallic'].default_value=.69;s.inputs['Roughness'].default_value=.53
    if k in ['lamp','red','amber','green']:
        s.inputs['Emission Color'].default_value=rgb;s.inputs['Emission Strength'].default_value=1.6
    if k=='glass':
        s.inputs['Roughness'].default_value=.18;s.inputs['Alpha'].default_value=.43
        m.surface_render_method='BLENDED'
    def img(fn,raw=False):
        a=nd.new('ShaderNodeTexImage');a.image=bpy.data.images.load(str(TEX/(fn+'.png')),check_existing=True)
        if raw:a.image.colorspace_settings.name='Non-Color'
        return a.outputs['Color']
    if tex:
        if tex in ['plates','wallpaper']:link(img(tex),s.inputs['Base Color']);return
        link(img(tex+'_albedo'),s.inputs['Base Color'])
        z=nd.new('ShaderNodeNormalMap');link(img(tex+'_normal',True),z.inputs['Color']);link(z.outputs['Normal'],s.inputs['Normal'])
        sep=nd.new('ShaderNodeSeparateColor');link(img(tex+'_orm',True),sep.inputs[0])
        link(sep.outputs[1],s.inputs['Roughness']);link(sep.outputs[2],s.inputs['Metallic'])
def start():
    global V,F,M,S,UV,groups,bone
    V=[];F=[];M=[];S=[];UV={};groups={};bone=None
def geom(verts,faces,m,smooth=False,uv=None):
    i=len(V);V.extend(verts)
    if bone:groups.setdefault(bone,[]).extend(range(i,len(V)))
    if uv:UV[len(F)]=uv
    for f in faces:F.append(tuple(i+j for j in f));M.append(m);S.append(smooth)
def finish(name,origin=(0,0,0),parent=None):
    me=bpy.data.meshes.new(name)
    me.from_pydata([Vector(p)-Vector(origin) for p in V],[],F);me.update()
    ks=list(dict.fromkeys(M))
    for k in ks:me.materials.append(mats[k])
    u=me.uv_layers.new(name='UVMap')
    for p,m,sm in zip(me.polygons,M,S):
        p.material_index=ks.index(m);p.use_smooth=sm
        a=max(range(3),key=lambda j:abs(p.normal[j]));b,c=[(1,2),(0,2),(0,1)][a]
        scale={'leather':5,'rubber':3,'webbing':3,'tread':4,'armor':3,'graphite':1.2}.get(m,.78)
        for t,idx in enumerate(p.loop_indices):
            pt=V[me.loops[idx].vertex_index]
            u.data[idx].uv=UV[p.index][t] if p.index in UV else (pt[b]*scale,pt[c]*scale)
    bm=bmesh.new();bm.from_mesh(me);bmesh.ops.recalc_face_normals(bm,faces=[f for f in bm.faces if all(len(e.link_faces)==2 for e in f.edges)])
    bmesh.ops.triangulate(bm,faces=[f for f in bm.faces if len(f.verts)>4])
    bm.to_mesh(me);bm.free()
    o=bpy.data.objects.new(name,me);bpy.context.scene.collection.objects.link(o);o.location=origin
    for g,ids in groups.items():o.vertex_groups.new(name=g).add(ids,1.,'REPLACE')
    if parent:o.parent=parent
    parts.append(o);start();return o
def transform(v,p,r):
    return [Vector(p)+(r@Vector(q) if r is not None else Vector(q)) for q in v]
def rot(a,axis='X'):return Matrix.Rotation(a,3,axis)
def rings(rows,m,sm=True):
    n=len(rows[0]);w=len(rows)
    f=[tuple(reversed(range(n))),tuple(range((w-1)*n,w*n))]
    for j in range(w-1):
        for i in range(n):
            a=j*n+i;b=j*n+(i+1)%n;f.append((a,b,b+n,a+n))
    geom([p for row in rows for p in row],f,m,sm);S[-len(f)]=S[-len(f)+1]=False
def rounded(a,b,d,k=4):
    if d<1e-7:return [(a,b),(-a,b),(-a,-b),(a,-b)]
    d=min(a*.998,b*.998,d)
    return [(u*(a-d)+d*cos((j+i/k)*pi/2),v*(b-d)+d*sin((j+i/k)*pi/2)) for j,(u,v) in enumerate([(1,1),(-1,1),(-1,-1),(1,-1)]) for i in range(k+1)]
def box(p,size,m,d=0,r=None,axis='z'):
    a,b,c=[q*.5 for q in size]
    if axis=='y':b,c=c,b;r=(r or Matrix.Identity(3))@rot(pi/2)
    if axis=='x':a,c=c,a;r=(r or Matrix.Identity(3))@rot(pi/2,'Y')
    e=min(d*.39,c*.76,a*.55,b*.55)
    levels=[(-c,0),(c,0)] if d==0 else [(-c,e),(-c+e,0),(c-e,0),(c,e)]
    rings([transform([(x,y,z) for x,y in rounded(a-h,b-h,max(d-h,0.000001) if d else 0,3)],p,r) for z,h in levels],m,d>0)
def tube(p,q,a,m,b=None,n=14):
    b=a if b==None else b
    axis=(Vector(q)-Vector(p)).normalized();r=axis.to_track_quat('Z','Y').to_matrix()
    rings([transform([(rad*cos(i*tau/n),rad*sin(i*tau/n),0) for i in range(n)],v,r) for v,rad in [(p,a),(q,b)]],m)
def cy(p,rad,l,m,axis='y',n=24):
    v=Vector(p);u=Vector({'x':(1,0,0),'y':(0,1,0),'z':(0,0,1)}[axis])*l*.5
    tube(v-u,v+u,rad,m,n=n)
def orb(p,s,m,r=None,n=14):
    rings([transform([(s[0]*cos(a)*cos(i*tau/n),s[1]*cos(a)*sin(i*tau/n),s[2]*sin(a)) for i in range(n)],p,r) for a in [-1.53,-1.13,-.69,-.32,0,.32,.69,1.13,1.53]],m)
def plate(p,w,h,idx,front=1,m='plate'):
    x,y,z=p;f=front
    geom([(x+f*w/2,y,z-h/2),(x-f*w/2,y,z-h/2),(x-f*w/2,y,z+h/2),(x+f*w/2,y,z+h/2)],[(0,1,2,3)],m,False,[(0,0),(1,0),(1,1),(0,1)] if m=='display' else [(0,.75-idx/4),(1,.75-idx/4),(1,1-idx/4),(0,1-idx/4)])
def export(name,anim=False):
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.export_scene.gltf(filepath=str(OUT/(name+'.glb')),export_format='GLB',export_apply=True,export_yup=True,export_animations=anim,export_animation_mode='NLA_TRACKS',export_force_sampling=True,export_image_format='AUTO',export_materials='EXPORT',export_tangents=True,export_cameras=False)
    print('MODEL',name,[(o.name,len(o.data.polygons)) for o in parts])
def phone():
    reset();start()
    box((0,0,0),(.083,.015,.166),'rubber',.010,axis='y')
    box((0,-.002,0),(.081,.0125,.164),'steel',.009,axis='y')
    box((0,-.005,0),(.079,.0078,.162),'armor',.008,axis='y')
    box((0,-.0084,0),(.074,.0018,.155),'gap',.007,axis='y')
    box((0,.006,0),(.077,.005,.159),'armor',.008,axis='y')
    for h in [-1,1]:
        for v in [-1,1]:
            box((.036*h,0,.069*v),(.012,.019,.025),'rubber',.005,axis='y')
            for side in [-1,1]:
                cy((.034*h,.0096*side,.070*v),.0014,.0005,'steel',n=12)
                cy((.034*h,.010*side,.070*v),.00075,.0005,'gap',n=6)
        for j in range(18):
            box((h*.0376,.0084,-.038+j*.003),(.0045,.001,.0012),'dark',r=rot(h*.47,'Y'))
    for z in [.019,.037,.054]:
        box((-.042,0,z),(.0028,.006,.011 if z<.04 else .006),'edge',.001)
    box((.042,0,.02),(.003,.005,.023),'steel',.001)
    box((0,-.0095,-.0725),(.017,.0009,.0055),'edge',.002,axis='y')
    box((0,-.010,-.0725),(.016,.0009,.0047),'dark',.002,axis='y')
    box((0,-.0095,.073),(.014,.001,.0016),'edge',.0006,axis='y')
    for i in range(10):cy((-.0054+i*.0012,-.0101,.073),.00038,.0003,'gap',n=8)
    for x in [-.019,-.012,.013]:
        cy((x,-.0096,.073),.0017,.00045,'edge');cy((x,-.0099,.073),.0012,.00043,'gap')
    box((.016,.009,.054),(.041,.005,.041),'edge',.008,axis='y')
    box((.016,.010,.054),(.039,.004,.039),'dark',.007,axis='y')
    for x,z in [(.024,.063),(.024,.045),(.008,.054)]:
        for i,(r,m) in enumerate([(.0087,'steel'),(.008,'gap'),(.006,'charcoal'),(.0047,'gap'),(.0022,'glass')]):cy((x,.012+i*.00048,z),r,.0013,m,n=24)
        cy((x+.001,.0147,z+.0017),.00075,.0003,'edge')
    cy((.008,.012,.066),.003,.0015,'lamp');cy((.008,.012,.042),.003,.0014,'gap')
    finish('Handset');plate((0,-.00955,0),.069,.133,0,-1,'display');finish('Screen')
    export('smartphone')
def van():
    reset();start()
    # Open cargo bay and cabin. Leave the wheel arches hollow.
    box((0,0,.605),(1.80,4.35,.17),'edge',.085)
    box((0,0,.76),(1.89,4.32,.19),'olive',.085)
    box((0,0,.386),(1.41,3.8,.29),'dark',.07)
    for y in [-1.40,1.30]:cy((0,y,.392),.082,1.89,'dark','x')
    for s in [-1,1]:
        for y,l in [(-2.01,.31),(-.05,1.83),(1.95,.38)]:
            box((.94*s,y,.74),(.123,l,.58),'olive',.048,axis='x')
        for y in [-1.40,1.30]:
            for i in range(10):
                a=(i+.5)*pi/10
                box((s*.986,y+cos(a)*.458,.402+sin(a)*.458),(.046,.16,.05),'edge',.008,rot(a-pi/2))
        box((s*.91,1.51,1.106),(.18,1.27,.55),'olive',.04,axis='x')
        box((s*.916,-1.69,1.116),(.173,.99,.57),'olive',.058,axis='x')
        if s<0:box((s*.916,-.16,1.116),(.173,2.24,.57),'olive',.045,axis='x')
        box((s*.942,-1.68,1.68),(.11,.97,.72),'olive',.042,axis='x')
        box((s*.997,-1.66,1.687),(.017,.84,.59),'edge',.056,axis='x')
        box((s*1.009,-1.66,1.687),(.017,.79,.55),'olive',.042,axis='x')
        for i in range(5):box((s*1.023,-1.78,1.66+i*.05),(.027,.33,.021),'edge',.008)
        for y in [-2.116,-1.19,.23,.878]:
            box((s*.932,y,1.675),(.12,.115,.773),'olive',.028)
        box((s*.936,.563,1.688),(.108,.601,.718),'olive',.033,axis='x')
        box((s*.992,.563,1.688),(.012,.505,.554),'edge',.042,axis='x')
        box((s*1.001,.563,1.688),(.013,.473,.522),'olive',.034,axis='x')
        for y,w in [(1.409,.85),(-.487,1.29)]:
            if s==1 and y<0:continue
            for z in [1.363,1.982]:box((s*.94,y,z),(.11,w+.19,.094),'olive',.019)
            for x,m in [(.971,'gap'),(.98,'edge')]:
                for z in [1.401,1.952]:box((s*x,y,z),(.043,w,.033),m,.009)
                for v in [-1,1]:box((s*x,y+v*w/2,1.679),(.042,.038,.55),m,.01)
            box((s*.968,y,1.678),(.012,w,.544),'glass')
            box((s*.98,y+.171,1.678),(.035,.031,.554),'dark',.006)
        for y in [.929,1.883]:box((s*.99,y,1.131),(.021,.012,.51),'dark')
        box((s*1.01,1.12,1.23),(.052,.213,.041),'dark',.016)
        for z in [.945,1.241]:box((s*1.015,1.882,z),(.035,.086,.055),'edge',.01)
        tube((s*.924,2.112,1.278),(s*.921,1.838,2.026),.089,'olive')
        tube((s*.998,1.846,1.429),(s*1.194,1.718,1.546),.016,'edge')
        box((s*1.196,1.716,1.613),(.148,.093,.24),'dark',.038,axis='y')
        box((s*1.196,1.669,1.613),(.119,.013,.21),'steel',.029,axis='y')
        cy((s*.998,.87,1.953),.046,.044,'amber','x')
        box((s*.51,1.374,.954),(.59,.584,.174),'seat',.078)
        box((s*.51,1.104,1.271),(.561,.158,.64),'seat',.068,rot(.106))
        box((s*.51,-.47,.937),(.493,1.365,.174),'seat',.059)
        box((s*.746,-.47,1.126),(.134,1.36,.448),'seat',.057)
        box((s*.911,-2.16,1.31),(.158,.159,1.459),'olive',.05)
        for i,m in enumerate(['red','amber','red']):box((s*.91,-2.25,.78+i*.076),(.113,.041,.067),m,.015)
    # Rounded crowned roof, gutter and ribs
    rings([[(x,y-.062,z) for x,y in rounded(a,b,d,6)] for a,b,d,z in [(1.008,2.112,.19,1.986),(1.02,2.132,.21,2.047),(.994,2.105,.22,2.126),(.91,2.04,.263,2.206),(.67,1.92,.291,2.236)]],'olive')
    box((0,-.061,2.04),(2.07,4.299,.043),'edge',.205)
    for i in range(-4,5):
        y=i*.423-.069
        for s in [-1,1]:
            tube((0,y,2.238),(s*.67,y,2.237),.009,'edge',n=8)
            tube((s*.67,y,2.237),(s*.91,y,2.206),.009,'edge',n=8)
            tube((s*.91,y,2.206),(s*1.008,y,2.092),.009,'edge',n=8)
    box((0,2.031,.921),(1.996,.427,.926),'olive',.198)
    box((0,1.897,1.261),(1.728,.348,.176),'dark',.06)
    box((0,2.022,1.667),(1.79,.035,.747),'glass',.014,rot(.362))
    for z,y in [(1.338,2.158),(1.995,1.898)]:
        box((0,y,z),(1.86,.066,.059),'dark',.026)
    for s in [-1,1]:
        tube((s*.88,2.151,1.33),(s*.869,1.898,2.009),.033,'dark')
        tube((s*.68,2.214,1.317),(s*.418,2.179,1.389),.013,'dark')
        tube((s*.69,2.183,1.408),(s*.098,2.158,1.436),.015,'dark')
        for z,r,m in [(.978,.158,'edge'),(.691,.094,'steel')]:
            cy((s*.692,2.23,z),r,.126,m)
            cy((s*.692,2.289,z),r*.876,.039,'gap')
            orb((s*.692,2.299,z),(r*.778,.046,r*.778),'lamp' if z>.9 else 'amber')
        for t in range(-2,3):
            u=t*.042;v=(.135**2-u*u)**.5
            tube((s*.692+u,2.348,.978+v),(s*.692+u,2.348,.978-v),.005,'edge',n=6)
            tube((s*.692+v,2.35,.978+u),(s*.692-v,2.35,.978+u),.005,'edge',n=6)
        tube((0,2.263,1.193),(s*.122,2.259,1.232),.013,'steel',.006)
    box((0,2.251,1.004),(.511,.037,.164),'edge',.031,axis='y')
    plate((0,2.273,1.003),.479,.127,0)
    for j in range(15):
        w=.963-.013*j
        box((0,2.251,.519+.023*j),(w,.029,.026),'gap')
        box((0,2.272,.519+.023*j),(w,.008,.006),'edge')
    for j in range(-17,18):
        h=min(.33,.041+(.49-abs(j)*.027)*3.2)
        box((j*.027,2.275,.513+h/2),(.004,.006,h),'edge')
    for s in [-1,1]:
        box((0,s*2.273,.464),(2.068,.173,.151),'steel',.058)
        for v in [-1,1]:box((v*.51,s*2.329,.46),(.109,.142,.237),'dark',.044)
    tube((-.52,1.871,1.183),(-.52,1.649,1.331),.041,'gap')
    for i in range(18):
        def rim(a):return (-.52+.19*cos(a),1.649+.106*sin(a),1.331+.15*sin(a))
        tube(rim(i*tau/18),rim((i+1)*tau/18),.018,'dark',n=8)
    for i in range(9):box(((i-4)*.166,-.511,.87),(.034,2.918,.027),'edge')
    finish('Body')
    for s in [-1,1]:
        x=s*.417
        box((x,-2.178,1.016),(.825,.114,.733),'olive',.041,axis='y')
        box((x,-2.178,1.94),(.825,.113,.123),'olive',.025)
        for v in [-1,1]:box((x+v*.367,-2.178,1.617),(.089,.112,.622),'olive',.019)
        box((x,-2.187,1.631),(.677,.018,.537),'glass')
        for z in [1.38,1.879]:box((x,-2.215,z),(.698,.062,.032),'dark')
        for v in [-1,1]:box((x+v*.331,-2.215,1.631),(.031,.062,.524),'dark')
        for z in [.776,1.258,1.885]:cy((.837*s,-2.251,z),.024,.117,'steel','z')
        box((s*.13,-2.251,1.215),(.17,.032,.051),'dark',.012)
        plate((x,-2.237,.931),.52,.131,0 if s==1 else 1,-1)
        finish('RearL' if s<0 else 'RearR',(s*.837,-2.25,.671))
    box((.945,-.488,1.12),(.119,1.36,.532),'olive',.034,axis='x')
    for y in [-1.139,.165]:box((.945,y,1.682),(.108,.089,.633),'olive',.024)
    box((.945,-.488,1.942),(.119,1.358,.127),'olive',.022)
    box((.952,-.488,1.638),(.02,1.212,.538),'glass')
    for y in [-1.094,-.314,.11]:box((.982,y,1.632),(.047,.031,.537),'dark')
    for z in [1.383,1.882]:box((.982,-.488,z),(.044,1.233,.041),'dark')
    box((1.02,-.938,1.227),(.062,.21,.046),'gap',.02)
    finish('SideDoor',(1.009,.193,.853))
    for s in [-1,1]:
        for y in [-1.4,1.3]:
            p=Vector((s*.925,y,.387))
            for a,r,l,m in [(0,.372,.236,'rubber'),(.116,.259,.041,'edge'),(.143,.214,.018,'rust'),(.159,.153,.045,'edge'),(.185,.083,.05,'dark'),(.201,.067,.048,'steel')]:
                cy(p+Vector((s*a,0,0)),r,l,m,'x',36)
            for i in range(32):
                a=tau*i/32
                box(p+Vector((0,.375*cos(a),.375*sin(a))),(.213,.024,.056),'tread',.003,rot(a)@rot((1 if i%2 else -1)*.18,'Y'))
                if i%2==0:cy(p+Vector((s*.157,.185*cos(a),.185*sin(a))),.021,.016,'gap','x',10)
                if i%4==0:cy(p+Vector((s*.184,.104*cos(a),.104*sin(a))),.017,.018,'steel','x',6)
            finish('Wheel'+('F' if y>0 else 'B')+('L' if s<0 else 'R'),p)
    export('chase_van')
def drone():
    reset();start()
    rings([[(rx*cos(i*tau/24),y,.338+rz*sin(i*tau/24)) for i in range(24)] for y,rx,rz in [(-1.22,.138,.141),(-.98,.197,.183),(-.66,.214,.201),(.16,.23,.198),(.69,.184,.182),(1.19,.155,.145),(1.43,.101,.103),(1.55,.059,.054),(1.59,.015,.013)]],'graphite')
    for s in [-1,1]:
        rows=[]
        for x,front,back,t in [(.1,.994,-1.161,.11),(.353,.719,-1.17,.084),(1.57,-.599,-1.191,.046),(2.052,-1.038,-1.212,.022)]:
            rows.append([(s*x,back+(front-back)*y,.336+t*z) for y,z in [(0,0),(.38,-.55),(.8,-.52),(.97,-.24),(1,0),(.97,.42),(.76,.919),(.53,1),(.26,.658)]])
        rings(rows,'graphite')
        rings([[(s*x,y,z) for y,z in [(-1.22,.322),(-1.009,.339),(-1.116,.69),(-1.24,.737)]] for x in [2.021,2.067]],'graphite',False)
        tube((s*.282,-.958,.393),(s*1.834,-1.153,.344),.006,'edge',n=6)
        for i in range(2):
            x=.544+i*.563;y=-.049-i*.54;z=.423-i*.026
            box((s*x,y,z),(.306,.247,.015),'edge',.028)
            box((s*x,y,z+.004),(.293,.231,.016),'graphite',.026)
            for u in [-1,1]:
                for v in [-1,1]:cy((s*x+u*.113,y+v*.083,z+.013),.008,.005,'steel','z',8)
        box((s*1.375,-.976,.385),(.056,.196,.057),'armor',.018)
        orb((s*2.045,-1.038,.36),(.021,.029,.019),'red',n=8)
        cy((s*.164,-1.018,.391),.107,.387,'armor')
        cy((s*.164,-.825,.391),.083,.024,'gap')
    for y,r in [(.9,.173),(1.245,.149),(-.69,.211)]:
        cy((0,y,.338),r,.013,'edge')
    cy((0,-1.261,.338),.091,.161,'dark')
    cy((0,-1.345,.338),.048,.082,'steel')
    box((0,-.725,.534),(.134,.216,.043),'dark',.023)
    orb((0,-.721,.562),(.043,.043,.039),'red')
    finish('Airframe')
    for i in range(3):
        q=rot(i*tau/3,'Y');center=Vector((0,-1.358,.338))
        orb(center+q@Vector((.025,0,.224)),(.049,.016,.206),'armor',q@rot(.16,'Y')@rot(.26,'Z'))
    orb((0,-1.398,.338),(.067,.098,.067),'edge');finish('Propeller',(0,-1.358,.338))
    export('drone')
def npc():
    global bone
    reset();start()
    ar=bpy.data.armatures.new('OfficerRig');rig=bpy.data.objects.new('Officer',ar)
    bpy.context.scene.collection.objects.link(rig);bpy.context.view_layer.objects.active=rig
    bpy.ops.object.mode_set(mode='EDIT')
    def joint(name,p,q,parent=None):
        b=ar.edit_bones.new(name);b.head=p;b.tail=q
        if parent:b.parent=ar.edit_bones[parent]
    joint('Pelvis',(0,0,.898),(0,0,1.02))
    joint('Chest',(0,0,1.02),(0,0,1.539),'Pelvis');joint('Head',(0,0,1.539),(0,0,1.807),'Chest')
    for s,side in [(-1,'L'),(1,'R')]:
        joint('Thigh'+side,(s*.117,0,.919),(s*.133,.01,.518),'Pelvis')
        joint('Shin'+side,(s*.133,.01,.518),(s*.136,0,.109),'Thigh'+side)
        joint('Boot'+side,(s*.136,0,.109),(s*.136,.174,.059),'Shin'+side)
        joint('Arm'+side,(s*.219,0,1.438),(s*.302,0,1.159),'Chest')
        joint('Fore'+side,(s*.302,0,1.159),(s*.345,.064,.884),'Arm'+side)
    bpy.ops.object.mode_set(mode='OBJECT')
    bone='Pelvis';box((0,0,.944),(.386,.266,.202),'pants',.09)
    box((0,0,1.024),(.418,.298,.078),'strap',.082)
    box((0,.149,1.024),(.092,.014,.061),'edge',.007)
    for i in range(6):box(((i-2.5)*.064,.148,1.024),(.021,.012,.077),'webbing')
    bone='Chest'
    rings([[(a*cos(i*tau/14),b*sin(i*tau/14),z) for i in range(14)] for z,a,b in [(1.029,.184,.127),(1.071,.212,.142),(1.14,.198,.13),(1.382,.248,.149),(1.446,.236,.127),(1.518,.117,.103)]],'webbing')
    box((0,.027,1.283),(.413,.297,.353),'strap',.079)
    box((0,.157,1.302),(.308,.071,.316),'webbing',.04,axis='y')
    for i in range(6):box((0,.197,1.164+i*.046),(.287,.024,.029),'strap',.004)
    for i in range(3):
        x=(i-1)*.12
        box((x,.204,1.191),(.106,.092,.146),'webbing',.019)
        box((x,.248,1.216),(.105,.026,.072),'strap',.011)
        cy((x,.269,1.198),.008,.009,'edge',n=8)
    for s in [-1,1]:
        box((s*.145,.047,1.463),(.075,.243,.073),'strap',.019,rot(-.299))
        box((s*.151,.156,1.436),(.071,.032,.073),'edge',.011,rot(-.299))
        for i in range(3):box((s*.212,.015,1.133+.049*i),(.052,.227,.031),'strap',.006)
    cy((0,0,1.521),.082,.139,'skin','z')
    cy((0,0,1.502),.114,.077,'cap','z')
    bone='Head'
    rings([[(a*cos(i*tau/16),y+b*sin(i*tau/16),z) for i in range(16)] for z,a,b,y in [(1.551,.048,.062,.044),(1.574,.073,.085,.028),(1.616,.091,.102,.016),(1.679,.099,.109,.006),(1.743,.096,.109,0),(1.784,.079,.086,0),(1.806,.042,.049,0)]],'skin')
    orb((0,.112,1.641),(.018,.021,.036),'skin',n=10)
    orb((0,.112,1.599),(.037,.005,.006),'lip',n=10)
    for s in [-1,1]:
        orb((s*.096,-.003,1.657),(.018,.02,.036),'skin',n=10)
        orb((s*.039,.106,1.676),(.022,.008,.0085),'eye',n=10)
        orb((s*.039,.113,1.676),(.007,.003,.008),'iris',n=8)
        box((s*.042,.105,1.693),(.055,.014,.009),'brow',.003,rot(-s*.076,'Y'))
    orb((0,-.008,1.742),(.115,.131,.083),'cap')
    cy((0,-.006,1.733),.117,.035,'webbing','z')
    orb((0,.113,1.718),(.116,.092,.011),'cap',rot(-.149))
    for s,side in [(-1,'L'),(1,'R')]:
        bone='Thigh'+side
        tube((s*.117,0,.935),(s*.133,.01,.506),.115,'pants',.089)
        orb((s*.133,.01,.535),(.096,.094,.084),'pants')
        box((s*.219,.011,.707),(.056,.148,.179),'webbing',.023)
        box((s*.248,.011,.758),(.026,.154,.059),'strap',.009)
        for i in range(3):orb((s*.133,.003,.523+i*.023),(.095,.097,.022),'pants',rot((i-1)*.18),n=10)
        bone='Shin'+side
        tube((s*.133,.01,.53),(s*.136,0,.197),.089,'pants',.075)
        for i in range(3):orb((s*.136,0,.221+i*.026),(.084,.083,.034),'pants',rot(i*.11),n=10)
        cy((s*.136,0,.137),.076,.164,'leather','z')
        bone='Boot'+side
        box((s*.136,.052,.066),(.154,.269,.111),'leather',.057)
        box((s*.136,.052,.019),(.157,.285,.038),'gap',.044)
        for i in range(6):
            z=.09+i*.021;tube((s*.136-.039,.082,z),(s*.136+.039,.082,z+.011),.005,'edge',n=6)
        bone='Arm'+side
        orb((s*.231,0,1.424),(.094,.109,.102),'webbing')
        tube((s*.227,0,1.439),(s*.302,0,1.159),.096,'webbing',.074)
        box((s*.351,0,1.344),(.026,.102,.119),'strap',.015,rot(-s*.234,'Y'))
        orb((s*.302,0,1.161),(.079,.079,.082),'webbing')
        bone='Fore'+side
        tube((s*.302,0,1.166),(s*.345,.064,.922),.079,'webbing',.054)
        tube((s*.338,.051,.966),(s*.345,.064,.918),.059,'strap',.053)
        orb((s*.35,.073,.871),(.037,.046,.069),'skin')
        for i in range(4):tube((s*.35,.049+i*.017,.856),(s*.343,.048+i*.017,.785+abs(1-i)*.009),.011,'skin',.009,8)
        orb((s*.324,.108,.863),(.016,.017,.041),'skin',rot(.49))
    mesh=finish('Uniform');mesh.parent=rig;mesh.modifiers.new('Armature','ARMATURE').object=rig
    # Blend adjacent sections in a band around each joint. Rigid kit stays
    # outside the bend. The boot has its own articulated sole.
    vg=mesh.vertex_groups
    for side in ['L','R']:
        for upper,lower,pivot,width in [('Arm','Fore',1.159,.083),('Thigh','Shin',.518,.093),('Shin','Boot',.109,.061)]:
            high,low=vg[upper+side],vg[lower+side]
            for vert in mesh.data.vertices:
                if abs(vert.co.z-pivot)>=width or not any(g.group in (high.index,low.index) for g in vert.groups):continue
                t=.5+.5*(vert.co.z-pivot)/width
                t=t*t*(3-2*t)
                high.add([vert.index],t,'REPLACE')
                low.add([vert.index],1-t,'REPLACE')
    rig.animation_data_create();bpy.context.scene.render.fps=24
    for name,length in [('idle',60),('sit_drive',48),('sit_passenger',48),('run',16),('grab_detain',36)]:
        act=bpy.data.actions.new(name);rig.animation_data.action=act
        for frame in range(0,length+1,1 if name=="run" else 3):
            a=frame/length*tau;wave=sin(a)
            def stride(sign):
                phase=a+(0 if sign==1 else pi)
                swing=sin(phase)
                flex=max(0,cos(phase-.24))
                upper=.19+.68*swing
                lower=-.27-.96*flex**1.4-.17*(swing+1)
                ankle=-(upper+lower)-.43*flex
                return upper,lower,ankle,.401*cos(upper)+.409*cos(upper+lower)
            drop=max(stride(-1)[3],stride(1)[3])-.81
            for b in rig.pose.bones:
                k=b.name;w=wave if k.endswith('R') else -wave
                angle=0;z=0
                twist=0
                tilt=0
                hip,knee,ankle,_=stride(1 if k.endswith('R') else -1)
                if k=='Chest':
                    angle=-.164 if name=='run' else -.028-.018*wave
                    twist=-.13*wave if name=='run' else .017*wave
                if k=='Head':
                    angle=.115 if name=='run' else .032*wave
                    twist=-.055*wave
                if k=='Pelvis':
                    z=drop if name=='run' else .003*wave
                    twist=.068*wave if name=='run' else 0
                if k.startswith('Arm'):
                    angle={'idle':-.082+.041*w,'sit_drive':.71,'sit_passenger':.29,'run':-.56*w-.22,'grab_detain':1.12-.13*cos(a)}[name]
                    tilt=(.12 if name=='run' else .055)*(1 if k.endswith('R') else -1)
                if k.startswith('Fore'):
                    angle={'idle':.205,'sit_drive':.884,'sit_passenger':.93,'run':1.19-.17*w,'grab_detain':.408}[name]
                    tilt=(-.36 if name.startswith('sit') else -.169)*(1 if k.endswith('R') else -1)
                if k.startswith('Thigh'):angle=1.48 if name.startswith('sit') else (hip if name=='run' else .075)
                if k.startswith('Shin'):angle=-1.38 if name.startswith('sit') else (knee if name=='run' else -.15)
                if k.startswith('Boot'):angle=-.10 if name.startswith('sit') else (ankle if name=='run' else .075)
                mat3=b.bone.matrix_local.to_3x3();b.rotation_mode='QUATERNION'
                b.rotation_quaternion=(mat3.inverted()@rot(twist,'Z')@rot(tilt,'Y')@rot(angle)@mat3).to_quaternion()
                b.location=mat3.inverted()@Vector((0,0,z));b.keyframe_insert('rotation_quaternion',frame=frame);b.keyframe_insert('location',frame=frame)
        track=rig.animation_data.nla_tracks.new();track.name=name;track.strips.new(name,0,act);track.mute=True;rig.animation_data.action=None
    export('npc_officer',True)
for build in [phone,van,drone,npc]:build()

