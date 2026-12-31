#!/bin/bash
# Says which files the app is made from. The same after an unchanged merge, and also after
# Publish has written apps.json: that list comes after the build and is in no app.
set -euo pipefail
cd "$(dirname "$0")/.."
# The version of the shared folder is one of the lines.
git ls-tree -r HEAD | grep -v $'\tapps\\.json$' | git hash-object --stdin
