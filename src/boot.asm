; HK-DOS boot sector, 160K (40 tracks, 1 head, 8 sectors), no BPB
        cpu 8086
        org 0x7C00
ROOT_LBA    equ 3               ; boot(1) + 2 FATs of 1 sector
DATA_LBA    equ 7               ; + 4 root sectors (64 entries)
KSEG        equ 0x0060
ROOTBUF     equ 0x7E00
SPT         equ 8
; the kernel must end below the stack and this code (0000:7C00)
MAX_SECS    equ (0x7C00 - KSEG*16) / 512 - 1

start:  cli
        xor ax, ax
        mov ss, ax
        mov sp, 0x7C00
        mov ds, ax
        sti
        cld
        mov ax, ROOTBUF >> 4
        mov es, ax
        mov ax, ROOT_LBA
        call read
        xor ax, ax
        mov es, ax
        mov si, kname
        mov di, ROOTBUF
        mov cx, 11
        repe cmpsb
        jne nokern
        ; sectors = (file size + 511) / 512, from the directory entry
        cmp word [ROOTBUF+30], 0
        jne badsize
        mov ax, [ROOTBUF+28]
        add ax, 511
        jc badsize
        mov cl, 9
        shr ax, cl
        jz badsize              ; empty file
        cmp ax, MAX_SECS
        ja badsize
        mov bp, ax
        mov ax, KSEG
        mov es, ax
        mov ax, DATA_LBA
.next:  call read
        inc ax
        mov bx, es
        add bx, 32
        mov es, bx
        dec bp
        jnz .next
        jmp KSEG:0x0000

; read sector AX to ES:0, drive 0
read:   push ax
        mov cl, SPT
        div cl                  ; al=track ah=sector-1
        mov ch, al
        mov cl, ah
        inc cl
        mov di, 3
.try:   xor bx, bx
        xor dx, dx
        mov ax, 0x0201
        int 0x13
        jnc .ok
        xor ax, ax
        int 0x13
        dec di
        jnz .try
        mov si, m_disk
        jmp fail
.ok:    pop ax
        ret

badsize: mov si, m_size
        jmp short fail
nokern: mov si, m_nok
fail:   lodsb
        or al, al
        jz halt
        mov ah, 0x0E
        mov bx, 7
        int 0x10
        jmp fail
halt:   cli
        hlt
        jmp halt

kname:  db 'KERNEL  SYS'
m_nok:  db 13,10,'Error: KERNEL.SYS is not the first file',13,10,0
m_disk: db 13,10,'Disk read error',13,10,0
m_size: db 13,10,'Error: bad KERNEL.SYS size',13,10,0
        times 510-($-$$) db 0
        dw 0xAA55
