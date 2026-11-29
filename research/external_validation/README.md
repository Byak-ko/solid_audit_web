# Зовнішня валідація: порівняння з RubyCritic та історією змін коду

Серії 6–7 експерименту кваліфікаційної роботи (розділ 4.3). Доповнюють аналіз чутливості з `../iq_sensitivity`.

## Мета

- Серія 6: порівняти оцінки системи з аналогом RubyCritic 5.0.0 (Reek 6.5.0, Flog 4.9.4, Flay 2.14.4) на тих самих файлах тих самих 16 проєктів.
- Серія 7: перевірити, чи пов'язані файлові оцінки з частотою змін файлу (churn) і чи не зводиться цей зв'язок до розміру файлу.

## Процедура

Скрипти очікують робочий каталог із підкаталогами `repos/` (клони), `exp/` (копії проаналізованих файлів), `rc_out/` (звіти RubyCritic) і `gems/` (окрема установка RubyCritic).

```bash
gem install rubycritic -N --install-dir ./gems   # Ruby 3.4.2
./scripts/clone_all.sh                           # partial clone (blob:none) + checkout SHA з ../iq_sensitivity/data/projects.csv
cat names.txt | xargs -P 4 -I{} ./scripts/run_rc.sh {}   # RubyCritic на файлах, які проаналізувала система
python3 scripts/churn.py                         # коміти за 2 роки до версії, без комітів > 50 файлів
python3 scripts/ext_analysis.py                  # статистики → results/ext_results.json
python3 scripts/ext_figs.py                      # рисунки (потрібен matplotlib)
```

`data/files_db.csv` і `data/srp_types.csv` вивантажено з бази даних системи (аналізи з `../iq_sensitivity/data/dataset.json`, власник `research@solidaudit.local`). Повні звіти RubyCritic збережено архівом `data/rubycritic_reports.tar.gz`, оцінки проєктів – у `data/rubycritic_projects.csv`.

Статистика: Спірмен, τ-b Кендалла, перцентильний бутстреп (2000), перестановковий тест (5000), частковий Спірмен за фіксованого LOC, κ Коена, критерій знаків. Зерно генератора – 20261026.

## Основні результати (набір даних 29.11.2026, аналізатор ee7dabd)

| Показник | Значення |
|---|---|
| ρ(IQ, оцінка RubyCritic), n = 16 | 0,26 (95 % ДІ −0,40…0,72), p = 0,34 |
| ρ(S_MI, оцінка RubyCritic) | 0,39 |
| ρ(WMC, складність Flog), 3832 файли | 0,72 |
| ρ(технічний борг файлу, вартість RubyCritic) | 0,56 (медіана по проєктах 0,66) |
| ρ(кількість методологій, вартість RubyCritic) | 0,63 (медіана 0,74) |
| κ: позначений ≥ 3 методологіями vs рейтинг D/F | 0,50 (точність 0,64, повнота 0,47) |
| κ: SRP за WMC/LOC vs Reek TooManyMethods/TooManyInstanceVariables | 0,49 |
| κ: будь-яке SRP (з LCOM4) vs Reek | 0,25; 884 файли позначено лише за LCOM4 |
| Медіанний ρ(борг, churn), 13 проєктів | 0,36 (додатний у 13 з 13) |
| Медіанний частковий ρ(борг, churn \| LOC) | 0,09 (додатний у 8 з 13, критерій знаків p = 0,29) |
| Медіанний частковий ρ(вартість RubyCritic, churn \| LOC) | 0,03 |

Повні звіти RubyCritic збережено в `data/rubycritic_reports.tar.gz`. Дані та результати попереднього прогону
(набір даних 30.09.2026, на якому отримано результати тез і статті) – у `archive_2026-10-26/`.

`data/files_db.csv` і `data/srp_types.csv` вивантажено з бази даних системи за аналізами з `../iq_sensitivity/data/dataset.json`.
Для рисунків потрібен matplotlib; якщо в користувацькому site-packages стоїть несумісний numpy, запускайте `python3 -s scripts/ext_figs.py`.

Обмеження: RubyCritic не є еталоном якості; churn залежить від віку файлу та активності проєкту; поріг масових комітів (50 файлів) евристичний; pundit, kaminari і solid_audit_web виключено із серії 7 (замало файлів або змін).
