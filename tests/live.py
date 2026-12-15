import json, subprocess, time, os, sys, statistics
from pathlib import Path
root=Path(__file__).resolve().parents[1]
os.chdir(root)
app=root/'bin/MacUseFixture.app/Contents'
(app/'MacOS').mkdir(parents=True,exist_ok=True)
import plistlib
(app/'Info.plist').write_bytes(plistlib.dumps(dict(CFBundleIdentifier="local.macuse.fixture",CFBundleExecutable="Fixture",CFBundlePackageType="APPL",LSUIElement=True)))
exe=app/'MacOS/Fixture'
if not exe.exists() or exe.stat().st_mtime<Path('tests/Fixture.swift').stat().st_mtime:
    subprocess.run(['swiftc','tests/Fixture.swift','-o',exe],check=True)
    subprocess.run(['codesign','--force','-s','-',app.parent],check=True)
env={**os.environ,'MACUSE_APPS':'local.macuse.fixture'}
p=subprocess.Popen(['bin/mac-use'],stdin=-1,stdout=-1,env=env)
def call(name,**a):
    p.stdin.write((json.dumps(dict(jsonrpc="2.0",id=1,method="tools/call",params=dict(name=name,arguments=a)))+'\n').encode())
    p.stdin.flush()
    res=json.loads(p.stdout.readline())['result']
    if res.get('isError'): raise RuntimeError(res)
    return res['content'][0].get('text','image')
f=None
try:
    status=json.loads(call('status'))
    print(status,flush=True)
    assert status['screen']
    test='--input' in sys.argv or '--background' in sys.argv
    if test:
        assert status['accessibility'] and status['armed'], 'Enable Accessibility and input first'
    assert status['mode']=='dry-run'
    if '--model' in sys.argv:
        print(call('warmup'),flush=True)
    f=subprocess.Popen([exe]+(['--input'] if test and '--background' not in sys.argv else []),stdout=-1)
    for i in range(25):
        time.sleep(.2)
        rows=json.loads(call('windows'))
        if rows:break
    assert len(rows)==1,rows
    w=rows[0]['window']
    timings=[]
    for _ in range(8):
        start=time.monotonic()
        assert call('screenshot',window=w)=='image'
        timings.append((time.monotonic()-start)*1000)
    print('8 captures median ms',round(statistics.median(timings),1),flush=True)
    assert json.loads(call('click',window=w,x=163,y=100))['executed'] is False
    preview=call('batch',window=w,steps=[dict(op='type_text',text='private'),dict(op='click',x=1,y=2)])
    assert 'private' not in preview and json.loads(preview)['executed'] is False
    for bad in [True,-1,999999]:
        try: call('click',window=w,x=bad,y=1)
        except RuntimeError: pass
        else: raise AssertionError('invalid coordinates accepted')
    print(call('ocr',window=w),flush=True)
    print(call('find',window=w,label='Salva documento'),flush=True)
    if '--model' in sys.argv:
        point=json.loads(call('predict',window=w,instruction='Click the Salva documento text'))
        print(point,flush=True)
        assert point['engine']=='ocr' and abs(point['y']-100)<20
        print(call('predict',window=w,instruction='Move to the center of the window'),flush=True)
        print(call('close'))
    if '--background' in sys.argv:
        import select
        call('set_mode',mode='background')
        call('screenshot',window=w)
        assert 'Confirm' in call('inspect',window=w)
        center=json.loads(call('find',window=w,label='Confirm'))
        call('click',window=w,x=center['x'],y=center['y'])
        assert select.select([f.stdout],[],[],3)[0], 'button did not receive click'
        assert f.stdout.readline().strip()==b'background','target took focus'
        print('Background click verified')
    elif test:
        call('set_mode', mode='drive')
        call('screenshot',window=w)
        print(call('type_text',window=w,text='Mac Use 42'))
        assert f.communicate(timeout=3)[0].strip()==b'verified'
        print('Input verified')
finally:
    if f and f.poll() is None:f.terminate();f.wait()
    p.stdin.close()
    p.wait(timeout=4)
