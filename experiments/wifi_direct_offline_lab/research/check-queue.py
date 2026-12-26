"""Host SQLite exercises the statements in Cloud.kt, not Android lifecycle."""
from pathlib import Path
import re
import sqlite3
import tempfile

cloud = Path("Cloud.kt").read_text()
ui = Path("AwareProbe.kt").read_text()
def sql(prefix):
    return next(s for s in re.findall(r'"([^"\n]+)"', cloud) if s.startswith(prefix))

with tempfile.TemporaryDirectory() as root:
    path = root + "/q.db"
    db = sqlite3.connect(path)
    db.execute(sql("CREATE TABLE"))
    insert = sql("INSERT INTO q")
    for g,t in [("old",2),("live",1),("live",2)]:
        db.execute(insert,(g,t,'{"uuid":"fixture","timestamp":"fixed"}'))
    db.commit()
    db.close()
    db = sqlite3.connect(path)
    restore = sql("DELETE FROM q WHERE g IS NOT")
    db.execute(restore,("live",))
    assert db.execute(sql("SELECT count")).fetchone()[0] == 2
    assert db.execute("DELETE FROM q WHERE g=? AND t<?",("live",2)).rowcount == 1
    batch = lambda: db.execute(sql("SELECT rowid"),("live",)).fetchall()
    first = batch()
    assert len(first)==1 and first==batch()
    db.execute("DELETE FROM q WHERE g=? AND rowid<=?",("old",first[0][0]))
    assert first==batch()
    db.execute(restore,(None,))
    assert not batch()
    db.execute("PRAGMA query_only=ON")
    try:
        db.execute(insert,("live",2,"x"))
        raise AssertionError()
    except sqlite3.OperationalError:
        pass
    db.close()

assert '++seq > 5000' in cloud and 'body.length <= 4096' in cloud
assert 'dropped++' in cloud and '86400000' in cloud
for event in ("tick","rx","tx","echo"):
    block = ui.split('cloud.event("'+event+'")',1)[1].split('\n                }',1)[0]
    # Check only cloud property expressions, not adjacent UI rendering.
    for expr in re.findall(r'put\([^\n]+',block):
        expr = expr.split("}")[0]
        assert not any(x in expr for x in ("received.name","names[","received.fix.lat","received.fix.lon","payload","token"))
assert ui.count("gps.requestLocationUpdates")==1
assert 'if (user != null)' in ui.split('gps.requestLocationUpdates')[0].split('fun start(key: String)')[-1]
assert 'if (send && runCatching { cloud.start' in ui
print("SQLite restart, expiry, retry, stale ACK, purge, write failure and source guards OK")
