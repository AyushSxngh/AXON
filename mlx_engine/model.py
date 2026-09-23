import mlx.core as mx
import mlx.nn as nn
from .modernbert import ModernBert

class HeadAttention(nn.Module):
    def __init__(self,d):
        super().__init__()
        self.in_proj=nn.Linear(d,3*d)
        self.out_proj=nn.Linear(d,d)
        self.heads=max(1,d//64)
    def __call__(self,x,mask):
        b,l,d=x.shape
        q,k,v=[a.reshape(b,l,self.heads,d//self.heads).transpose(0,2,1,3) for a in mx.split(self.in_proj(x),3,axis=-1)]
        y=mx.fast.scaled_dot_product_attention(q,k,v,scale=(d//self.heads)**-0.5,mask=mask[:,None,None,:])
        return self.out_proj(y.transpose(0,2,1,3).reshape(b,l,d))

class HeadLayer(nn.Module):
    def __init__(self,d):
        super().__init__()
        self.self_attn=HeadAttention(d)
        self.norm1=nn.LayerNorm(d)
        self.norm2=nn.LayerNorm(d)
        self.linear1=nn.Linear(d,4*d)
        self.linear2=nn.Linear(4*d,d)
    def __call__(self,x,mask):
        x=x+self.self_attn(self.norm1(x),mask)
        return x+self.linear2(nn.relu(self.linear1(self.norm2(x))))

class Head(nn.Module):
    def __init__(self,d,n):
        super().__init__()
        self.layers=[HeadLayer(d) for _ in range(n)]
    def __call__(self,x,mask):
        for layer in self.layers: x=layer(x,mask)
        return x

class DecisionModel(nn.Module):
    def __init__(self,c,cfg):
        super().__init__()
        d=c['hidden_size']
        self.encoder=ModernBert(c)
        self.type_emb=nn.Embedding(3,d)
        self.head=Head(d,cfg['head_layers'])
        self.scorer=nn.Sequential(nn.LayerNorm(d),nn.Linear(d,d),nn.GELU(),nn.Linear(d,1))
        self.act_head=nn.Sequential(nn.Linear(d+4,256),nn.GELU(),nn.Linear(256,len(cfg['act_costs'])+1))
    def __call__(self,input_ids,attention_mask,marker_pos,marker_mask,qtype):
        h=self.head(self.encoder(input_ids,attention_mask)+self.type_emb(qtype)[:,None,:],attention_mask)
        m=mx.take_along_axis(h,marker_pos[:,:,None],axis=1)
        logits=mx.where(marker_mask,self.scorer(m).squeeze(-1).astype(mx.float32),-1e4)
        p=mx.softmax(logits,axis=-1)
        k=mx.maximum(marker_mask.sum(-1),2).astype(mx.float32)
        ent=-(p*mx.log(mx.maximum(p,1e-9))).sum(-1)/mx.log(k)
        if p.shape[-1] >= 2:
            top=mx.sort(p,axis=-1)[:,-2:]
            top1=top[:,-1]
            gap=top[:,-1]-top[:,-2]
        else:
            top1=p[:,-1]
            gap=top1
        feats=mx.stack([top1,gap,ent,k/255.0],axis=-1)
        return logits,self.act_head(mx.concatenate([h[:,0],feats],axis=-1))

def mapped_weights(weights):
    for key,value in weights.items():
        if key=='temperature': continue
        key=key.replace('.in_proj_weight','.in_proj.weight').replace('.in_proj_bias','.in_proj.bias')
        if key.startswith(('scorer.','act_head.')):
            a,b=key.split('.',1); key=a+'.layers.'+b
        yield key,value
