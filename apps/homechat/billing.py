"""Amounts are integer micro-USD. 10,000 micro-USD = 1 point."""
import asyncio,csv,io,subprocess,time,shutil,hashlib
from decimal import Decimal
from datetime import datetime

CREDIT=5_000_000
def install(db):
    db.executescript("""
    CREATE TABLE IF NOT EXISTS wallets(uid INTEGER PRIMARY KEY REFERENCES users(id),grant_micro INTEGER NOT NULL);
    INSERT OR IGNORE INTO wallets SELECT id,5000000 FROM users;
    CREATE TRIGGER IF NOT EXISTS grant_new AFTER INSERT ON users BEGIN
      INSERT INTO wallets VALUES(new.id,5000000);
    END;
    CREATE TABLE IF NOT EXISTS bills(id INTEGER PRIMARY KEY,uid INTEGER NOT NULL REFERENCES users(id),
      model TEXT,ts REAL,resp TEXT UNIQUE,amount INTEGER CHECK(amount>=0),marker TEXT);
    CREATE INDEX IF NOT EXISTS bill_owner ON bills(uid);
    """)
def wallet(db,uid):
    grant,spent,pending=db.execute("""SELECT grant_micro,coalesce(sum(amount),0), count(bills.id)-count(amount)
        FROM wallets LEFT JOIN bills USING(uid) WHERE uid=? GROUP BY wallets.uid""",(uid,)).fetchone()
    return dict(balance=max(0,grant-spent)/10000,spent=spent/10000,grant=grant/10000,pending=bool(pending))
def read_usage(since):
    cmd=shutil.which('magpie.com') or shutil.which('magpie')
    hours=max(1,2+int((time.time()-since)/3600))
    raw=subprocess.check_output([cmd,'usage','--csv','--last',str(hours)+'h'],timeout=15,
        creationflags=getattr(subprocess,'CREATE_NO_WINDOW',0),stderr=subprocess.DEVNULL)
    return list(csv.DictReader(io.StringIO(raw.decode('utf-8-sig'))))
def hashed(x):return hashlib.sha256(x.encode()).hexdigest()
def match(bill,rows):
    hits=[]
    for r in rows:
        if not r.get('cost_usd'):continue
        model=bill['model'].split('/')[-1]
        if model not in (r.get('model'),r.get('served_model'),r.get('sent_model')):continue
        rid=r.get('response_id') or ''
        exact=bool(rid and bill['resp'] and hashed(rid)==bill['resp'])
        tag=bool(bill['marker'] and (r.get('agent')==bill['marker'] or r.get('session')==bill['marker']))
        if not (exact or tag):continue
        if datetime.fromisoformat(r['time']).timestamp()<bill['ts']-5:continue
        cost=Decimal(r['cost_usd'])
        if not cost.is_finite() or cost<0:continue
        hits.append((int((cost*1000000).to_integral_value()),hashed(rid) if rid else None))
    return hits[0] if len(hits)==1 else None

tasks={}
def schedule(db,bid):
    if bid not in tasks:
        tasks[bid]=asyncio.create_task(reconcile(db,bid))
        tasks[bid].add_done_callback(lambda _:tasks.pop(bid,None))
    return tasks[bid]
async def reconcile(db,bid):
    for delay in (.25,1,3,10,30,90):
        await asyncio.sleep(delay)
        try:
            b=db.execute('SELECT * FROM bills WHERE id=? AND amount IS NULL',(bid,)).fetchone()
            if not b:return
            result=match(b,await asyncio.to_thread(read_usage,b['ts']))
            if result:
                cost,rid=result
                db.execute('UPDATE bills SET amount=?,resp=coalesce(resp,?) WHERE id=? AND amount IS NULL',(cost,rid,bid))
                return
        except Exception:continue
