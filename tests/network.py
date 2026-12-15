"""End-to-end private localhost test with disposable identities."""
import json, socketserver, socket, subprocess, ssl, threading, tempfile, shutil, sys
from pathlib import Path
root=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(root/'remote'))
import bridge
with tempfile.TemporaryDirectory() as tmp:
    host,client=[Path(tmp)/n for n in ('host','client')]
    bridge.identity(host,'100.66.0.1')
    bridge.identity(client)
    shutil.copy(host/'cert.pem', client/'peer.pem')
    shutil.copy(client/'cert.pem', host/'peer.pem')
    (host/'access.json').write_text('{"apps":["local.macuse.fixture"],"mode":"read"}')
    with socketserver.TCPServer(('127.0.0.1',0),bridge.Handler) as server:
        server.path=host
        thread=threading.Thread(target=server.handle_request,daemon=True)
        thread.start()
        with socket.create_connection(server.server_address,timeout=8) as tcp, bridge.context(client).wrap_socket(tcp,server_hostname='100.66.0.1') as tls:
            stream=tls.makefile('rb')
            def send(method,params={}):
                tls.sendall((json.dumps(dict(jsonrpc='2.0',method=method,id=1,params=params))+'\n').encode())
                return json.loads(stream.readline())['result']
            assert send('initialize')['serverInfo']['name']=='mac-use'
            assert 'click' not in [t['name'] for t in send('tools/list')['tools']]
            assert send('tools/call',{'name':'click','arguments':{'x':0,'y':0,'window':'0'}})['isError']
            assert json.loads(send('tools/call',{'name':'status'})['content'][0]['text'])['readOnly']
            print('OK',tls.version(),'loopback, Swift MCP, denied write')
            stream.close()
        thread.join(5)
        assert not thread.is_alive()
