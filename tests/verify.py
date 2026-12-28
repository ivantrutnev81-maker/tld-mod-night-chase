from pathlib import Path
from PIL import Image
import numpy as np, json, struct, hashlib, zipfile, shutil
root=Path(__file__).resolve().parents[1]
dist=root/'dist'
mod=root/'mods/night_chase_mod'
assets=mod/'assets'
maps=list((assets/'textures').glob('*.png'))
for f in maps:
    a=np.asarray(Image.open(f))
    assert a.shape[:2]==(512,512)
    if f.stem in ('plates','wallpaper'):continue
    assert np.array_equal(a[:,0],a[:,-1]) and np.array_equal(a[0],a[-1]),f
    if f.stem.endswith('_orm'):
        r=a[:,:,1]/255
        m=a[:,:,2]/255
        if f.stem.split('_')[0] in ('webbing','rubber','tread','leather'):
            assert r.min()>=.78 and r.max()<=.92 and m.max()==0
        else:assert r.min()>=.45 and r.max()<=.65 and m.min()>=.50 and m.max()<=.8
print('Textures OK',len(maps))
for f in (assets/'models').glob('*.glb'):
    data=f.read_bytes()
    meta=json.loads(data[20:20+struct.unpack_from('<I',data,12)[0]])
    assert all('uri' not in image for image in meta['images'])
    assert all('uri' not in buf for buf in meta['buffers'])
    assert (f.with_suffix('.scn')).exists()
    if f.stem=='npc_officer':assert {a['name'] for a in meta['animations']}=={'grab_detain','run','idle','sit_drive'}
    print(f.name,"embedded images",len(meta['images']),"PBR normals",sum('normalTexture' in x for x in meta['materials']))
assert not any(f.suffix.lower() in ('.wav','.mp3','.ogg') for f in mod.rglob('*'))
assert len(json.loads((assets/'audio/audio_config.json').read_text()))==7
for line in (dist/'SHA256SUMS.txt').read_text().splitlines():
    digest,name=line.split('  ')
    assert digest==hashlib.sha256((dist/name).read_bytes()).hexdigest()
raw=(dist/'mod.pck').read_bytes()
offset,index=struct.unpack_from('<QQ',raw,24)
n=struct.unpack_from('<I',raw,index)[0];index+=4
for k in range(n):
    l=struct.unpack_from('<I',raw,index)[0];index+=4
    name=raw[index:index+l].decode().strip('\0');index+=l
    start,size=struct.unpack_from('<QQ',raw,index);index+=36
    assert name.startswith('mods/night_chase_mod/') and (root/name).read_bytes()==raw[offset+start:offset+start+size],name
print("PCK matches",n,"sources. All checksums OK.")
images=dist/'Screenshots'
images.mkdir(exist_ok=True)
for f in ['call','sms','night','detain','escort','over']:
    shutil.copyfile(root/'tests/profile_screen/TLD'/(f+'.jpg'),images/(f+'.jpg'))
for f in ['smartphone','chase_van','drone','npc_officer']:
    shutil.copyfile(root/'tests'/(f+'.jpg'),images/(f+'.jpg'))
shutil.copyfile(assets/'audio/audio_config.json',dist/'audio_config.json')
for role in ['host','client','baseclient','basehost','screen','cs']:
    path=root/'tests'/('profile_'+role)/'game.log'
    if not path.is_file():continue
    log=path.read_text(encoding='utf-8',errors='replace')
    print(role,'script errors',log.count('SCRIPT ERROR'),'other errors',log.count('ERROR:'),'done',[s.strip() for s in log.splitlines() if 'NC_DONE' in s])

