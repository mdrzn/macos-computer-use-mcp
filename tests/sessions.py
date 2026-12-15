"""Check session boundaries in an isolated copy. No desktop input is sent."""
import json
import os
import shutil
import subprocess
import tempfile
import time
from pathlib import Path

root = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory() as tmp:
    path = Path(tmp)
    (path/'bin').mkdir()
    exe = shutil.copy(root/'bin/mac-use', path/'bin')
    for remote in ('1','0'):
        with subprocess.Popen([exe], stdin=-1, stdout=-1, text=True,
                              env={**os.environ,'MACUSE_REMOTE':remote, 'MACUSE_READONLY':'0',
                                   'MACUSE_APPS':'local.macuse.fixture'}) as proc:
            def call(name, **args):
                request = dict(id=1, jsonrpc='2.0', method='tools/call',
                               params=dict(name=name, arguments=args))
                print(json.dumps(request), file=proc.stdin, flush=True)
                return json.loads(proc.stdout.readline())['result']

            assert call('set_mode',mode='background')['isError']
            assert call('set_mode',mode='drive')['isError']
            assert call('set_mode',mode='bad')['isError']
            assert not call('set_mode',mode='dry-run').get('isError')
            voice = path/'.voice'
            voice.write_text('Test')
            if remote=='1':
                assert call('voice_instruction')['isError'] and voice.exists()
            else:
                assert call('voice_instruction')['content'][0]['text']=='Test'
                assert call('voice_instruction')['isError']
                voice.write_text('Expired')
                os.utime(voice, (time.time()-61,)*2)
                assert call('voice_instruction')['isError'] and not voice.exists()
            (path/'PAUSED').touch()
            assert call('windows')['isError']
            (path/'PAUSED').unlink()
            proc.stdin.close()
print('Session defaults, pause, voice delivery and expiry OK')
