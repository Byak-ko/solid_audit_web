import csv, subprocess, datetime, json, collections
BASE='/home/maxim/university/masters_work/solid_audit_web/research/iq_sensitivity/data'
BULK=50
projects=list(csv.DictReader(open(f'{BASE}/projects.csv')))
out={}
for p in projects:
    name=p['name']; sha=p['commit_sha']; repo=f'repos/{name}'
    date=subprocess.check_output(['git','-C',repo,'show','-s','--format=%cI',sha],text=True).strip()
    d=datetime.datetime.fromisoformat(date)
    since=(d-datetime.timedelta(days=730)).isoformat()
    log=subprocess.check_output(['git','-C',repo,'log','--no-merges','--no-renames','--format=@@%H %cI','--name-only',f'--since={since}',sha],text=True)
    commits=[]; cur=None
    for line in log.splitlines():
        if line.startswith('@@'):
            h,dt=line[2:].split(' ',1); cur={'date':dt,'files':[]}; commits.append(cur)
        elif line.strip() and cur is not None:
            cur['files'].append(line.strip())
    files=[r['file_path'] for r in csv.DictReader(open(f'{BASE}/files/{name}.csv'))]
    fs=set(files)
    c2=collections.Counter(); c1=collections.Counter(); bulk=0; kept=0
    cut1=(d-datetime.timedelta(days=365))
    for c in commits:
        if len(c['files'])>BULK: bulk+=1; continue
        kept+=1
        cd=datetime.datetime.fromisoformat(c['date'])
        for f in c['files']:
            if f in fs:
                c2[f]+=1
                if cd>=cut1: c1[f]+=1
    out[name]={'date':date,'commits_2y':len(commits),'bulk_excluded':bulk,
               'files':{f:{'churn_2y':c2.get(f,0),'churn_1y':c1.get(f,0)} for f in files}}
    nz2=sum(1 for f in files if c2.get(f,0)>0)
    print(f'{name:16s} {date[:10]} commits2y={len(commits):5d} bulk={bulk:3d} files={len(files):5d} touched2y={nz2:5d} median={sorted(c2.get(f,0) for f in files)[len(files)//2]}', flush=True)
json.dump(out, open('churn.json','w'), indent=1)
