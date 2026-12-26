; HK-DOS KERNEL.SYS : IO system + DOS 1.x API. Loaded at 0060:0000.
; CS=DS=0060 inside the kernel. Limit: 20 sectors (10240 bytes).
        cpu 8086
        org 0
KSEG    equ 0x0060
SECSIZ  equ 512
NCLUS   equ 314                 ; highest valid cluster (2..314)
FAT_LBA equ 1
ROOT_LBA equ 3
DATA_LBA equ 7
NDIR    equ 64

%include "io.inc"
%include "dos.inc"
%include "disk.inc"
%include "fcb.inc"
%include "init.inc"
%include "data.inc"
