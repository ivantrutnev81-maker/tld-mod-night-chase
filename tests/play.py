from pathlib import Path
import tempfile,sys,subprocess,os,shutil,json
base=Path(__file__).resolve().parents[1]
game=base.parents[1]
mode=sys.argv[1]
case=base/'tests'/('profile_'+mode)
home=case/'TLD'
mod=home/'night_chase_mod_pack'
mod.mkdir(parents=True,exist_ok=True)
shutil.copyfile(base/'mods/night_chase_mod/boot.gd',mod/'boot.gd')
shutil.copyfile(base/'dist/mod.pck',mod/'mod.pck')
cfg='[application]\nrun/main_scene="res://addons/tld_items/tld_world.tscn"\n[net]\nport=29936\n[autoload]\nNightChaseBoot="*user://night_chase_mod_pack/boot.gd"\nTestNight="*user://probe.gd"\n'
if mode=='cs':
    path=home/'cs_shop_mod_pack';path.mkdir(exist_ok=True)
    shutil.copyfile(base.parent/'CsShopMod/boot.gd',path/'boot.gd')
    shutil.copyfile(base.parent/'CsShopMod/tools/library_port/dist/mod.pck',path/'cs_shop_mod.pck')
    cfg+='CsShopMod="*user://cs_shop_mod_pack/boot.gd"\n'
if mode.startswith("base"):
    cfg=cfg.replace('NightChaseBoot="*user://night_chase_mod_pack/boot.gd"\n','')
    (home/'probe.gd').write_text((base/'tests/vanilla.gd').read_text(encoding="utf-8").replace("TESTMODE",mode),encoding="utf-8")
(home/'override.cfg').write_text(cfg,encoding='utf8')
if not mode.startswith('base'):
    (home/'probe.gd').write_text((base/'tests'/('lan.gd' if mode in ['host','client'] else 'probe.gd')).read_text(encoding='utf8').replace('TESTMODE',mode),encoding='utf8')
log=case/'game.log'
args=['--headless'] if mode!='screen' else ['--windowed','--resolution','1440x810','--rendering-method','gl_compatibility','--rendering-driver','opengl3']
p=subprocess.Popen([str(game/'TheLongDrive.exe'),*args,'--audio-driver','Dummy','--log-file',str(log),'--max-fps','60'],cwd=game,env=dict(os.environ,APPDATA=str(case)),stdout=subprocess.DEVNULL,stderr=subprocess.STDOUT)
try:p.wait(145)
except subprocess.TimeoutExpired:p.kill();p.wait()
txt=log.read_text(encoding='utf8',errors='replace')
print('\n'.join(x for x in txt.splitlines() if any(k in x for k in ['[NC TEST]','[NightChase]','SCRIPT ERROR','ERROR:','[FAIL]']))[:4000])
print(mode,'exit',p.returncode,'errors',txt.count('SCRIPT ERROR'),'passes',txt.count('[NC TEST]'))
sys.exit(1 if p.returncode or 'SCRIPT ERROR' in txt or '[FAIL]' in txt or 'NC_DONE' not in txt else 0)

