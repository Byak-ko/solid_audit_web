import json, csv, warnings
warnings.filterwarnings('ignore')
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
plt.rcParams.update({'font.family': 'DejaVu Sans', 'font.size': 11, 'axes.spines.top': False, 'axes.spines.right': False,
                     'axes.edgecolor': '#555555', 'axes.labelcolor': '#222222', 'xtick.color': '#333333', 'ytick.color': '#333333'})
BLUE = '#2B6CB0'; GREY = '#B8B8B0'; DARK = '#1A365D'
BASE = '/home/maxim/university/masters_work/solid_audit_web/research/iq_sensitivity'
r = json.load(open('ext_results.json'))
base = {row['project']: row for row in csv.DictReader(open(f'{BASE}/results/baseline.csv'))}
names = list(base.keys())
iq = {n: float(base[n]['iq']) for n in names}; rc = r['rc_score']
fig, ax = plt.subplots(figsize=(8.2, 5.4), dpi=200)
for n in names:
    ax.scatter(iq[n], rc[n], s=46, color=BLUE if base[n]['kind'] == 'library' else '#C05621', zorder=3, edgecolor='white', linewidth=0.8)
    dx, dy, ha = 0.6, 0.6, 'left'
    if n in ('rack', 'huginn'): dy = -1.6
    if n in ('sinatra', 'kaminari'): dx, dy = 0.5, -1.7
    if n in ('solid_audit_web', 'sidekiq', 'pry', 'redmine'): dx, dy, ha = -0.6, 0.6, 'right'
    ax.annotate(n, (iq[n] + dx, rc[n] + dy), fontsize=9, color='#333333', ha=ha)
ax.set_xlabel('Інтегральний індекс якості IQ (базова конфігурація)')
ax.set_ylabel('Оцінка RubyCritic (0–100)')
ax.grid(True, color='#E2E2DC', linewidth=0.8, zorder=0)
p = r['project']['IQ (B0)']
c = lambda v: f'{v:.2f}'.replace('.', ',').replace('-', '−')
ax.text(0.02, 0.04, f"ρ Спірмена = {c(p['rho'])}  (95 % ДІ {c(p['ci'][0])}…{c(p['ci'][1])}),  τ = {c(p['tau'])}",
        transform=ax.transAxes, fontsize=10, color='#222222', bbox=dict(facecolor='white', edgecolor='#CCCCCC', boxstyle='round,pad=0.35'))
from matplotlib.lines import Line2D
ax.legend(handles=[Line2D([0], [0], marker='o', color='w', markerfacecolor=BLUE, markersize=8, label='бібліотека'),
                   Line2D([0], [0], marker='o', color='w', markerfacecolor='#C05621', markersize=8, label='вебзастосунок')],
          loc='lower right', frameon=False)
ax.set_xlim(50, 84); ax.set_ylim(60, 95)
import matplotlib.ticker as mt
comma = mt.FuncFormatter(lambda v, _: f'{v:g}'.replace('.', ','))
ax.xaxis.set_major_formatter(comma); ax.yaxis.set_major_formatter(comma)
fig.tight_layout(); fig.savefig('figs/fig_ext_iq_vs_rc.png'); plt.close(fig)

# churn correlations
keys = [('loc', 'Розмір файлу\n(LOC)'), ('debt', 'Технічний\nборг файлу'), ('consensus', 'Кількість\nметодологій'),
        ('viol', 'Кількість\nпорушень SOLID'), ('rc_cost', 'Вартість\nRubyCritic'), ('rc_cx', 'Складність\nFlog')]
ch = r['churn']
raw = [ch[k]['median'] for k, _ in keys]
part = [ch[k]['partial_median'] if ch[k]['partial_median'] is not None else 0 for k, _ in keys]
import numpy as np
x = np.arange(len(keys)); w = 0.38
fig, ax = plt.subplots(figsize=(9.0, 4.8), dpi=200)
b1 = ax.bar(x - w / 2, raw, w, color=BLUE, label='ρ Спірмена з churn (медіана по 13 проєктах)', zorder=3)
b2 = ax.bar(x + w / 2, part, w, color=GREY, label='частковий ρ за фіксованого розміру файлу', zorder=3)
for bi, bars in enumerate((b1, b2)):
    for j, b in enumerate(bars):
        v = b.get_height()
        if bi == 1 and j == 0: continue
        ax.text(b.get_x() + b.get_width() / 2, v + 0.01, f'{v:.2f}'.replace('.', ','), ha='center', va='bottom', fontsize=9)
ax.text(x[0] + w / 2, 0.012, '—', ha='center', fontsize=9, color='#555555')
ax.set_xticks(x); ax.set_xticklabels([l for _, l in keys], fontsize=9.5)
ax.set_ylabel('Коефіцієнт кореляції')
ax.set_ylim(0, 0.55)
import matplotlib.ticker as mt
ax.yaxis.set_major_formatter(mt.FuncFormatter(lambda v, _: f'{v:.1f}'.replace('.', ',')))
ax.grid(axis='y', color='#E2E2DC', linewidth=0.8, zorder=0)
ax.legend(loc='upper left', frameon=False, fontsize=9.5)
fig.tight_layout(); fig.savefig('figs/fig_ext_churn.png'); plt.close(fig)
print('ok')
