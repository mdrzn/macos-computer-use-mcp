"""MCP stdio over mutually authenticated TLS 1.3. No third-party modules."""
import argparse
import hashlib
import ipaddress
import json
import os
from pathlib import Path
import re
import socket
import socketserver
import ssl
import subprocess
import sys

import time


ROOT = Path(__file__).resolve().parents[1]
MAX = 256 * 1024

def address(ip):
    if ipaddress.ip_address(ip) not in ipaddress.ip_network('100.64.0.0/10'):
        raise ValueError('Use the private IPv4 address of the Tailscale interface')
    return ip

def identity(path, server_ip=None):
    path.mkdir(mode=0o700, parents=True, exist_ok=False)
    openssl = '/opt/homebrew/opt/openssl@3/bin/openssl'
    if not Path(openssl).exists():
        openssl = 'openssl'
    cmd = [openssl, 'req', '-newkey', 'ec', '-pkeyopt', 'ec_paramgen_curve:P-256',
           '-nodes', '-x509', '-sha256', '-days', '90', '-subj', '/CN=mac-use',
           '-addext', 'basicConstraints=critical,CA:FALSE',
           '-addext', 'keyUsage=critical,digitalSignature',
           '-addext', 'extendedKeyUsage=' + ('serverAuth' if server_ip else 'clientAuth'),
           '-keyout', str(path/'key.pem'), '-out', str(path/'cert.pem')]
    if server_ip:
        cmd += ['-addext', 'subjectAltName=IP:'+address(server_ip)]
    subprocess.run(cmd,check=True)
    (path/'key.pem').chmod(0o600)
    print(fingerprint(path/'cert.pem'))

def fingerprint(path):
    return hashlib.sha256(ssl.PEM_cert_to_DER_cert(path.read_text())).hexdigest()

def context(path, server=False):
    ctx=ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER if server else ssl.PROTOCOL_TLS_CLIENT)
    ctx.minimum_version=ssl.TLSVersion.TLSv1_3
    ctx.verify_mode=ssl.CERT_REQUIRED
    ctx.verify_flags |= ssl.VERIFY_X509_PARTIAL_CHAIN
    ctx.load_cert_chain(path/'cert.pem', path/'key.pem')
    ctx.load_verify_locations(cafile=str(path/'peer.pem'))
    if server:
        ctx.num_tickets=0
    return ctx

def policy(path, peer):
    if fingerprint(path/'peer.pem')!=peer:
        raise PermissionError('revoked')
    config=json.loads((path/'access.json').read_text())
    apps=config['apps']
    if not isinstance(apps,list) or not apps or not all(isinstance(x,str) and re.fullmatch(r'[a-zA-Z0-9.-]+',x) for x in apps):
        raise PermissionError('Explicit bundle IDs required')
    if config['mode'] not in ['read','control']:
        raise PermissionError('Invalid mode')
    return {'MACUSE_REMOTE':'1','MACUSE_APPS':','.join(apps),'MACUSE_READONLY':'0' if config['mode']=='control' else '1'}

def relay(src,dst,proc,path,peer,settings,until):
    while time.monotonic()<until:
        line=src.readline(MAX+1)
        if not line or len(line)>MAX or not line.endswith(b'\n'):
            break
        obj=json.loads(line)
        if not isinstance(obj,dict) or obj.get('jsonrpc')!='2.0' or not isinstance(obj.get('method'),str):
            break
        if policy(path,peer)!=settings or time.monotonic()>=until:
            break
        if obj['method']=='tools/call':
            print(time.strftime('%FT%T'),peer[:12],repr(obj.get('params',{}).get('name'))[:64],file=sys.stderr)
        proc.stdin.write(line)
        proc.stdin.flush()
        if 'id' in obj:
            res=proc.stdout.readline(16*1024*1024)
            if not res.endswith(b'\n'):
                break
            dst.write(res)
            dst.flush()

class Handler(socketserver.BaseRequestHandler):
    def handle(self):
        path=self.server.path
        self.request.settimeout(8)
        with context(path,True).wrap_socket(self.request,server_side=True) as tls:
            peer=hashlib.sha256(tls.getpeercert(binary_form=True)).hexdigest()
            settings=policy(path,peer)
            until=time.monotonic()+1800
            if settings['MACUSE_READONLY']=='0':
                if not sys.stdin.isatty():
                    return
                print('Controllo remoto del desktop principale per 30 minuti.',peer,settings['MACUSE_APPS'],flush=True)
                if input('Digita AUTORIZZO per consentire questa connessione: ')!='AUTORIZZO':
                    return
            tls.settimeout(120)
            with subprocess.Popen([ROOT/'bin/mac-use'],stdin=subprocess.PIPE,stdout=subprocess.PIPE,env={**os.environ,**settings}) as p:
                try:
                    with tls.makefile('rb') as src,tls.makefile('wb') as dst:
                        relay(src,dst,p,path,peer,settings,until)
                finally:
                    p.stdin.close()
                    try:
                        p.wait(timeout=3)
                    except subprocess.TimeoutExpired:
                        p.terminate()

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument('action',choices=['identity','serve','proxy','fingerprint'])
    ap.add_argument('path',type=Path)
    ap.add_argument('--ip',type=address)
    ap.add_argument('--port',type=int,default=9381)
    a=ap.parse_args()
    if a.action=='identity':
        identity(a.path,a.ip)
    elif a.action=='fingerprint':
        print(fingerprint(a.path/'peer.pem'))
    elif not a.ip:
        ap.error('--ip required')
    elif a.action=='serve':
        if subprocess.check_output(['tailscale','ip','-4'],text=True).strip()!=a.ip:
            ap.error('Tailscale address mismatch')
        context(a.path,True)
        policy(a.path,fingerprint(a.path/'peer.pem'))
        with socketserver.TCPServer((a.ip,a.port),Handler) as server:
            server.path=a.path
            print('Mac Use TLS',server.server_address,flush=True)
            server.serve_forever()
    else:
        with socket.create_connection((a.ip,a.port),timeout=10) as tcp,context(a.path).wrap_socket(tcp,server_hostname=a.ip) as tls:
            if hashlib.sha256(tls.getpeercert(binary_form=True)).hexdigest()!=fingerprint(a.path/'peer.pem'):
                raise PermissionError('Unexpected peer')
            tls.settimeout(180)
            with tls.makefile('rb') as src:
                for line in sys.stdin.buffer:
                    if len(line)>MAX:
                        raise ValueError('Frame too large')
                    tls.sendall(line)
                    if 'id' in json.loads(line):
                        data=src.readline(16*1024*1024)
                        if not data.endswith(b'\n'):
                            raise ConnectionError('Remote disconnected')
                        sys.stdout.buffer.write(data)
                        sys.stdout.buffer.flush()
if __name__=='__main__':
    main()
