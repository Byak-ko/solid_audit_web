import csv, json, math, random, collections, os, sys
BASE = '/home/maxim/university/masters_work/solid_audit_web/research/iq_sensitivity'
RNG = random.Random(20261026)
RATING_ORDER = {'A': 0, 'B': 1, 'C': 2, 'D': 3, 'F': 4}

def rank(xs):
    idx = sorted(range(len(xs)), key=lambda i: xs[i])
    r = [0.0] * len(xs); i = 0
    while i < len(idx):
        j = i
        while j + 1 < len(idx) and xs[idx[j + 1]] == xs[idx[i]]: j += 1
        avg = (i + j) / 2 + 1
        for k in range(i, j + 1): r[idx[k]] = avg
        i = j + 1
    return r

def pearson(x, y):
    n = len(x); mx = sum(x) / n; my = sum(y) / n
    sxy = sum((a - mx) * (b - my) for a, b in zip(x, y))
    sx = math.sqrt(sum((a - mx) ** 2 for a in x)); sy = math.sqrt(sum((b - my) ** 2 for b in y))
    return sxy / (sx * sy) if sx > 0 and sy > 0 else float('nan')

def spearman(x, y): return pearson(rank(x), rank(y))

def kendall_b(x, y):
    n = len(x); c = d = tx = ty = 0
    for i in range(n):
        for j in range(i + 1, n):
            dx = (x[i] > x[j]) - (x[i] < x[j]); dy = (y[i] > y[j]) - (y[i] < y[j])
            if dx == 0 and dy == 0: continue
            if dx == 0: tx += 1; continue
            if dy == 0: ty += 1; continue
            if dx == dy: c += 1
            else: d += 1
    n0 = c + d
    return (c - d) / math.sqrt((n0 + tx) * (n0 + ty)) if (n0 + tx) and (n0 + ty) else float('nan')

def residuals(y, z):
    n = len(y); mz = sum(z) / n; my = sum(y) / n
    szz = sum((a - mz) ** 2 for a in z)
    b = sum((a - mz) * (c - my) for a, c in zip(z, y)) / szz if szz else 0
    return [c - my - b * (a - mz) for a, c in zip(z, y)]

def partial_spearman(x, y, z):
    rx, ry, rz = rank(x), rank(y), rank(z)
    return pearson(residuals(rx, rz), residuals(ry, rz))

def perm_p(x, y, stat=spearman, n=5000):
    obs = abs(stat(x, y)); yy = list(y); hits = 0
    for _ in range(n):
        RNG.shuffle(yy)
        if abs(stat(x, yy)) >= obs - 1e-12: hits += 1
    return (hits + 1) / (n + 1)

def boot_ci(x, y, stat=spearman, n=2000):
    vals = []; idx = list(range(len(x)))
    for _ in range(n):
        s = [RNG.choice(idx) for _ in idx]
        xs = [x[i] for i in s]; ys = [y[i] for i in s]
        if len(set(xs)) < 2 or len(set(ys)) < 2: continue
        v = stat(xs, ys)
        if not math.isnan(v): vals.append(v)
    vals.sort()
    return vals[int(0.025 * len(vals))], vals[int(0.975 * len(vals)) - 1]

def kappa(a, b):
    n = len(a); tp = sum(1 for p, q in zip(a, b) if p and q); tn = sum(1 for p, q in zip(a, b) if not p and not q)
    fp = sum(1 for p, q in zip(a, b) if p and not q); fn = sum(1 for p, q in zip(a, b) if not p and q)
    po = (tp + tn) / n; pa = ((tp + fp) / n) * ((tp + fn) / n) + ((tn + fn) / n) * ((tn + fp) / n)
    k = (po - pa) / (1 - pa) if pa < 1 else float('nan')
    return dict(tp=tp, fp=fp, fn=fn, tn=tn, precision=tp / (tp + fp) if tp + fp else float('nan'),
                recall=tp / (tp + fn) if tp + fn else float('nan'), agreement=po, kappa=k)

# ---------- load data ----------
projects = list(csv.DictReader(open(f'{BASE}/data/projects.csv')))
names = [p['name'] for p in projects]
variants = collections.defaultdict(dict)
for r in csv.DictReader(open(f'{BASE}/results/variants_projects.csv')):
    variants[r['config']][r['project']] = float(r['iq'])
base = {r['project']: r for r in csv.DictReader(open(f'{BASE}/results/baseline.csv'))}
churn = json.load(open('churn.json'))
files_db = collections.defaultdict(dict)
for r in csv.DictReader(open('files_db.csv')):
    files_db[r['project_name']][r['file_path']] = r

