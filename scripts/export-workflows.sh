#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

EXPORT_DIR_CONTAINER="/home/node/.n8n/export"
EXPORT_DIR_HOST="n8n/workflows"

mkdir -p "$EXPORT_DIR_HOST"

docker compose exec -T n8n sh -c "rm -rf '$EXPORT_DIR_CONTAINER' && mkdir -p '$EXPORT_DIR_CONTAINER' && n8n export:workflow --all --separate --pretty --output='$EXPORT_DIR_CONTAINER'"
docker compose cp "n8n:$EXPORT_DIR_CONTAINER/." "$EXPORT_DIR_HOST/"
docker compose exec -T n8n rm -rf "$EXPORT_DIR_CONTAINER"

python3 - "$EXPORT_DIR_HOST" <<'PY'
import glob
import json
import os
import sys

out_dir = sys.argv[1]
for path in sorted(glob.glob(os.path.join(out_dir, "*.json"))):
    with open(path, "r", encoding="utf-8") as f:
        data = json.load(f)
    if data.get("isArchived"):
        os.remove(path)
        print(f"Skipped archived: {path}")
        continue
    if "pinData" in data:
        del data["pinData"]
    with open(path, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=2, ensure_ascii=False)
        f.write("\n")
    print(f"Exported (pinData stripped): {path}")
PY
