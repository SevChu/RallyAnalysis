"""No external network, key, or media. Verify actual HTTP bodies captured locally."""
from http.server import HTTPServer, BaseHTTPRequestHandler
from threading import Thread
from email.parser import BytesParser
from email.policy import default
from pathlib import Path
import json
import subprocess

class Handler(BaseHTTPRequestHandler):
    def answer(self, payload):
        encoded = json.dumps(payload).encode()
        self.send_response(200)
        self.send_header('Content-Type','application/json')
        self.send_header('Content-Length',str(len(encoded)))
        self.end_headers()
        self.wfile.write(encoded)

    def do_POST(self):
        data = self.rfile.read(int(self.headers['Content-Length']))
        assert self.headers.get('Authorization') == 'Bearer local-placeholder'
        if self.path == '/v1/files':
            body = BytesParser(policy=default).parsebytes(b'Content-Type: '+self.headers['Content-Type'].encode()+b'\r\n\r\n'+data)
            fields = {part.get_param('name',header='content-disposition'):part.get_payload(decode=True) for part in body.iter_parts()}
            assert fields == {'file':b'test-data','purpose':b'user_data','expires_after[seconds]':b'3600','expires_after[anchor]':b'created_at'}
            self.answer({'id':'file-local'})
        else:
            assert self.path=='/v1/responses'
            params=json.loads(data)
            assert params['tools']==[{'type':'video_read','execution':'server'}]
            assert params['input'][0]['content'][0]['file_id']=='file-local'
            assert params['text']['format']['strict']
            def check(obj):
                if obj.get('type')=='object':
                    assert obj['additionalProperties'] is False
                    assert sorted(obj['properties'])==sorted(obj['required'])
                    for child in obj['properties'].values(): check(child)
                if obj.get('type')=='array': check(obj['items'])
                for child in obj.get('anyOf',[]): check(child)
            schema=params['text']['format']['schema']
            check(schema)
            fields=schema['properties']
            assert set(fields)=={'playerA','playerB','lineups','shots','note'}
            assignment=fields['lineups']['items']['properties']
            assert set(assignment)=={'rally','near'}
            assert assignment['near']['anyOf']==[{'type':'string','enum':['A','B']},{'type':'null'}]
            assert fields['shots']['items']['properties']['side']['enum']==['near','far']
            reply=json.dumps({'playerA':None,'playerB':None,'lineups':[],'note':'ok','shots':[]})
            assert params['stream'] is True and self.headers['Accept']=='text/event-stream'
            payload={'status':'completed','output':[
                {'type':'reasoning','summary':[]},
                {'type':'video_read_call','status':'completed','call_id':'abc'},
                {'type':'video_read_call_output','status':'completed','call_id':'abc','output':{'frames':[{'timestamp_seconds':0}]}},
                {'type':'message','content':[{'type':'output_text' ,'text':reply}]}]}
            self.send_response(200)
            self.send_header('Content-Type','text/event-stream')
            self.end_headers()
            self.wfile.write(b'event: response.created\ndata: {}\n\n')
            self.wfile.flush()
            event = json.dumps({'type':'response.completed','response':payload}).encode()
            self.wfile.write(b'event: response.completed\ndata: '+event+b'\n\n')

    def do_DELETE(self):
        assert self.path=='/v1/files/file-local'
        self.answer({'deleted':True})

with HTTPServer(('127.0.0.1',0), Handler) as server:
    Thread(target=server.serve_forever,daemon=True).start()
    subprocess.run([str(Path(__file__).resolve().parents[1]/'.build'/'loopback'),str(server.server_port)],check=True,timeout=15)
    server.shutdown()
