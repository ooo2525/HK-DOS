; ===== tables, constants, variables =====
fntab:  dw f_term, f_conin, f_conout, f_auxin, f_auxout, f_list, f_rawio, f_rawin
        dw f_in, f_print, f_bufin, f_constat, f_flush, f_reset, f_seldsk, f_open
        dw f_close, f_srchfirst, f_srchnext, f_delete, f_seqread, f_seqwrite, f_create, f_rename
        dw f_none, f_getdrv, f_setdta, f_fatinfo, f_fatinfodl, f_none, f_none, f_none
        dw f_none, f_rndread, f_rndwrite, f_filesize, f_setrr, f_setvect, f_newpsp, f_blkread
        dw f_blkwrite, f_parse, f_getdate, f_setdate, f_gettime, f_settime, f_verify

vectab: dw 0x00*4, int0,  0x1B*4, int1b
        dw 0x20*4, int20, 0x21*4, int21, 0x22*4, int24_default, 0x23*4, int23
        dw 0x24*4, int24_default, 0x25*4, int25, 0x26*4, int26, 0x27*4, int27
        dw 0xFFFF

devtab: db 'CON     ',0, 'AUX     ',1, 'PRN     ',2, 'NUL     ',3
        db 'LST     ',2, 'COM1    ',1, 'LPT1    ',2
devtab_end:
mdays:  db 31,28,31,30,31,30,31,31,30,31,30,31
m_banner: db 13,10,'HK-DOS kernel 1.1',13,10,0
m_nocom:  db 13,10,'Error in loading Command Interpreter',13,10,0
m_div:    db 13,10,'Divide overflow',13,10,0
m_derr:   db 13,10,'Disk error',13,10,0
comfcb:   db 1,'COMMAND COM'
          times 25 db 0
year:     dw 1980
day:      db 1
month:    db 1

        section .bss
bss_start:
user_sp:  resw 1
user_ss:  resw 1
user_ds:  resw 1
temp:     resw 1
exitv:    resw 2
comseg:   resw 1
dta:      resw 2
fcb:      resw 2
cur:      resw 2
rec:      resw 2
pos:      resw 2
len:      resw 2
done:     resw 2
want_b:   resw 2
want:     resw 1
rsize:    resw 1
fatptr:   resw 1
dirsec:   resw 1
d_op:     resw 1
d_uoff:   resw 1
d_useg:   resw 1
d_bounce: resb 1
d_stat:   resb 1
fat_valid: resb 2
fat_dirty: resb 2
d_lba:    resw 1
maxclus:  resw 1
ndir:     resw 1
mapfn:    resw 1
media:    resb 4
spc:      resb 1
secoff:   resb 1
drive:    resb 1
curdrv:   resb 1
ndrv:     resb 1
attr:     resb 1
newattr:  resb 1
extfcb:   resb 1
hit:      resb 1
status:   resb 1
iowr:     resb 1
devno:    resb 1
verify:   resb 1
col:      resb 1
echoprn:  resb 1
brkflag:  resb 1
haspend:  resb 1
pend:     resb 1
peekch:   resb 1
conpos:   resb 1
rl_max:   resb 1
rl_len:   resb 1
rl_tlen:  resb 1
rl_tpos:  resb 1
rl_ins:   resb 1
rl_col:   resb 1
rl_line:  resb 256
rl_tmpl:  resb 256
conline:  resb 131
fname:    resb 11
newpat:   resb 11
newname:  resb 11
devent:   resb 32
          alignb 16
fat0:     resb 512
fat1:     resb 512
dirbuf:   resb 512
secbuf:   resb 512
bounce:   resb 512
          resb 256
iostack:
          resb 512
dskstack:
bss_end:
