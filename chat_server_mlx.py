#!/usr/bin/env python3
"""Loopback-only native app service. Priority-scheduled inference on resident MLX models."""
import argparse
import hmac
import json
import os
import select
import socket
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

PRESETS=json.loads((Path(__file__).parent/'presets.json').read_text())

class Handler(BaseHTTPRequestHandler):
    def compute(self, function, priority=0):
        worker = getattr(self.server, 'gpu', None)
        return worker.run(function, priority=priority) if worker else function()

    def read_object(self):
        length = int(self.headers.get('Content-Length', '0'))
        if length <= 0 or length > 1024 * 1024:
            raise ValueError('Request must be between 1 byte and 1 MB')
        data = json.loads(self.rfile.read(length))
        if not isinstance(data, dict):
            raise ValueError('Request must be a JSON object')
        return data

    def client_disconnected(self):
        if getattr(self.server, 'stopping', False):
            return True
        try:
            if select.select([self.connection], [], [], 0)[0]:
                return self.connection.recv(1, socket.MSG_PEEK | socket.MSG_DONTWAIT) == b''
        except (OSError, ValueError):
            return True
        return False

    def draft_reply(self):
        from mlx_engine.reply_generator import ModelUnavailable, DraftBusy, DraftCancelled
        start = time.perf_counter()
        try:
            data = self.read_object()
            draft = self.server.replies.draft(data.get('message'), data.get('answers'),
                                              data.get('tone', 'professional'),
                                              cancelled=self.client_disconnected)
            self.reply(200, {'status': 'success', 'draft': draft,
                             'latency_ms': round((time.perf_counter() - start) * 1000, 2)})
        except ModelUnavailable as error:
            self.reply(503, {'status': 'error', 'error': str(error)})
        except DraftBusy as error:
            self.reply(429, {'status': 'error', 'error': str(error)})
        except TimeoutError as error:
            self.reply(504, {'status': 'error', 'error': str(error)})
        except DraftCancelled:
            return  # The client disconnected or the server is shutting down.
        except (ValueError, TypeError) as error:
            self.reply(400, {'status': 'error', 'error': str(error)})
        except Exception:
            import traceback
            traceback.print_exc()
            self.reply(500, {'status': 'error', 'error': 'Draft generation failed. Please try again.'})

    def validate_request(self):
        host = self.headers.get('Host')
        if host is not None:
            host_name = host.split(':')[0].strip().lower()
            if host_name not in ('127.0.0.1', 'localhost'):
                self.reply(400, {'status': 'error', 'error': 'Invalid Host header: requests must target loopback'})
                return False
        if self.headers.get('Origin'):
            self.reply(403, {'status': 'error', 'error': 'Browser origins are not accepted'})
            return False
        auth_token = getattr(self.server, 'auth_token', None) or os.environ.get('AXON_AUTH_TOKEN') or os.environ.get('LAYA_AUTH_TOKEN')
        if auth_token and self.path not in ('/health', '/api/status'):
            client_token = self.headers.get('X-Axon-Token') or self.headers.get('X-Laya-Token', '')
            if not hmac.compare_digest(client_token, auth_token):
                self.reply(401, {'status': 'error', 'error': 'Unauthorized: invalid or missing X-Axon-Token'})
                return False
        return True

    def reply(self,status,data):
        body=json.dumps(data,ensure_ascii=False).encode()
        self.send_response(status)
        self.send_header('Content-Type','application/json; charset=utf-8')
        self.send_header('Content-Length',str(len(body)))
        self.end_headers()
        try: self.wfile.write(body)
        except (BrokenPipeError, ConnectionResetError): pass
    def do_GET(self):
        if not self.validate_request(): return
        if self.path in ('/api/status','/health'):
            import mlx.core as mx
            from mlx_engine.schema_generator import get_loaded_llm
            from mlx_engine.reply_generator import MODEL_ID
            loaded = get_loaded_llm(MODEL_ID) is not None
            self.reply(200,self.compute(lambda: {'status':'online','device':'MLX Metal','resident':True,'model':self.server.checkpoint,'reply_model_loaded':loaded,'active_memory_mb':round(mx.get_active_memory()/1e6,1),'peak_memory_mb':round(mx.get_peak_memory()/1e6,1)}))
        elif self.path=='/api/presets': self.reply(200,PRESETS)
        else: self.reply(404,{'error':'Not found'})
    def do_POST(self):
        if not self.validate_request(): return
        if self.path == '/api/reply/draft': return self.draft_reply()
        if self.path in ('/api/schema/generate','/v1/schema/generate'):
            try:
                length=int(self.headers.get('Content-Length','0'))
                if length<=0 or length>1024*1024: raise ValueError('Request must be between 1 byte and 1 MB')
                data=json.loads(self.rfile.read(length))
                prompt=data.get('prompt','').strip()
                if not prompt: raise ValueError('Prompt cannot be empty')
                from mlx_engine.schema_generator import generate_schema
                res=generate_schema(prompt, use_llm=True, worker=self.server.gpu)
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
            def predict_with_memory():
                t_exec_start = time.perf_counter()
                queue_wait_ms = round((t_exec_start - start) * 1000, 2)
                result = self.server.agent.predict(state,questions)
                import mlx.core as mx
                t_mem_start = time.perf_counter()
                active_mb = round(mx.get_active_memory()/1e6,1)
                peak_mb = round(mx.get_peak_memory()/1e6,1)
                mem_query_ms = round((time.perf_counter() - t_mem_start) * 1000, 2)
                result.update(active_memory_mb=active_mb, peak_memory_mb=peak_mb)
                result.setdefault('timings', {})
                result['timings'].update(queue_wait_ms=queue_wait_ms, memory_query_ms=mem_query_ms)
                return result
            result=self.compute(predict_with_memory)
            total_ms = round((time.perf_counter()-start)*1000,2)
            result.update(status='success',latency_ms=total_ms)
            if 'timings' in result: result['timings']['total_ms'] = total_ms
            self.reply(200,result)
        except (ValueError,KeyError,TypeError) as e: self.reply(400,{'error':str(e)})
        except Exception as e:
            import traceback
            traceback.print_exc()
            self.reply(500,{'error':str(e)})
    def log_message(self,*args): pass

def start_parent_watcher():
    """Exit if parent process terminates (preventing orphan background processes)."""
    initial_ppid = os.getppid()
    if initial_ppid <= 1:
        return
    def watch():
        while True:
            time.sleep(0.5)
            current_ppid = os.getppid()
            if current_ppid != initial_ppid or current_ppid <= 1:
                os._exit(0)
    threading.Thread(target=watch, daemon=True).start()


class AxonServer(ThreadingHTTPServer):
    daemon_threads = True

    def __init__(self, address, checkpoint='multilingual', agent=None, auth_token=None):
        from mlx_engine import load
        from mlx_engine.gpu_worker import GPUWorker
        from mlx_engine.reply_generator import ReplyGenerator
        super().__init__(address, Handler)
        self.auth_token = auth_token or os.environ.get('AXON_AUTH_TOKEN') or os.environ.get('LAYA_AUTH_TOKEN')
        self.stopping = False
        self.checkpoint = checkpoint
        self.gpu = GPUWorker()
        try:
            self.agent = agent if agent is not None else self.gpu.run(lambda: load(checkpoint))
            self.gpu.run(lambda: self.agent.predict({'body': 'Hello'}, PRESETS['demo_triage']['questions']))
            self.replies = ReplyGenerator(self.gpu)
        except BaseException:
            self.server_close()
            raise

    def server_close(self):
        self.stopping = True
        super().server_close()
        if hasattr(self, 'gpu'):
            self.gpu.close()


LayaServer = AxonServer


def main():
    p=argparse.ArgumentParser()
    p.add_argument('--port',type=int,default=7861)
    p.add_argument('--checkpoint',default='multilingual')
    p.add_argument('--watch-parent',action='store_true',help='Exit when parent process dies')
    args=p.parse_args()
    if args.watch_parent or os.environ.get('AXON_WATCH_PARENT') or os.environ.get('LAYA_WATCH_PARENT') or os.environ.get('AXON_AUTH_TOKEN') or os.environ.get('LAYA_AUTH_TOKEN'):
        start_parent_watcher()
    try:
        server=AxonServer(('127.0.0.1',args.port), checkpoint=args.checkpoint)
    except OSError as e:
        if e.errno == 48:
            sys.stderr.write(f"Error: Port {args.port} is already in use by another process.\n")
            sys.exit(48)
        raise
    print(f'Axon MLX ready at http://127.0.0.1:{args.port}',flush=True)
    try: server.serve_forever()
    except KeyboardInterrupt: pass
    finally: server.server_close()

if __name__=='__main__': main()
