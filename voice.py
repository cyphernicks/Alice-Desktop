import base64, io, json, re, sys, wave
from pathlib import Path
import numpy as np
from kokoro_onnx import Kokoro
base=Path.home()/'Library/Application Support/Alice/Voice'
model=Kokoro(str(base/'kokoro-v1.0.int8.onnx'),str(base/'voices-v1.0.bin'))
with np.load(base/'voices-v1.0.bin') as bank:
    original = (0.52*bank['af_heart'] + 0.32*bank['af_bella'] + 0.16*bank['af_sarah']).astype(np.float32)
    alice = original if '--original' in sys.argv else bank['af_heart'].astype(np.float32)
for line in sys.stdin:
    try:
        text=json.loads(line).replace("’", "'").replace("—", ", ").replace("…", "...")
        text=re.sub(r"[*_`#]", "", text).strip()
        pace=0.95 if len(text.split())<6 else (1.03 if text.endswith("?") else 1.0)
        audio,rate=model.create(text,voice=alice,speed=pace,lang='en-us',sentence_pause=0.22,clause_pause=0.12)
        buf=io.BytesIO()
        with wave.open(buf,'wb') as f:
            f.setparams((1,2,rate,0,'NONE','NONE'))
            f.writeframes((np.clip(audio,-1,1)*32767).astype('<i2').tobytes())
        print(base64.b64encode(buf.getvalue()).decode(),flush=True)
    except Exception as err:
        print(err,file=sys.stderr)
        print('ERROR',flush=True)
