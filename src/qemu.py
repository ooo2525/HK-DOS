#!/usr/bin/env python3
"""headless QEMU driver: qemu.py image [keys-line ...]  -> prints the screen"""
import subprocess, socket, time, sys, os
def run(img, lines, wait=1.0):
    if os.path.exists('mon.sock'): os.remove('mon.sock')
    q = subprocess.Popen(['qemu-system-i386','-display','none','-m','1','-boot','a',
        '-drive',f'file={img},if=floppy,format=raw','-monitor','unix:mon.sock,server,nowait'])
    time.sleep(1)
    s = socket.socket(socket.AF_UNIX); s.connect('mon.sock'); s.settimeout(.2)
    def cmd(c):
        s.sendall((c+'\n').encode()); time.sleep(.03)
        try: s.recv(65536)
        except Exception: pass
    names = {' ':'spc','.':'dot',':':'shift-semicolon','\n':'ret','-':'minus','*':'shift-8',
             '/':'slash','\\':'backslash','?':'shift-slash','+':'shift-equal',',':'comma','>':'shift-dot','|':'shift-backslash','=':'equal'}
    def screen():
        cmd('pmemsave 0xb8000 4000 "scr.bin"'); time.sleep(.2)
        d = open('scr.bin','rb').read()[::2].decode('cp437')
        return '\n'.join(d[i:i+80].rstrip() for i in range(0,2000,80)).rstrip()
    time.sleep(4)
    for line in lines:
        for ch in line:
            k = names.get(ch, ('shift-'+ch.lower()) if ch.isupper() else ch)
            if ch == '\x1a': k = 'ctrl-z'
            if ch == '\x03': k = 'ctrl-c'
            cmd('sendkey '+k)
        time.sleep(wait)
    out = screen()
    cmd('quit'); q.wait(timeout=5)
    return out
if __name__ == '__main__':
    print(run(sys.argv[1], [l.encode().decode('unicode_escape') for l in sys.argv[2:]]))
