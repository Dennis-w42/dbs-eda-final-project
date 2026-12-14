#!/usr/bin/env python3
"""Build an auditable local demonstration lake; Python 3.10+ and pandas required."""
import argparse
import hashlib
from html.parser import HTMLParser
import json
from pathlib import Path
from tempfile import NamedTemporaryFile, TemporaryDirectory
from uuid import uuid4
import os
import urllib.request
from datetime import datetime, timezone

ROOT = Path(__file__).resolve().parent
CDC = 'https://wwwn.cdc.gov/Nchs/Data/Nhanes/Public/2021/DataFiles/'
NIDDK = 'https://www.niddk.nih.gov/health-information/diabetes/overview/risk-factors-type-2-diabetes'
CDC_TERMS = 'NCHS public-use data agreement: statistical reporting and analysis only; no reidentification or linking to identifiable data. https://www.cdc.gov/nchs/policy/data-user-agreement.html'
NIH_TERMS = 'NIDDK general site copyright policy: acknowledge NIDDK; third-party graphics may have separate rights; no implied endorsement. https://www.niddk.nih.gov/copyright'
SPECS = {
 'BPQ_L': ('Blood pressure and cholesterol interview', ['SEQN','BPQ020','BPQ030','BPQ150','BPQ080','BPQ101D']),
 'DIQ_L': ('Diabetes interview', ['SEQN','DIQ010','DID040','DIQ160','DIQ050','DIQ070']),
 'DEMO_L': ('Demographics and survey design', ['SEQN','RIDSTATR','RIAGENDR','RIDAGEYR','WTINT2YR','WTMEC2YR','SDMVSTRA','SDMVPSU']),
}

class ArticleText(HTMLParser):
    def __init__(self):
        super().__init__(); self.depth=0; self.skip=0; self.parts=[]; self.found=False
    def handle_starttag(self, tag, attrs):
        if tag == 'article' and dict(attrs).get('class') == 'dk-content':
            self.depth=1; self.found=True; return
        if self.depth:
            self.depth += 1
            if tag in {'script','style','noscript','svg'}: self.skip += 1
            if not self.skip and tag in {'p','h1','h2','h3','li','br'}: self.parts.append('\n')
    def handle_startendtag(self, tag, attrs):
        if self.depth and not self.skip and tag=='br': self.parts.append('\n')
    def handle_endtag(self, tag):
        if self.depth:
            if tag in {'script','style','noscript','svg'} and self.skip: self.skip -= 1
            if not self.skip and tag in {'p','h1','h2','h3','li'}: self.parts.append('\n')
            # HTML void elements never have an end tag; avoid depth-based parsing for inner tags.
            if tag=='article': self.depth=0
    def handle_data(self, data):
        if self.depth and not self.skip: self.parts.append(data)
    def text(self):
        if not self.found: raise ValueError('NIDDK article content not found; inspect changed source markup')
        return '\n'.join(' '.join(line.split()) for line in ''.join(self.parts).splitlines() if line.strip())+'\n'

def digest(p): return hashlib.sha256(p.read_bytes()).hexdigest()
def fetch(url, path, kind):
    req = urllib.request.Request(url, headers={'User-Agent': 'Mozilla/5.0 DBS course project (+public research)'})
    with urllib.request.urlopen(req, timeout=90) as response:
        data = response.read()
    if len(data) < 500:
        raise ValueError(f'Suspiciously small response for {url}')
    event = {
        'event_key': str(uuid4()),
        'manifest_asset_key': path.stem + '_' + kind,
        'captured_at': datetime.now(timezone.utc).isoformat(),
        'source_uri': url,
        'relative_path': str(path.relative_to(ROOT)),
        'observed_sha256': hashlib.sha256(data).hexdigest(),
        'byte_size': len(data),
    }
    history = ROOT / 'captures'
    history.mkdir(parents=True, exist_ok=True)
    path.parent.mkdir(parents=True, exist_ok=True)
    # A completed download is an event even if the snapshot subsequently fails to build.
    # Link a fully written journal entry without allowing an earlier event to be overwritten.
    with NamedTemporaryFile(dir=history, mode='w', encoding='utf-8') as staged_event:
        json.dump(event, staged_event, ensure_ascii=False)
        staged_event.write('\n')
        staged_event.flush()
        os.fsync(staged_event.fileno())
        os.link(staged_event.name, history / (event['event_key'] + '.json'))
    with TemporaryDirectory(dir=path.parent) as staging:
        staged_path = Path(staging) / 'download'
        staged_path.write_bytes(data)
        staged_path.replace(path)


def check_manifest():
    manifest=json.loads((ROOT/'manifest.json').read_text())
    for item in manifest['assets']:
        path=ROOT/item['relative_path']
        if not path.is_file() or digest(path)!=item['sha256']: raise ValueError(f'Missing or changed: {path}')
    print(f"OK: {len(manifest['assets'])} files match manifest SHA-256.")


