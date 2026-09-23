"""Local MLX inference. PyTorch is not imported by this package."""
import json
import os
import time
import warnings
# Preserve reference numerics on GPUs where MLX defaults to reduced precision.
os.environ.setdefault("MLX_ENABLE_TF32", "0")
from pathlib import Path
import numpy as np
import mlx.core as mx
from tokenizers import Tokenizer
from .rendering import QTYPES, build_sequence, render_options, confidence_from_probs, temp_bucket, clamp_temperature
from .model import DecisionModel, mapped_weights

ROOT=Path(__file__).resolve().parents[1]

def checkpoint_path(name):
    path=Path(name).expanduser()
    if not path.is_dir(): path=ROOT/('' if name=='english' else name)
    if (path/'model.safetensors').exists() and (path/'model.safetensors').stat().st_size>1024: return path
    if (path/'model.mlx.safetensors').exists(): return path
    if name in ('multilingual','english','typed-decisions'):
        from huggingface_hub import snapshot_download
        snapshot=Path(snapshot_download('convaiinnovations/laya',local_files_only=True,allow_patterns=[('' if name=='english' else name+'/')+suffix for suffix in ('model.safetensors','rl_agent_config.json','encoder/config.json','tokenizer/*')]))
        cached=snapshot/('' if name=='english' else name)
        if (cached/'model.safetensors').exists(): return cached
    raise FileNotFoundError(f'No real checkpoint at {path}. Git LFS pointer files are not model weights. Download the checkpoint first.')

class TokenizerAdapter:
    def __init__(self,path):
        self.raw=Tokenizer.from_file(str(path/'tokenizer.json'))
        config=json.loads((path/'tokenizer_config.json').read_text())
        for name in ('mask','cls','sep','pad'):
            value=config[name+'_token']; value=value['content'] if isinstance(value,dict) else value
            setattr(self,name+'_token',value)
            setattr(self,name+'_token_id',self.raw.token_to_id(value))
    def __call__(self,text,add_special_tokens=False):
        return {'input_ids':self.raw.encode(text,add_special_tokens=add_special_tokens).ids}

def internal(q):
    if not isinstance(q,dict) or q.get('type') not in QTYPES: raise ValueError('Question type must be choice, score or noul')
    crit=q.get('criteria'); kind=q['type']
    if kind=='choice' and isinstance(crit,list): crit=dict.fromkeys(crit)
    if kind=='choice' and (not isinstance(crit,dict) or len(crit)<2): raise ValueError('Choice requires at least two criteria')
    if kind=='score' and (not isinstance(crit,list) or len(crit)<2): raise ValueError('Score requires at least two ordered criteria')
    if kind=='noul' and crit is not None and not isinstance(crit,dict): raise ValueError('Noul criteria must be an object')
    ins=q.get('instructions','')
    return {'t':kind,'ins':ins if isinstance(ins,str) else json.dumps(ins),'crit':crit}

