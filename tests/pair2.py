import subprocess,sys,time
host=subprocess.Popen([sys.executable,'tests/retail.py','host',*sys.argv[1:]])
time.sleep(3)
client=subprocess.Popen([sys.executable,'tests/retail.py','client',*sys.argv[1:]])
rc=client.wait()
rh=host.wait()
sys.exit(rc or rh)
