#!/bin/bash
# usage: run_rc.sh <name>
set -e
cd "$(dirname "$0")"
name="$1"
export PATH=$HOME/.rvm/rubies/ruby-3.4.2/bin:$PATH GEM_HOME=$PWD/gems GEM_PATH=$PWD/gems
csv=/home/maxim/university/masters_work/solid_audit_web/research/iq_sensitivity/data/files/$name.csv
rm -rf exp/$name rc_out/$name && mkdir -p exp/$name rc_out/$name
tail -n +2 "$csv" | python3 -c "
import sys,csv
for row in csv.reader(sys.stdin):
    print(row[0])
" > exp/$name.files
(cd repos/$name && cat ../../exp/$name.files | while read -r f; do mkdir -p "../../exp/$name/$(dirname "$f")"; cp "$f" "../../exp/$name/$f"; done)
start=$(date +%s)
(cd exp/$name && $GEM_HOME/bin/rubycritic --no-browser --format json --path ../../rc_out/$name . > ../../rc_out/$name.log 2>&1) || echo "RC FAILED $name"
echo "$name files=$(wc -l < exp/$name.files) secs=$(( $(date +%s) - start )) json=$(ls -la rc_out/$name/report.json 2>/dev/null | awk '{print $5}')"