def check_drive_receipt():
    receipt = json.loads((ROOT / 'drive_receipt.json').read_text())
    expected = {
        'lake/raw/nhanes_2021_2023/BPQ_L.XPT',
        'lake/raw/nhanes_2021_2023/DIQ_L.XPT',
        'lake/raw/nhanes_2021_2023/DEMO_L.XPT',
        'lake/raw/niddk/risk_factors_type2.html',
        'lake/manifest.json',
    }
    entries = receipt['files']
    if len(entries) != len(expected) or {item['archive_path'] for item in entries} != expected:
        raise ValueError('Cloud receipt requires the five documented archive paths')
    if len({item['id'] for item in entries}) != len(entries):
        raise ValueError('Cloud file identifiers must be distinct')
    for item in entries:
        path = ROOT.parent / item['archive_path']
        if item['parent_id'] != receipt['folder']['id'] or item['name'] != path.name:
            raise ValueError(f'Inconsistent Drive folder or file name for {path.name}')
        if path.stat().st_size != item['bytes'] or digest(path) != item['download_sha256']:
            raise ValueError(f'File differs from the recorded Drive download: {path.name}')
    print(f'OK: {len(entries)} local files match the sizes and SHA-256 of the recorded Drive downloads.')


def build(refresh):
    import pandas as pd
    previous=(ROOT/'manifest.json')
    if previous.exists() and not refresh:
        raise SystemExit('Snapshot exists; use --verify, or --refresh to download and replace it explicitly.')
    collected=datetime.now(timezone.utc).isoformat(timespec='seconds')
    assets=[]
    def add(path, source_url, label, version, grain, fields, terms, kind, rows=None, parent=None):
        meta={'asset_id':path.stem+'_'+kind, 'title':label, 'kind':kind, 'source_url':source_url,
              'relative_path':str(path.relative_to(ROOT)), 'source_version':version, 'accessed_at_utc':collected,
              'sha256':digest(path), 'size_bytes':path.stat().st_size, 'grain':grain, 'fields':fields,
              'use_constraints':terms}
        if rows is not None: meta['rows']=rows
        if parent: meta['derived_from']=parent
        assets.append(meta)
    for stem,(name,selected) in SPECS.items():
        url=CDC+stem+'.XPT'; docurl=CDC+stem+'.htm'
        raw=ROOT/'raw'/'nhanes_2021_2023'/(stem+'.XPT'); doc=ROOT/'raw'/'nhanes_2021_2023'/(stem+'_codebook.html')
        fetch(url,raw,'structured-original'); fetch(docurl,doc,'documentation')
        df=pd.read_sas(raw,format='xport',encoding='utf-8')
        missing=set(selected)-set(df.columns)
        if missing: raise ValueError(f'{stem} fields missing: {missing}')
        if df['SEQN'].isna().any() or df['SEQN'].duplicated().any(): raise ValueError(f'Invalid {stem} respondent IDs')
        out=ROOT/'curated'/'nhanes_2021_2023'/(stem+'_selected.csv'); out.parent.mkdir(parents=True,exist_ok=True)
        df[selected].to_csv(out,index=False,na_rep='',lineterminator='\n')
        add(raw,url,name,'NHANES Aug 2021-Aug 2023; first published September 2024', 'One record per survey participant in this component',list(df.columns),CDC_TERMS,'structured-original',len(df))
        add(doc,docurl,name+' codebook','First published September 2024', 'One HTML source document', ['question descriptions','value codes','sample and analytic notes'],CDC_TERMS,'documentation')
        add(out,url,name+' selected columns','NHANES Aug 2021-Aug 2023; derived at retrieval', 'One record per survey participant in this component',selected,CDC_TERMS,'structured-derived',len(df),str(raw.relative_to(ROOT)))
    html=ROOT/'raw'/'niddk'/'risk_factors_type2.html'; fetch(NIDDK,html,'unstructured-original')
    parser=ArticleText(); parser.feed(html.read_text(encoding='utf-8',errors='replace'))
    text=parser.text()
    if 'risk factors for type 2 diabetes' not in text.lower() or len(text)<500: raise ValueError('Unexpected NIDDK article extraction')
    output=ROOT/'curated'/'niddk'/'risk_factors_type2.txt'; output.parent.mkdir(parents=True,exist_ok=True); output.write_text(text,encoding='utf-8')
    add(html,NIDDK,'NIDDK Risk Factors for Type 2 Diabetes','Last reviewed July 2022 as shown by source metadata; page snapshot retrieval time below','One public educational web article',['HTML article body','headings','references'],NIH_TERMS,'unstructured-original')
    add(output,NIDDK,'NIDDK Risk Factors for Type 2 Diabetes extracted text','Derived at retrieval from July 2022-reviewed article','One extracted article',['article text','headings','references'],NIH_TERMS,'unstructured-derived',parent=str(html.relative_to(ROOT)))
    previous.write_text(json.dumps({'snapshot_accessed_at_utc':collected,'scope':'Inventory of the local source and derived assets at acquisition. For the separately verified Google Drive subset and verification time, see drive_receipt.json. This inventory contains no clinical estimates.','assets':assets},indent=2)+'\n',encoding='utf-8')
    check_manifest()
    for a in assets: print(a['relative_path'],a.get('rows',''),a['size_bytes'],'bytes')

if __name__=='__main__':
    parser = argparse.ArgumentParser()
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument('--verify', action='store_true', help='Check the local lake manifest')
    modes.add_argument('--verify-cloud', action='store_true', help='Compare the archive to the recorded Drive downloads offline')
    modes.add_argument('--refresh', action='store_true', help='Replace the local source snapshot')
    args = parser.parse_args()
    if args.verify:
        check_manifest()
    elif args.verify_cloud:
        check_drive_receipt()
    else:
        build(args.refresh)
