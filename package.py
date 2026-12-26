"""Reproduce the approved 9.0.6 override. Does not select new missions or publish."""
import argparse
import hashlib
from pathlib import Path
import re
import struct
from urllib.request import urlopen

ROOT = Path(__file__).resolve().parent
SRC = ROOT / 'src'
OUT = ROOT / 'release'
META = ROOT / 'workshop'
NAME = 'quest_battles_choose_your_lord'
PIN = 'ca81f8b34baa6d0ae277197497ec29162ac58b41'
URL = f'https://raw.githubusercontent.com/Shazbot/WH3-Dump/{PIN}/db/missions_tables/data__.tsv'
SHA = '0aef8420c093ebb568eef5f7b6a472e49e74f23b2cf197c592a8e603e1678451'
MODULES = ['keys', 'model', 'panels', 'log', 'localization', 'events']

def source():
    return ('\n\n'.join((SRC / (n+'.lua')).read_text(encoding='utf-8').rstrip()
                       for n in MODULES)+'\n').encode()

def targets():
    text = (SRC/'keys.lua').read_text(encoding='utf-8')
    keys = re.findall(r'^    \["(\w+)"\]=true,', text, re.M)
    if len(keys) != 303 or len(set(keys)) != 303:
        raise ValueError('Review the mission list before packaging')
    return set(keys)

def read_table(path):
    if path:
        raw = path.read_bytes()
    else:
        with urlopen(URL,timeout=60) as response:
            raw = response.read()
    if hashlib.sha256(raw).hexdigest()!=SHA:
        raise ValueError('Expected the unmodified WH3 9.0.6 dump at '+PIN)
    return [s.split('\t') for s in raw.decode('utf-8').splitlines()[2:]]

def override(rows, keys):
    guid = 'd793660e-4104-4128-a9af-8ed6cc2a63fd'
    data = bytearray(b'\xfd\xfe\xfc\xff'+struct.pack('<H',36)+guid.encode('utf-16le')+struct.pack('<BI',1,len(keys)))
    todo=keys.copy()
    for original in rows:
        if original[0] not in keys:
            continue
        row=original.copy()
        todo.remove(row[0])
        if len(row)!=19 or row[1]!='FIGHT_SET_PIECE_BATTLE' or not row[15]:
            raise ValueError(row[0])
        row[15]=''
        for kind, v in zip('ssssssbbooiibbfobsb',row):
            if kind=='b':
                data.append(['false','true'].index(v))
            elif kind=='i':
                data.extend(struct.pack('<i',int(v)))
            elif kind=='f':
                data.extend(struct.pack('<f',float(v)))
            else:
                if kind=='o':
                    data.append(bool(v))
                    if not v:
                        continue
                b=v.replace('\\n','\n').replace('\\t','\t').encode()
                data.extend(struct.pack('<H',len(b))+b)
    if todo:
        raise ValueError('Missing missions '+str(todo))
    return bytes(data)

def make_pack(db):
    parts = {r'db\missions_tables\!qbcyl_base': db,
             'script\\campaign\\mod\\'+NAME+'.lua': source()}
    index=b''.join(struct.pack('<IB',len(v),0)+k.encode()+b'\0' for k,v in parts.items())
    return struct.pack('<4s6I',b'PFH5',3,0,0,len(parts),len(index),0)+index+b''.join(parts.values())

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--table',type=Path,help='Local copy of pinned data__.tsv')
    rows=read_table(parser.parse_args().table)
    out = {NAME+'.pack': make_pack(override(rows, targets())),
           NAME+'.png': (META/'preview.png').read_bytes()}
    out['SHA256SUMS.txt']=''.join(hashlib.sha256(v).hexdigest()+'  '+k+'\r\n'
                                  for k,v in out.items()).encode()
    OUT.mkdir(exist_ok=True)
    for k,v in out.items():
        (OUT/k).write_bytes(v)
    print(out['SHA256SUMS.txt'].decode(),end='')

if __name__=='__main__':
    main()
