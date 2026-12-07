#!/bin/sh
set -eu
src=${KEGS_OBJECTS:?Set KEGS_OBJECTS to the absolute built KEGS 1.33 src directory}
cc=${CC:-cc}
out=${1:-sound-probe}
"$cc" -O2 -Wall -Wextra -I "$src" sound_probe.c \
  $(find "$src" -maxdepth 1 -name '*.o' ! -name headless.o ! -name xdriver.o) \
  -Wl,--wrap=mockingboard_read -Wl,--wrap=mockingboard_write -lm -o "$out"