rc_score = {}; rc_files = collections.defaultdict(dict)
for n in names:
    rep = json.load(open(f'rc_out/{n}/report.json'))
    rc_score[n] = rep['score']
    for m in rep['analysed_modules']:
        f = rc_files[n].setdefault(m['path'], dict(cost=0.0, complexity=0.0, duplication=0, methods=0, worst=0, smells=collections.Counter(), modules=0))
        f['cost'] += m['cost'] or 0; f['complexity'] += m['complexity'] or 0; f['duplication'] += m['duplication'] or 0
        f['methods'] += m['methods_count'] or 0; f['modules'] += 1
        f['worst'] = max(f['worst'], RATING_ORDER.get(m['rating'], 0))
        for s in m['smells']: f['smells'][s['type']] += 1

out = {}
# ---------- project level ----------
rc = [rc_score[n] for n in names]
proj = {}
cols = {
    'IQ (B0)': [variants['B0'][n] for n in names],
    'V1 C&K середнє': [variants['V1'][n] for n in names],
    'V2 C&K P90': [variants['V2'][n] for n in names],
    'V3 безпека/розмір': [variants['V3'][n] for n in names],
    'V4 мін-макс': [variants['V4'][n] for n in names],
    'V5 V1+V3': [variants['V5'][n] for n in names],
    'S_SQALE': [float(base[n]['sqale']) for n in names],
    'S_CK': [float(base[n]['ck']) for n in names],
    'S_MI': [float(base[n]['mi']) for n in names],
    'S_Sec': [float(base[n]['security']) for n in names],
    'S_Hal': [float(base[n]['halstead']) for n in names],
    'LOC': [float(base[n]['loc']) for n in names],
}
for k, v in cols.items():
    rho = spearman(v, rc); tau = kendall_b(v, rc); lo, hi = boot_ci(v, rc); p = perm_p(v, rc)
    proj[k] = dict(rho=rho, tau=tau, ci=(lo, hi), p=p)
out['project'] = proj
out['rc_score'] = rc_score

# ---------- file level ----------
rows = []
for n in names:
    for fp, d in files_db[n].items():
        r = rc_files[n].get(fp)
        if r is None: continue
        ch = churn[n]['files'].get(fp, {})
        rows.append(dict(project=n, file=fp, loc=float(d['loc']), wmc=float(d['wmc']), debt=float(d['debt_minutes']),
                         consensus=int(d['consensus_count']), srp=int(d['srp']), viol=int(d['violations_count']),
                         rc_cost=r['cost'], rc_cx=r['complexity'], rc_worst=r['worst'], rc_smells=r['smells'],
                         churn2=ch.get('churn_2y', 0), churn1=ch.get('churn_1y', 0)))
out['file_rows'] = len(rows)
missing = sum(len(files_db[n]) for n in names) - len(rows)
out['files_missing_in_rc'] = missing

def within_rank(rows, key):
    by = collections.defaultdict(list)
    for i, r in enumerate(rows): by[r['project']].append(i)
    res = [0.0] * len(rows)
    for n, idx in by.items():
        rr = rank([rows[i][key] for i in idx])
        for i, v in zip(idx, rr): res[i] = v / len(idx)
    return res

