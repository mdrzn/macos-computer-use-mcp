import io, json, os, shutil, ssl, subprocess, sys, tempfile, time
from pathlib import Path
root=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(root/'remote'))
import bridge
def request(method,params=None):
    return (json.dumps(dict(id=1,jsonrpc='2.0',method=method,params=params or {}))+'\n').encode()
def check(read):
    with subprocess.Popen([root/'bin/mac-use'],stdin=-1,stdout=-1,env={**os.environ,'MACUSE_READONLY':str(int(read))}) as proc:
        def call(method,**kw):
            proc.stdin.write(request(method,kw));proc.stdin.flush()
            return json.loads(proc.stdout.readline())['result']
        assert call('initialize',protocolVersion='2025-06-18')['protocolVersion']=='2025-06-18'
        names=[x['name'] for x in call('tools/list')['tools']]
        assert ('click' in names)!=read and ('batch' in names)!=read
        assert json.loads(call('tools/call',name='status')['content'][0]['text'])['readOnly']==read
        assert call('tools/call',name='click',arguments={'window':'1','x':1,'y':2})['isError']
        assert call('tools/call',name='unknown')['isError']
        assert call('tools/call',name='screenshot',arguments={'bad':1})['isError']
        proc.stdin.close()
        print('stdio OK',names)

def connect(server,client):
    i,o,j,p=[ssl.MemoryBIO() for _ in range(4)]
    c=bridge.context(client).wrap_bio(i,o,server_hostname='100.66.0.1')
    s=bridge.context(server,True).wrap_bio(j,p,server_side=True)
    done=set()
    for _ in range(10):
        for obj,output,other in [(c,o,j),(s,p,i)]:
            try:
                obj.do_handshake()
                done.add(obj)
            except ssl.SSLWantReadError:
                pass
            other.write(output.read())
        if len(done)==2:
            c.write(request('ping'));j.write(o.read())
            assert s.read()==request('ping')
            return
    raise AssertionError('incomplete handshake')
check(False)
check(True)
with tempfile.TemporaryDirectory() as d:
    host,client,bad=[Path(d)/x for x in ('host','client','bad')]
    bridge.identity(host,'100.66.0.1')
    for peer in (client,bad):
        bridge.identity(peer)
        shutil.copy(host/'cert.pem',peer/'peer.pem')
    shutil.copy(client/'cert.pem',host/'peer.pem')
    connect(host,client)
    try:
        connect(host,bad)
    except ssl.SSLError:
        print('mTLS OK, unknown identity rejected')
    else:
        raise AssertionError('untrusted peer accepted')
    (host/'access.json').write_text('{"apps":["com.apple.TextEdit"],"mode":"read"}')
    peer=bridge.fingerprint(client/'cert.pem')
    settings=bridge.policy(host,peer)
    with subprocess.Popen([root/'bin/mac-use'],stdin=-1,stdout=-1,env={**os.environ,**settings}) as proc:
        dst=io.BytesIO()
        bridge.relay(io.BytesIO(request('tools/list')),dst,proc,host,peer,settings,time.monotonic()+2)
        assert b'"windows"' in dst.getvalue() and b'"click"' not in dst.getvalue()
        proc.stdin.close()
    print('Remote read-only relay OK')
