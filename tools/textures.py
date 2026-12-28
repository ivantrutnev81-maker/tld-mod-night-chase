"""Orthographic material sources, tileable in both directions. sRGB + OpenGL normal + packed ORM."""
from pathlib import Path
import numpy as np
from PIL import Image,ImageDraw,ImageFont
out=Path(__file__).resolve().parents[1]/'mods/night_chase_mod/assets/textures'
out.mkdir(parents=True,exist_ok=True)
rng=np.random.default_rng(5153)
n=512
y,x=np.mgrid[0:n,0:n]/(n-1)
def field(k):
    a=rng.standard_normal((k,k))
    u,v=x*k,y*k;i,j=u.astype(int),v.astype(int)
    u-=i;v-=j;u=u*u*(3-2*u);v=v*v*(3-2*v)
    return sum(a[(j+h)%k,(i+w)%k]*(v if h else 1-v)*(u if w else 1-u) for h in range(2) for w in range(2))
def byte(a):return np.clip(a,0,255).astype('uint8')
def seam(a):
    a[-1]=a[0];a[:,-1]=a[:,0];return a
def write(name,base,noise,metal,depth,color=0):
    a=seam(byte(np.array(base)+noise[:,:,None]+color))
    l=a.astype(float).mean(2);h=(l-l.mean())/255
    dx,dy=[(np.roll(h,1,i)-np.roll(h,-1,i))*depth for i in [1,0]]
    norm=np.stack([dx,-dy,np.ones_like(h)],2);norm/=np.linalg.norm(norm,axis=2,keepdims=True)
    lo,hi=(.45,.65) if metal else (.78,.92)
    rough=np.clip((lo+hi)/2+.05*(l.mean()-l)/l.std(),lo+.004,hi-.004)
    orm=np.stack([np.ones_like(h),rough,np.ones_like(h)*metal],2)
    for k,b in [('albedo',a),('normal',byte(127.5+127.5*norm)),('roughness',byte(255*rough)),('orm',byte(255*orm))]:
        Image.fromarray(seam(b)).save(out/(name+'_'+k+'.png'),optimize=True)
fine=field(222);dust=field(6)*4+field(20)*2+field(67)*2
chip=(field(40)+field(160)*.55+fine*.36>2.05)
scratches=Image.new('L',(n,n));d=ImageDraw.Draw(scratches)
for _ in range(90):
    i,j=rng.integers(40,n-41,2)
    d.line((i,j,i+rng.integers(-35,36),j+rng.integers(-13,14)),fill=int(rng.integers(7,51)))
wear=chip*44+np.array(scratches)+dust+fine*4
write('olive',[89,88,74],wear,.62,1.3,chip[:,:,None]*[13,2,-14])
def dist(z):return abs(z-np.round(z))
panel=np.minimum(dist(x*2),dist(y*2))
rivet=(dist((x-.017)*12)**2+dist((y-.017)*12)**2<.003)&(panel<.026)
write('graphite',[67,72,78],wear*.58-30*(panel<.004)+12*((panel>.004)&(panel<.009))+rivet*33,.55,2)
write('webbing',[71,72,55],dust*.58+fine*3+7*np.sin(x*np.pi*288)*np.cos(y*np.pi*248),0,2.4)
write('leather',[60,49,39],fine*5+dust+field(129)*5+np.maximum(0,field(58)-.8)*7,0,1.7)
write('rubber',[32,32,31],dust*.7+fine*4,0,1.4)
write('tread',[39,39,37],dust*.75+fine*4-18*((dist(x*6)<.044)|(dist(10*y+abs(x-.5)*5)<.081)),0,3.8)
write('armor',[39,41,43],wear*.58,.54,1.25)
a=Image.new('RGB',(512,512),(57,58,51));d=ImageDraw.Draw(a)
for i,t in enumerate(['Е 347 НС   52','ТРАНСПОРТ   •   452','ГРУЗ   800 КГ','24 V    /    04 – 21']):
    d.rounded_rectangle((4,128*i+5,507,128*i+122),10,fill='#aca890' if i==0 else '#363733',outline='#181916',width=5)
    d.text((256,i*128+62),t,font=ImageFont.truetype('C:/Windows/Fonts/arialbd.ttf',66 if not i else 41),anchor='mm',fill='#242520' if not i else '#b6b19a')
    for u in (18,494):d.ellipse((u-5,i*128+59,u+5,i*128+69),fill='#777872')
Image.fromarray(byte(np.asarray(a)+dust[:,:,None])).save(out/'plates.png')
t=np.exp(-((x-.23)**2+(y-.32)**2)*4)
Image.fromarray(byte(np.array([13,19,32])+t[:,:,None]*[12,43,43]+y[:,:,None]*[12,-4,1]+(x>y*.7+.54)[:,:,None]*[6,6,6])).save(out/'wallpaper.png')
print(out)
