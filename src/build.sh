#!/bin/sh
# usage: ./build.sh COMMAND.COM [other files...]
set -e
nasm -f bin boot.asm -o boot.bin
nasm -f bin kernel.asm -o KERNEL.SYS
python3 mkimg.py hkdos.img boot.bin KERNEL.SYS "$@"
echo "KERNEL.SYS: $(wc -c < KERNEL.SYS) of 10240 bytes"
