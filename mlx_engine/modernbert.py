"""Inference-only ModernBERT with full/sliding bidirectional attention."""
import mlx.core as mx
import mlx.nn as nn

class Attention(nn.Module):
    def __init__(self, c, i):
        super().__init__()
        d = c['hidden_size']
        self.heads = c['num_attention_heads']
        self.dim = d // self.heads
        kind = c.get('layer_types', [ 'full_attention' if j % c.get('global_attn_every_n_layers',3) == 0 else 'sliding_attention' for j in range(c['num_hidden_layers'])])[i]
        self.local = c.get('local_attention',128)//2 if kind == 'sliding_attention' else None
        theta = c.get('rope_parameters',{}).get(kind,{}).get('rope_theta', c.get('global_rope_theta',160000) if self.local is None else c.get('local_rope_theta',10000))
        self.rope = nn.RoPE(self.dim, traditional=False, base=theta)
        self.Wqkv = nn.Linear(d,3*d,bias=c.get('attention_bias',False))
        self.Wo = nn.Linear(d,d,bias=c.get('attention_bias',False))
    def __call__(self, x, valid):
        b,l,d=x.shape
        q,k,v = [a.squeeze(2).transpose(0,2,1,3) for a in mx.split(self.Wqkv(x).reshape(b,l,3,self.heads,self.dim),3,axis=2)]
        mask=valid[:,None,None,:]
        if self.local is not None:
            pos=mx.arange(l)
            mask=mask & (mx.abs(pos[:,None]-pos[None,:]) <= self.local)[None,None,:,:]
        y=mx.fast.scaled_dot_product_attention(self.rope(q),self.rope(k),v,scale=self.dim**-0.5,mask=mask)
        return self.Wo(y.transpose(0,2,1,3).reshape(b,l,d))

class MLP(nn.Module):
    def __init__(self,c):
        super().__init__()
        self.Wi=nn.Linear(c['hidden_size'],2*c['intermediate_size'],bias=c.get('mlp_bias',False))
        self.Wo=nn.Linear(c['intermediate_size'],c['hidden_size'],bias=c.get('mlp_bias',False))
    def __call__(self,x):
        a,b=mx.split(self.Wi(x),2,axis=-1)
        return self.Wo(nn.gelu(a)*b)

def norm(c):
    return nn.LayerNorm(c['hidden_size'],eps=c.get('norm_eps',1e-5),bias=c.get('norm_bias',False))

class Layer(nn.Module):
    def __init__(self,c,i):
        super().__init__()
        self.attn_norm=norm(c) if i else nn.Identity()
        self.attn=Attention(c,i)
        self.mlp_norm=norm(c)
        self.mlp=MLP(c)
    def __call__(self,x,mask):
        x=x+self.attn(self.attn_norm(x),mask)
        return x+self.mlp(self.mlp_norm(x))

class Embeddings(nn.Module):
    def __init__(self,c):
        super().__init__()
        self.tok_embeddings=nn.Embedding(c['vocab_size'],c['hidden_size'])
        self.norm=norm(c)
    def __call__(self,x): return self.norm(self.tok_embeddings(x))

class ModernBert(nn.Module):
    def __init__(self,c):
        super().__init__()
        self.embeddings=Embeddings(c)
        self.layers=[Layer(c,i) for i in range(c['num_hidden_layers'])]
        self.final_norm=norm(c)
    def __call__(self,ids,mask):
        x=self.embeddings(ids)
        for layer in self.layers: x=layer(x,mask)
        return self.final_norm(x)
