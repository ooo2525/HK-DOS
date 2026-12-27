#!/bin/sh
# usage: ./build.sh [other files...]
set -e
nasm -f bin boot.asm -o boot.bin
nasm -f bin kernel.asm -o KERNEL.SYS
nasm -f bin command.asm -o COMMAND.COM
python3 mkimg.py hkdos.img boot.bin KERNEL.SYS COMMAND.COM "$@" --320
echo "KERNEL.SYS: $(wc -c < KERNEL.SYS) of 29696 bytes"
