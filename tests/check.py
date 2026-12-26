"""Read the actual PFH5 and run campaign mocks. Run after package.py."""
from pathlib import Path
import argparse, csv, hashlib, io, struct, subprocess
DB_HASH='c5395d243dda3ca6aa22a7cf7d95f707b83d7a04849b6e0f20959426ee8a7ebd'
ROOT=Path(__file__).resolve().parents[1]
OUT=ROOT/'release'
NAME='quest_battles_choose_your_lord'
with (ROOT/'tests/fixtures.tsv').open(encoding='utf-8') as f:
    rows=list(csv.DictReader(f,delimiter='\t'))

def unpack(path):
    stream=io.BytesIO(path.read_bytes())
    def num(fmt):
        return struct.unpack('<'+fmt,stream.read(struct.calcsize('<'+fmt)))[0]
    assert stream.read(4)==b'PFH5' and [num('I') for _ in range(4)]==[3,0,0,2]
    end=28+num('I')
    assert num('I')==0
    dirs={}
    for _ in range(2):
        n=num('I')
        assert num('B')==0
        name=bytearray()
        while True:
            c=stream.read(1)
            assert c
            if c==b'\0': break
            name+=c
        dirs[name.decode()]=n
    assert stream.tell()==end
    files={k:stream.read(n) for k,n in dirs.items()}
    assert not stream.read() and all(len(files[k])==n for k,n in dirs.items())
    return files

def check():
    files=unpack(OUT/(NAME+'.pack'))
    assert (OUT/(NAME+'.png')).read_bytes()==(ROOT/'workshop/preview.png').read_bytes()
    script=files.pop('script\\campaign\\mod\\'+NAME+'.lua')
    db=files.pop('db\\missions_tables\\!qbcyl_base')
    assert not files
    assert hashlib.sha256(db).hexdigest()==DB_HASH
    assert b'DEV' not in script and b'io.open' not in script and b'qbcyl_trace' not in script
    assert script.count(b':teleport_and_prepare_for_battle(')==1
    assert not any(w in script for w in [b'SimulateLClick',b'CreateComponent',b':trigger_mission',b':treasury_mod'])
    return script.decode()

def strings(keys):
    return '{'+','.join('"'+k+'"' for k in keys)+'}'

def run(lua):
    main=check()
    assert len({r['mission'] for r in rows})==314
    costs='{'+','.join('["'+r['mission']+'"]='+r['cost'] for r in rows)+'}'
    fixture=(ROOT/'tests/campaign.lua').read_text(encoding='utf-8')
    yes=[r['mission'] for r in rows if r['group']=='base']
    no=[r['mission'] for r in rows if r['group']=='excluded']
    assert len(yes)==303 and len(no)==11
    args=','.join(['load_mod',strings(yes),strings(no),costs])
    chunk=('local function load_mod()\n'+main+'\nend\nlocal function run(...)\n'+fixture+
           '\nend\nprint(run('+args+'))\n')
    subprocess.run([lua,'-'],input=chunk.encode(),check=True)

if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('--lua',default='lua')
    run(p.parse_args().lua)
