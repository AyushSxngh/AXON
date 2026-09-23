"""Convert without PyTorch; float32 by default to preserve parity."""
import argparse
import shutil
from pathlib import Path
import mlx.core as mx
from . import checkpoint_path
from .model import mapped_weights

def main():
    p=argparse.ArgumentParser()
    p.add_argument('--checkpoint',default='multilingual')
    p.add_argument('--output',required=True)
    p.add_argument('--dtype',choices=['float32','float16','bfloat16'],default='float32')
    args=p.parse_args()
    source=checkpoint_path(args.checkpoint); dest=Path(args.output)
    if source.resolve()==dest.resolve(): p.error('Output must be a new directory')
    dest.mkdir(parents=True,exist_ok=True)
    weights={k:v.astype(getattr(mx,args.dtype)) for k,v in mapped_weights(mx.load(str(source/'model.safetensors')))}
    mx.save_safetensors(str(dest/'model.mlx.safetensors'),weights)
    for folder in ('encoder','tokenizer'): shutil.copytree(source/folder,dest/folder,dirs_exist_ok=True)
    shutil.copy2(source/'rl_agent_config.json',dest/'rl_agent_config.json')
    print(f'Converted {len(weights)} tensors to {dest} ({args.dtype}). Run scripts/verify_mlx.py to measure parity.')

if __name__=='__main__': main()
