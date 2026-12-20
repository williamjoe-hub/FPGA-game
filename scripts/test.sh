#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$root/build/sim"
cd "$root/rtl"
for name in core controls offers vga keyboard music stress picture; do
  iverilog -g2012 -s "${name}_tb" -o "$root/build/sim/$name.vvp" ./*.v "../sim/${name}_tb.v"
  vvp "$root/build/sim/$name.vvp"
done
