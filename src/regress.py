#!/usr/bin/env python3
"""Regression test: builds 160K and 320K images and drives them in QEMU.
Needs nasm and qemu-system-i386 (Linux/WSL).  Run: ./regress.py"""
import subprocess, sys, qemu
def sh(*a): subprocess.run(a, check=True, stdout=subprocess.DEVNULL)
sh('nasm', '-f', 'bin', 'command.asm', '-o', 'COMMAND.COM')
sh('nasm', '-f', 'bin', 'test.asm', '-o', 'TEST.COM')
open('P.BAT', 'wb').write(b'rem arg %1\r\n')
fails = 0
def check(name, img, lines, *want):
    global fails
    out = qemu.run(img, lines, wait=1.5)
    miss = [w for w in want if w not in out]
    print(('FAIL ' if miss else 'ok   ') + name)
    if miss:
        fails += 1
        print('  missing:', miss); print(out)
D = '1-2-85\n'
for flags, size in (([], '160K'), (['--320'], '320K')):
    img = f'r{size}.img'
    sh('nasm', '-f', 'bin', 'boot.asm', '-o', 'boot.bin')
    sh('nasm', '-f', 'bin', 'kernel.asm', '-o', 'KERNEL.SYS')
    sh('python3', 'mkimg.py', *flags, img, 'boot.bin', 'KERNEL.SYS', 'COMMAND.COM', 'TEST.COM', 'P.BAT')
    check(size + ' boot date/time', img, [D, '\n'],
          'Current date is Tue  1-01-1980', 'Current time is', 'HK-DOS Command 1.1')
    check(size + ' kernel API', img, [D, '\n', 'test\n'], 'ALL API TESTS PASSED')
    check(size + ' dir', img, [D, '\n', 'dir\n'], 'KERNEL   SYS', '12-26-81  12:00p', '4 File(s)')
    check(size + ' dir /w', img, [D, '\n', 'dir/w\n'], 'KERNEL   SYS\tCOMMAND'.split('\t')[0], '4 File(s)')
    check(size + ' copy + del ren', img,
          [D, '\n', 'copy con a\n', 'one\n', '\x1a\n', 'copy con b\n', 'two\n', '\x1a\n',
           'copy a+b c/v\n', 'ren c d\n', 'del a\n', 'type d\n', 'dir ?\n'],
          'one\ntwo', '3 File(s)')
    check(size + ' append, multi', img,
          [D, '\n', 'copy con x.a\n', 'AAA\n', '\x1a\n', 'copy con x.b\n', 'BBB\n', '\x1a\n',
           'copy x.a+x.b\n', 'copy *.a+*.b *.c\n', 'type x.c\n'],
          '1 File(s) copied', 'AAA\nBBB\nBBB')
    check(size + ' wildcard join', img,
          [D, '\n', 'copy p.bat q.bat\n', 'copy *.bat all\n', 'type all\n'],
          'rem arg %1\nrem arg %1', '1 File(s) copied')
    check(size + ' date/time cmds', img,
          [D, '\n', 'date 7-4-86\n', 'date\n', '\n', 'time 13:30\n', 'time\n', '\n', 'date 2-30-86\n', '\n'],
          'Current date is Fri  7-04-1986', 'Current time is 13:30:', 'Invalid date')
    check(size + ' errors', img, [D, '\n', 'dir/q\n', 'copy\n', 'copy p.bat p.bat\n', 'p zz\n'],
          'Illegal switch', 'Missing file name', 'cannot be copied onto itself', 'rem arg zz')
print('all passed' if not fails else f'{fails} FAILED'); sys.exit(bool(fails))
