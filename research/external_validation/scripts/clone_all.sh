#!/bin/bash
cd "$(dirname "$0")"
tail -n +2 /home/maxim/university/masters_work/solid_audit_web/research/iq_sensitivity/data/projects.csv | while IFS=, read -r name kind source ref sha rest; do
  if [ -d "repos/$name/.git" ]; then echo "skip $name"; continue; fi
  start=$(date +%s)
  git clone -q --filter=blob:none --no-checkout "$source.git" "repos/$name" 2>&1 | tail -2
  git -C "repos/$name" checkout -q "$sha" 2>&1 | tail -2
  echo "$name $(git -C repos/$name rev-parse HEAD) $(( $(date +%s) - start ))s"
done
echo DONE
