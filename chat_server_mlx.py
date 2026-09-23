#!/usr/bin/env python3
"""Loopback-only native app service. One inference at a time on a resident MLX model."""
import argparse
import json
import time
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path

PRESETS=json.loads((Path(__file__).parent/'presets.json').read_text())

class Handler(BaseHTTPRequestHandler):
    def reply(self,status,data):
        body=json.dumps(data,ensure_ascii=False).encode()
        self.send_response(status)
        self.send_header('Content-Type','application/json; charset=utf-8')
        self.send_header('Content-Length',str(len(body)))
        self.end_headers(); self.wfile.write(body)
    def do_GET(self):
        if self.path in ('/api/status','/health'):
            import mlx.core as mx
            self.reply(200,{'status':'online','device':'MLX Metal','resident':True,'model':self.server.checkpoint,'active_memory_mb':round(mx.get_active_memory()/1e6,1),'peak_memory_mb':round(mx.get_peak_memory()/1e6,1)})
        elif self.path=='/api/presets': self.reply(200,PRESETS)
        else: self.reply(404,{'error':'Not found'})
    def do_POST(self):
        # A native client has no browser Origin. Reject cross-site browser requests.
        if self.headers.get('Origin'): return self.reply(403,{'error':'Browser origins are not accepted'})
        if self.path in ('/api/schema/generate','/v1/schema/generate'):
            try:
                length=int(self.headers.get('Content-Length','0'))
                if length<=0 or length>1024*1024: raise ValueError('Request must be between 1 byte and 1 MB')
                data=json.loads(self.rfile.read(length))
                prompt=data.get('prompt','').strip()
                if not prompt: raise ValueError('Prompt cannot be empty')
                from mlx_engine.schema_generator import generate_schema
                res=generate_schema(prompt,use_llm=True)
                return self.reply(200,{'status':'success',**res})
            except Exception as e:
                return self.reply(400,{'error':str(e)})
        if self.path not in ('/api/predict','/v1/systemone'): return self.reply(404,{'error':'Not found'})
        try:
            length=int(self.headers.get('Content-Length','0'))
            if length<=0 or length>1024*1024: raise ValueError('Request must be between 1 byte and 1 MB')
            data=json.loads(self.rfile.read(length))
            if not isinstance(data,dict): raise ValueError('Request must be an object')
            state=data.get('state')
            if state is None: state={'body':data.get('message','')}
            questions=data.get('questions')
            if questions is None:
                preset=data.get('preset','demo_triage')
                if preset not in PRESETS: raise ValueError('Unknown preset')
                questions=PRESETS[preset]['questions']
            start=time.perf_counter()
            result=self.server.agent.predict(state,questions)
            latency_ms=round((time.perf_counter()-start)*1000,2)
            import mlx.core as mx
            result.update(status='success',latency_ms=latency_ms,
                          active_memory_mb=round(mx.get_active_memory()/1e6,1),
                          peak_memory_mb=round(mx.get_peak_memory()/1e6,1))
            self.reply(200,result)
        except (ValueError,KeyError,TypeError) as e: self.reply(400,{'error':str(e)})
        except Exception as e:
            import traceback
            traceback.print_exc()
            self.reply(500,{'error':str(e)})
    def log_message(self,*args): pass

def main():
    p=argparse.ArgumentParser(); p.add_argument('--port',type=int,default=7861); p.add_argument('--checkpoint',default='multilingual'); args=p.parse_args()
    from mlx_engine import load
    agent=load(args.checkpoint)
    # Warm up before announcing readiness.
    agent.predict({'body':'Hello'},PRESETS['demo_triage']['questions'])
    server=HTTPServer(('127.0.0.1',args.port),Handler)
    server.agent=agent; server.checkpoint=args.checkpoint
    print(f'Laya MLX ready at http://127.0.0.1:{args.port}',flush=True)
    try: server.serve_forever()
    except KeyboardInterrupt: pass
    finally: server.server_close()

if __name__=='__main__': main()
