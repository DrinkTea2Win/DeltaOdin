#!/usr/bin/env bash
set -euo pipefail

mkdir -p build
odin test src/core
odin test src/render
odin build src -out:build/deltaodin
