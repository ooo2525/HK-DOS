; HK-DOS boot sector, 160K/320K (40 tracks, 8 sectors, 1 or 2 heads), no BPB
        cpu 8086
        org 0x7C00
ROOT_LBA    equ 3               ; boot(1) + 2 FATs of 1 sector
; data starts at 7 (160K, 4 root sectors) or 10 (320K, 7 root sectors)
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
        mov ax, 1               ; first FAT sector: media byte
        call read
        cmp byte [ROOTBUF], 0xFF
        jne .single
        mov byte [heads], 2
        mov byte [datalba], 10
.single:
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
        mov ax, [datalba]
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
        div cl                  ; al=track*heads+head ah=sector-1
        xor dx, dx              ; drive 0, head 0
        cmp byte [heads], 2
        jne .chs
        mov dh, al
        and dh, 1
        shr al, 1
.chs:   mov ch, al
        mov cl, ah
        inc cl
        mov di, 3
.try:   xor bx, bx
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

heads:  db 1
datalba: dw 7
kname:  db 'KERNEL  SYS'
m_nok:  db 13,10,'Error: KERNEL.SYS is not the first file',13,10,0
m_disk: db 13,10,'Disk read error',13,10,0
m_size: db 13,10,'Error: bad KERNEL.SYS size',13,10,0
        times 510-($-$$) db 0
        dw 0xAA55
