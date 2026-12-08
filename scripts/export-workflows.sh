#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

EXPORT_DIR_CONTAINER="/home/node/.n8n/export"
EXPORT_DIR_HOST="n8n/workflows"
STAGE_DIR_HOST="n8n/workflows/.staging"

mkdir -p "$EXPORT_DIR_HOST"
rm -rf "$STAGE_DIR_HOST"
mkdir -p "$STAGE_DIR_HOST"

docker compose exec -T n8n sh -c "rm -rf '$EXPORT_DIR_CONTAINER' && mkdir -p '$EXPORT_DIR_CONTAINER' && n8n export:workflow --all --separate --pretty --output='$EXPORT_DIR_CONTAINER'"
docker compose cp "n8n:$EXPORT_DIR_CONTAINER/." "$STAGE_DIR_HOST/"
docker compose exec -T n8n rm -rf "$EXPORT_DIR_CONTAINER"

python3 - "$STAGE_DIR_HOST" "$EXPORT_DIR_HOST" <<'PY'
import glob
import json
import os
import re
import shutil
import sys

stage_dir, out_dir = sys.argv[1], sys.argv[2]

def slugify(name: str) -> str:
    s = re.sub(r"^job\s*scout\s*[·\-:]\s*", "", name.strip(), flags=re.IGNORECASE)
    s = s.replace("&", " and ").lower()
    s = re.sub(r"[^a-z0-9]+", "-", s).strip("-")
    return s or "workflow"

for old in glob.glob(os.path.join(out_dir, "*.json")):
    os.remove(old)

for path in sorted(glob.glob(os.path.join(stage_dir, "*.json"))):
    with open(path, "r", encoding="utf-8") as f:
        data = json.load(f)
    if data.get("isArchived"):
        print(f"Skipped archived: {data.get('name')} ({data.get('id')})")
        continue
    if "pinData" in data:
        del data["pinData"]
    wf_id = data.get("id") or os.path.splitext(os.path.basename(path))[0]
    slug = slugify(data.get("name") or wf_id)
    target = os.path.join(out_dir, f"{slug}__{wf_id}.json")
    with open(target, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
        f.write("\n")
    print(f"Exported (pinData stripped): {target}")

shutil.rmtree(stage_dir, ignore_errors=True)
PY
