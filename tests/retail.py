"""Run one isolated Steam process, with deterministic timeout and explicit completion."""
from pathlib import Path
import os,json,subprocess,sys,shutil,time,tempfile
base=Path(__file__).resolve().parents[1]
game=base.parents[1]
mode=sys.argv[1]
args=sys.argv[2:]
case=base/'tests'/('profile_v2_'+('arrest_' if '--arrest' in args else '')+('store' if mode.startswith('store') else mode))
home=case/'TLD'
mod=home/'night_chase_mod_pack'
home.mkdir(parents=True,exist_ok=True)
if not mode.startswith('store'):
    mod.mkdir(exist_ok=True)
    shutil.copyfile(base/'mods/night_chase_mod/boot.gd',mod/'boot.gd')
    shutil.copyfile(base/'dist/mod.pck',mod/'mod.pck')
cfg='[application]\nrun/main_scene="res://addons/tld_items/tld_world.tscn"\n[autoload]\n'
if mode=='physics':
    cfg+='SVTest="*user://probe.gd"\n'
elif mode.startswith('store'):
    lib=home/'tld_library'
    lib.mkdir(exist_ok=True)
    src=Path(os.environ['APPDATA'])/'TLD/tld_library/boot.gd'
    if not src.exists():src=base.parent/'TldLibrary/addons/tld_library/boot.gd'
    shutil.copyfile(src,lib/'boot.gd')
    cfg=(cfg if mode=='store_verify' else '[autoload]\n')+'TldLibrary="*user://tld_library/boot.gd"\nSVTest="*user://probe.gd"\n'
else:
    cfg+='NightChaseBoot="*user://night_chase_mod_pack/boot.gd"\nSVTest="*user://probe.gd"\n'
if '--cs' in args:
    path=home/'cs_shop_mod_pack';path.mkdir(exist_ok=True)
    shutil.copyfile(base.parent/'CsShopMod/boot.gd',path/'boot.gd')
    shutil.copyfile(base.parent/'CsShopMod/tools/library_port/dist/mod.pck',path/'cs_shop_mod.pck')
    cfg+='CsShopMod="*user://cs_shop_mod_pack/boot.gd"\n'
if '--old' in args:
    user=home/'night_chase_mod'
    user.mkdir(exist_ok=True)
    (user/'config.json').write_text('{"detain_seconds":4.5, "attack_min_seconds":332, "van_speed":36, "debug_hotkeys":true}')
(home/'override.cfg').write_text(cfg,encoding='utf8')
src=('online_arrest' if '--arrest' in args else 'lan2') if mode in ['host','client'] else ('store' if mode.startswith('store') else ('retail2' if mode in ['screen','cs','solo','seated'] else mode))
(home/'probe.gd').write_text((base/'tests'/(src+'.gd')).read_text(encoding='utf8').replace('TESTMODE',mode),encoding='utf8')
log=case/('restart.log' if mode=='store_verify' else 'game.log')
display=['--headless'] if '--show' not in args else ['--windowed','--resolution','1440x810','--rendering-method','gl_compatibility','--rendering-driver','opengl3']
with (case/'console.txt').open('wb') as out:
    p=subprocess.Popen([str(game/'TheLongDrive.exe'),*display,'--audio-driver','Dummy','--log-file',str(log),'--max-fps','60','--flush-output'],cwd=game,env=dict(os.environ,APPDATA=str(case)),stdout=out,stderr=subprocess.STDOUT)
    try:p.wait(150)
    except subprocess.TimeoutExpired:p.kill();p.wait()
txt=log.read_text(encoding='utf8',errors='replace')
print('\n'.join(x for x in txt.splitlines() if any(k in x for k in ['[SV]','[NightChase]','SCRIPT ERROR','[FAIL]','[SVO]','[Library]','ERROR:']) and not x.startswith('WARNING:'))[:4100])
print(mode,'exit',p.returncode,'script errors',txt.count('SCRIPT ERROR'),'passes',txt.count('[OK]'))
sys.exit(1 if p.returncode or 'SCRIPT ERROR' in txt or '[FAIL]' in txt or '[SV] DONE' not in txt else 0)