conv = {}
for a, b in [('wmc', 'rc_cx'), ('debt', 'rc_cost'), ('consensus', 'rc_cost'), ('loc', 'rc_cost'), ('viol', 'rc_cost')]:
    pooled = spearman([r[a] for r in rows], [r[b] for r in rows])
    per = []
    for n in names:
        rr = [r for r in rows if r['project'] == n]
        if len(rr) >= 10: per.append(spearman([r[a] for r in rr], [r[b] for r in rr]))
    per.sort()
    conv[f'{a}~{b}'] = dict(pooled=pooled, median=per[len(per) // 2], min=per[0], max=per[-1])
out['convergent'] = conv

ours = [r['consensus'] >= 2 for r in rows]; theirs = [r['rc_worst'] >= 3 for r in rows]
out['agree_consensus2_vs_rcDF'] = kappa(ours, theirs)
ours3 = [r['consensus'] >= 3 for r in rows]
out['agree_consensus3_vs_rcDF'] = kappa(ours3, theirs)
srp = [r['srp'] > 0 for r in rows]
reek_size = [(r['rc_smells'].get('TooManyMethods', 0) + r['rc_smells'].get('TooManyInstanceVariables', 0)) > 0 for r in rows]
out['agree_srp_vs_reek_size'] = kappa(srp, reek_size)
out['share_srp_files'] = sum(srp) / len(srp); out['share_reek_size_files'] = sum(reek_size) / len(reek_size)
smell_tot = collections.Counter()
for r in rows: smell_tot.update(r['rc_smells'])
out['rc_smell_types_top'] = smell_tot.most_common(12)

# ---------- churn ----------
ch_res = {}
eligible = []
for n in names:
    rr = [r for r in rows if r['project'] == n]
    touched = sum(1 for r in rr if r['churn2'] > 0)
    if touched >= 15 and len(rr) >= 30: eligible.append(n)
out['churn_projects'] = eligible
for key in ['loc', 'debt', 'consensus', 'viol', 'rc_cost', 'rc_cx']:
    per = []; perp = []
    for n in eligible:
        rr = [r for r in rows if r['project'] == n]
        x = [r[key] for r in rr]; y = [r['churn2'] for r in rr]; z = [r['loc'] for r in rr]
        per.append(spearman(x, y))
        if key != 'loc': perp.append(partial_spearman(x, y, z))
    per_s = sorted(per); perp_s = sorted(perp)
    sub = [r for r in rows if r['project'] in eligible]
    pooled = spearman(within_rank(sub, key), within_rank(sub, 'churn2'))
    ch_res[key] = dict(per_project=dict(zip(eligible, per)), median=per_s[len(per_s) // 2], pooled_within=pooled,
                       partial_median=(perp_s[len(perp_s) // 2] if perp_s else None),
                       partial_per_project=dict(zip(eligible, perp)) if perp else None,
                       positive=sum(1 for v in per if v > 0))
out['churn'] = ch_res
json.dump(out, open('ext_results.json', 'w'), indent=1, ensure_ascii=False, default=str)

print('RubyCritic score:', {n: rc_score[n] for n in names})
print('\nPROJECT LEVEL (n=16): rho, tau, 95%CI, p')
for k, v in proj.items(): print(f"  {k:20s} rho={v['rho']:+.3f} tau={v['tau']:+.3f} CI=({v['ci'][0]:+.2f};{v['ci'][1]:+.2f}) p={v['p']:.4f}")
print('\nfile rows', len(rows), 'missing', missing)
print('CONVERGENT', json.dumps(conv, indent=0))
for k in ['agree_consensus2_vs_rcDF', 'agree_consensus3_vs_rcDF', 'agree_srp_vs_reek_size']: print(k, {a: (round(b, 3) if isinstance(b, float) else b) for a, b in out[k].items()})
print('share srp', out['share_srp_files'], 'share reek size', out['share_reek_size_files'])
print('smells', out['rc_smell_types_top'])
print('CHURN eligible', eligible)
for k, v in ch_res.items(): print(f"  {k:10s} median rho={v['median']:+.3f} pooled_within={v['pooled_within']:+.3f} partial_median={v['partial_median']} positive={v['positive']}/{len(eligible)}")

# ---------- extras ----------
print('\nRC scores:', sorted(rc_score.items(), key=lambda kv: -kv[1]))
st = {}
for r in csv.DictReader(open('srp_types.csv')): st[(r['project_name'], r['file_path'])] = r
def srp_kind(r, kinds):
    s = st.get((r['project'], r['file']))
    return bool(s) and any(int(s[k]) > 0 for k in kinds)
for label, kinds in [('srp_wmc_or_loc', ['srp_wmc', 'srp_loc']), ('srp_lcom_only', ['srp_lcom']), ('srp_wmc', ['srp_wmc']), ('srp_loc', ['srp_loc'])]:
    a = [srp_kind(r, kinds) for r in rows]
    res = kappa(a, reek_size); out['agree_' + label] = res
    print(label, 'share', round(sum(a) / len(a), 3), {k: (round(v, 3) if isinstance(v, float) else v) for k, v in res.items()})
lcom_only = [srp_kind(r, ['srp_lcom']) and not srp_kind(r, ['srp_wmc', 'srp_loc']) for r in rows]
print('files flagged by LCOM4 only:', sum(lcom_only))
# sign test for partial correlations
from math import comb
for key in ['debt', 'consensus', 'viol', 'rc_cost', 'rc_cx']:
    vals = list(out['churn'][key]['partial_per_project'].values())
    pos = sum(1 for v in vals if v > 0); n = len(vals)
    p = sum(comb(n, k) for k in range(pos, n + 1)) / 2 ** n
    sub = [r for r in rows if r['project'] in eligible]
    x = within_rank(sub, key); y = within_rank(sub, 'churn2'); z = within_rank(sub, 'loc')
    pp = pearson(residuals(x, z), residuals(y, z))
    out['churn'][key]['partial_sign'] = (pos, n, p); out['churn'][key]['partial_pooled_within'] = pp
    print(f'{key:10s} partial>0 in {pos}/{n} projects, one-sided sign p={p:.4f}, pooled within-project partial={pp:+.3f}')
json.dump(out, open('ext_results.json', 'w'), indent=1, ensure_ascii=False, default=str)
