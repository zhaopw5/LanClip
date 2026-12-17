import sys, time, threading
sys.path.insert(0, 'tests')
import qa_protocol as q
st = q.state_load(); c = q.Client(st['base'], st['token'])
# wait for a quiet clipboard window: latestSeq stable for ~1.8s
cur = q.latest_seq(c)
for _ in range(8):
    time.sleep(0.6); n = q.latest_seq(c)
    if n == cur: break
    cur = n
after = cur
res = {}
def poller():
    t = time.monotonic()
    res['v'] = c.call('GET', f'/api/clips?after={after}&wait=15', timeout=25) + (time.monotonic()-t,)
th = threading.Thread(target=poller); th.start(); time.sleep(0.5)
text = 'QA-PC-WAKE-CLEAN-' + 'k'*10
q.ps_set_text(text); th.join(timeout=18)
v = res.get('v')
ok = v is not None and v[0] == 200 and any(x.get('text') == text and x['source'] == 'pc' for x in v[3]['clips'])
print('pc-wake clean window:', 'PASS' if ok else 'FAIL', 'status', v[0] if v else None, 'elapsed', round(v[4],2) if v else None, 'clips', [(x['seq'], x['source']) for x in v[3]['clips']] if v and v[0]==200 else None)
