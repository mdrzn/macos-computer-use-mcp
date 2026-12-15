"""Local MLX inference only. No window access, input injection or network."""
import os, sys, json, select, time, io, base64
from pathlib import Path
os.environ.update(HF_HUB_OFFLINE="1", TRANSFORMERS_OFFLINE="1", TOKENIZERS_PARALLELISM="false")
out=sys.stdout
sys.stdout=sys.stderr
start=time.monotonic()
from dexter_server.mlx_runner import MlxRunner
from dexter_server.runner import ServedSizes, require_model_dir
from dexter_server.config import CAPTURE_SIZES, MODEL_REPO, PROMPT_DEVICE
from dexter_server.session import build_probe, JpegFrame, format_task_prompt
from dexter_model.episode import PixelSize
from huggingface_hub import snapshot_download
import mlx.core as mx
from PIL import Image

revision='145b45ae6225c1623f0da38c93705b7cb0a6a4c6'
path=Path(__file__).resolve().parents[1]/".refs/dexter-weights"
if not path.is_dir():
    path=Path(snapshot_download(MODEL_REPO,revision=revision,local_files_only=True))
runner=MlxRunner.load(require_model_dir(path),mx.bfloat16,CAPTURE_SIZES)
def infer(jpeg,task,pos):
    start=time.monotonic()
    frame=JpegFrame.read(jpeg)
    h,w=frame.hw
    runner.sizes=ServedSizes(runner.pipeline,(PixelSize(w,h),))
    fire=build_probe(runner.checkpoint,format_task_prompt(task,PROMPT_DEVICE,w,h),frame)
    for row in fire.states:
        row[:2]=pos
    res=runner.run(fire)
    x,y=res.pointer_xy
    left,right,scroll=res.actions[:,2:].T
    return dict(x=min(w-1,int(x*w)),y=min(h-1,int(y*h)),left=bool(max(left)>.5),
                right=bool(max(right)>.5),scroll=float(sum(scroll)),impossible=bool(res.task_status[2]>=.9),
                ms=round((time.monotonic()-start)*1000,1))

def send(**kw):
    print(json.dumps(kw,allow_nan=False),file=out,flush=True)
buf=io.BytesIO()
Image.new('RGB',(1024,768),'white').save(buf,format='JPEG')
infer(buf.getvalue(),'Move to the center of the screen.',[.5,.5])
send(ready=True,load_ms=round((time.monotonic()-start)*1000))
while select.select([sys.stdin],[],[],300)[0]:
    line=sys.stdin.buffer.readline(12_000_000)
    if not line:break
    try:
        req=json.loads(line)
        send(**infer(base64.b64decode(req['jpeg'],validate=True),req['instruction'],req['position']))
    except Exception as e:
        send(error=str(e)[:300])