class MLXAgent:
    device='mlx:metal'
    def __init__(self,path):
        self.path=path
        self.cfg=json.loads((path/'rl_agent_config.json').read_text())
        self.configure_temperatures()
        config=json.loads((path/'encoder/config.json').read_text())
        self.model=DecisionModel(config,self.cfg)
        weights=path/'model.mlx.safetensors'
        if weights.exists(): self.model.load_weights(str(weights),strict=True)
        else: self.model.load_weights([(k,v.astype(mx.float32)) for k,v in mapped_weights(mx.load(str(path/'model.safetensors')))],strict=True)
        self.model.eval()
        mx.eval(self.model.parameters())
        self.tok=TokenizerAdapter(path/'tokenizer')
    def configure_temperatures(self):
        """Retain raw calibration values and apply the published Laya inference policy."""
        self.temperature_raw=self.cfg.get('temperature',[1.0,1.0,1.0])
        self.temperature_by_options_raw=self.cfg.get('temperature_by_options',{})
        if not isinstance(self.temperature_raw,list) or len(self.temperature_raw)!=3:
            raise ValueError('temperature must contain three entries: choice, score, noul')
        if not isinstance(self.temperature_by_options_raw,dict):
            raise ValueError('temperature_by_options must be an object')
        self.temperature=[clamp_temperature(t) for t in self.temperature_raw]
        self.temperature_by_options={k:clamp_temperature(v) for k,v in self.temperature_by_options_raw.items()}
        entries=[(f'temperature[{i}]',v,self.temperature[i]) for i,v in enumerate(self.temperature_raw)]
        entries += [(k,v,self.temperature_by_options[k]) for k,v in self.temperature_by_options_raw.items()]
        adjusted=[]
        for key,raw,applied in entries:
            try:
                if float(raw)==applied: continue
            except (TypeError,ValueError):
                pass
            adjusted.append(f'{key}={raw!r} -> {applied:g}')
        if adjusted:
            warnings.warn('Laya adjusted checkpoint temperatures: '+', '.join(adjusted)+
                          '. Confidence for affected entries is not established as calibrated.',RuntimeWarning,stacklevel=2)
    def batch(self,state,questions):
        if not isinstance(questions,dict) or not questions or len(questions)>32: raise ValueError('Provide between 1 and 32 questions')
        qs=[internal(q) for q in questions.values()]
        items=[build_sequence(self.tok,state,q,self.cfg['max_len'],self.cfg['head_max_len']) for q in qs]
        for q,(seq,markers) in zip(qs,items):
            if len(markers)!=len(render_options(q)): raise ValueError('Options exceed model token budget')
        n=len(items); l=max(len(s) for s,m in items); k=max(len(m) for s,m in items)
        ids=np.full((n,l),self.tok.pad_token_id,np.int32); mask=np.zeros((n,l),bool)
        pos=np.zeros((n,k),np.int32); valid=np.zeros((n,k),bool)
        for i,(seq,markers) in enumerate(items):
            ids[i,:len(seq)]=seq; mask[i,:len(seq)]=True
            pos[i,:len(markers)]=markers; valid[i,:len(markers)]=True
        return qs,items,dict(input_ids=mx.array(ids),attention_mask=mx.array(mask),marker_pos=mx.array(pos),marker_mask=mx.array(valid),qtype=mx.array([QTYPES[q['t']] for q in qs]))
    def predict(self,state,questions):
        t0 = time.perf_counter()
        qs,items,b=self.batch(state,questions)
        t_batch = time.perf_counter()
        logits,acts=self.model(**b); acts=mx.softmax(acts.astype(mx.float32),axis=-1)
        mx.eval(logits,acts)
        t_eval = time.perf_counter()
        logits=np.array(logits); acts=np.array(acts); answers={}
        for i,(qid,q) in enumerate(zip(questions,qs)):
            k=len(items[i][1]); qt=QTYPES[q['t']]
            temp=self.temperature_by_options.get(temp_bucket(qt,k),self.temperature[qt])
            z=logits[i,:k]/temp; p=np.exp(z-z.max()); p/=p.sum()
            ext={'act_probability':round(float(acts[i,0]),4)}
            answer={'type':q['t'],'rl_agent':ext,'action':ext}
            if q['t']=='noul':
                answer['noul']=round(float(p[1]),4)
                answer['confidence']=round(max(float(p[1]),1.0-float(p[1])),4)
            else:
                keys=list(q['crit']) if q['t']=='choice' else [str(j) for j in range(k)]
                answer.update(probabilities={key:round(float(v),4) for key,v in zip(keys,p)},confidence=round(confidence_from_probs(p,k),4))
                if q['t']=='choice': answer['choice']=keys[int(p.argmax())]
                else: answer.update(score=round(float((np.arange(k)*p).sum()),4),legend=dict(zip(keys,q['crit'])))
            answers[qid]=answer
        t_done = time.perf_counter()
        return {'model':'laya-mlx','answers':answers,'usage':{'input_tokens':sum(len(s) for s,m in items),'output_tokens':0},
                'timings':{'tokenize_ms':round((t_batch-t0)*1000,2),'forward_ms':round((t_eval-t_batch)*1000,2),'postprocess_ms':round((t_done-t_eval)*1000,2)}}
    system_one=predict

def load(checkpoint='multilingual'): return MLXAgent(checkpoint_path(checkpoint))

def predict(state,questions,checkpoint='multilingual'): return load(checkpoint).predict(state,questions)

from .schema_generator import generate_schema

