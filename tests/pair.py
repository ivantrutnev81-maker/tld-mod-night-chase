import subprocess,sys,time
prefix='base' if 'base' in sys.argv else ''
host=subprocess.Popen([sys.executable,'tests/play.py',prefix+'host'])
time.sleep(3)
client=subprocess.Popen([sys.executable,'tests/play.py',prefix+'client'])
c=client.wait()
h=host.wait()
sys.exit(c or h)
