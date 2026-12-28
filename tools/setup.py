from pathlib import Path
import subprocess as sp, gzip, os, hashlib, tempfile, shutil
root=Path(__file__).resolve().parents[1]
dist=root/'dist'
pack=dist/'mod.pck'
setup=dist/'The_SVO_Drive_0.2.0_Setup.exe'
boot=root/'mods/night_chase_mod/boot.gd'
csc=Path(os.environ['WINDIR'])/'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
with tempfile.TemporaryDirectory() as work:
    gz=Path(work)/'mod.pck.gz'
    gz.write_bytes(gzip.compress(pack.read_bytes(),compresslevel=5,mtime=0))
    sp.run([str(csc),'/nologo','/target:winexe','/platform:anycpu','/optimize+','/codepage:65001','/r:System.Drawing.dll','/r:System.Windows.Forms.dll','/r:System.Core.dll','/out:'+str(setup),'/resource:'+str(gz)+',mod.pck.gz','/resource:'+str(boot)+',boot.gd',str(root/'tools/Setup.cs')],check=True)
    env=dict(os.environ,APPDATA=work)
    def run(arg):
        p=sp.run([str(setup),arg,str(root.parents[1])],env=env,capture_output=True,creationflags=sp.CREATE_NO_WINDOW)
        if p.returncode:raise ValueError((p.returncode,p.stdout,p.stderr))
    run('--verify')
    profile=Path(work)/'TLD'
    profile.mkdir()
    cfg=profile/'override.cfg'
    before=b'[internationalization]\r\nlocale/fallback="ru"\r\n[autoload]\r\nTldLibrary="*user://tld_library/boot.gd"\r\n'
    cfg.write_bytes(before)
    run('--install')
    assert (profile/'night_chase_mod_pack'/'mod.pck').read_bytes()==pack.read_bytes()
    assert (profile/'night_chase_mod_pack'/'boot.gd').read_bytes()==boot.read_bytes()
    assert b'NightChaseBoot=' in cfg.read_bytes() and b'TldLibrary=' in cfg.read_bytes()
    marker=profile/'night_chase_mod/assets/audio/.preserve'
    marker.write_text("test",encoding="ascii")
    # Simulate the legacy marker and verify the actual backward-compatible path.
    stamp=profile/'night_chase_mod_pack/.installed'
    stamp.write_bytes(stamp.read_bytes().replace(b'The SVO Drive 0.2.0',b'Night Chase 0.1.0'))
    (profile/'night_chase_mod_pack/mod.pck').write_bytes(b'old placeholder')
    run('--install')
    assert stamp.read_bytes().startswith(b'The SVO Drive 0.2.0')
    assert (profile/'night_chase_mod_pack/mod.pck').read_bytes()==pack.read_bytes()
    run('--rollback')
    assert cfg.read_bytes()==before and marker.read_text()=='test'
    run('--install')
    cfg.write_bytes(cfg.read_bytes()+b'AnotherMod="*user://example/boot.gd"\r\n')
    run('--uninstall')
    assert b'AnotherMod' in cfg.read_bytes() and b'NightChaseBoot' not in cfg.read_bytes()
    assert marker.exists()
    print('PASS verify, install, update, rollback, third-party hook and user audio directory')
hashes=[]
for f in [setup,pack,dist/'night_chase_mod-0.2.0.zip']:
    hashes.append(hashlib.sha256(f.read_bytes()).hexdigest()+'  '+f.name)
(dist/'SHA256SUMS.txt').write_text('\n'.join(hashes)+'\n',encoding='ascii')
print(*hashes,sep='\n')

