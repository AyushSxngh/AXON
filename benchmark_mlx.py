"""Warm end-to-end MLX versus PyTorch MPS on identical two-question inputs."""
import os
os.environ.setdefault('MLX_ENABLE_TF32','0')
import json
import statistics
import time
from pathlib import Path
from mlx_engine import load
from rl_agent_api import RLAgent
import torch

questions=json.loads((Path(__file__).parent/'presets.json').read_text())['demo_triage']['questions']
state={'body':'We were billed twice for March. Please refund the duplicate charge.'}
a=load()
b=RLAgent(str(a.path),device='mps' if torch.backends.mps.is_available() else 'cpu')
report={}
for name,call in [('MLX Metal',a.predict),(f'PyTorch {b.device}',b.system_one)]:
    for _ in range(5): call(state,questions)
    elapsed=[]
    for _ in range(30):
        start=time.perf_counter(); call(state,questions); elapsed.append((time.perf_counter()-start)*1000)
    report[name]={'median_ms':round(statistics.median(elapsed),2),'min_ms':round(min(elapsed),2),'iterations':len(elapsed)}
Path('benchmark-results.json').write_text(json.dumps(report,indent=2)+'\n')
print(json.dumps(report,indent=2))
