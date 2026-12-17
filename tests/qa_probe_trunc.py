import json, base64, io, sys, urllib.request, urllib.error
from pathlib import Path
st = json.loads(Path('tests/qa_state.json').read_text())
token = st['token']; base = st['base']
sys.path.insert(0, 'tests')
import qa_protocol as q
png = q.make_png(64, 48)
print('full png bytes', len(png))
def post(data, tag):
    body = json.dumps({'kind':'image','mime':'image/png','dataBase64':base64.b64encode(data).decode()}).encode()
    req = urllib.request.Request(base+'/api/clips', data=body, headers={'Content-Type':'application/json','Authorization':'Bearer '+token}, method='POST')
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            b = json.loads(r.read()); return r.status, b['clip']['id'], b['clip']['size']
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read()).get('error'), None
for frac, name in [(0.9,'90%'), (0.75,'75%'), (0.5,'50%'), (0.25,'25%'), (0.1,'10%')]:
    data = png[:int(len(png)*frac)]
    print(name, len(data), post(data, name))
print('no IEND (-12)', len(png)-12, post(png[:-12], 'noIEND'))
print('no IEND (-8)', len(png)-8, post(png[:-8], 'noIEND8'))
print('first 100 bytes', 100, post(png[:100], 'first100'))
print('first 40 bytes', 40, post(png[:40], 'first40'))
