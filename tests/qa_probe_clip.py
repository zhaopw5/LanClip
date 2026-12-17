import json, time, sys
from pathlib import Path
sys.path.insert(0, 'tests')
import qa_protocol as q
st = q.state_load(); c = q.Client(st['base'], st['token'])
base = q.latest_seq(c)
print('baseline latest seq', base)
for i in range(6):
    t = f'QA-NATIVE-PROBE-{i}-' + 'n'*8
    q.set_clipboard_text(t)
    time.sleep(0.9)
    s, _, _, b = c.call('GET', f'/api/clips?after={base}&limit=100')
    got = [x for x in b['clips'] if x.get('text') == t]
    print(i, 'captured' if got else 'MISSED', 'seq', got[0]['seq'] if got else '-')
    if got: base = got[0]['seq']
print('--- now via WinForms SetText ---')
for i in range(3):
    t = f'QA-WINFORMS-PROBE-{i}-' + 'w'*8
    q.ps("$t=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String('" + __import__('base64').b64encode(t.encode()).decode() + "')); [System.Windows.Forms.Clipboard]::SetText($t)")
    time.sleep(0.9)
    s, _, _, b = c.call('GET', f'/api/clips?after={base}&limit=100')
    got = [x for x in b['clips'] if x.get('text') == t]
    print(i, 'captured' if got else 'MISSED', 'seq', got[0]['seq'] if got else '-')
    if got: base = got[0]['seq']
