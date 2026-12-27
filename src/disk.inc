; ===== sectors, FAT12, root directory =====
; one sector: AH=2 read/3 write, AL=drive, DX=LBA, ES:BX. CF, AL=BIOS status
disk_raw:
        push ax
        push bx
        push cx
        push dx
        push si
        push di
        push ds
        push es
        cld
        mov [cs:d_op], ax
        mov si, es
        mov cl, 4
        shl si, cl
        add si, bx
        mov byte [cs:d_bounce], 0
        cmp si, 0xFE00          ; would cross a 64K DMA boundary
        jbe .chs
        mov byte [cs:d_bounce], 1
        mov [cs:d_uoff], bx
        mov [cs:d_useg], es
        cmp ah, 3
        jne .sw
        mov ds, [cs:d_useg]
        mov si, bx
        push cs
        pop es
        mov di, bounce
        mov cx, 256
        rep movsw
.sw:    push cs
        pop es
        mov bx, bounce
.chs:   mov [cs:d_lba], dx
        mov ax, dx
        mov cl, 8
        div cl
        mov di, [cs:d_op]
        and di, 3
        xor dh, dh
        cmp byte [cs:di+media], 0xFF
        jne .one
        mov dh, al
        and dh, 1
        shr al, 1
.one:   mov ch, al
        mov cl, ah
        inc cl
        mov dl, [cs:d_op]       ; drive
        mov si, 3
.try:   mov ah, [cs:d_op+1]
        mov al, 1
        int 0x13
        jnc .ok
        mov di, ax
        xor ah, ah
        int 0x13
        mov ax, di
        dec si
        jnz .try
        mov al, ah
        mov [cs:d_stat], al
        stc
        jmp short .out
.ok:    cmp word [cs:d_lba], 1  ; FAT sector seen: note the media
        jne .nm
        mov al, [es:bx]
        cmp al, 0xFE
        jb .nm
        mov di, [cs:d_op]
        and di, 3
        mov [cs:di+media], al
.nm:    cmp byte [cs:d_op+1], 3
        jne .rd
        cmp byte [cs:verify], 0
        je .good
        mov ax, 0x0401
        int 0x13
        jnc .good
        mov byte [cs:d_stat], 0x10
        stc
        jmp short .out
.rd:    cmp byte [cs:d_bounce], 0
        je .good
        push cs
        pop ds
        mov si, bounce
        mov es, [d_useg]
        mov di, [d_uoff]
        mov cx, 256
        rep movsw
.good:  mov byte [cs:d_stat], 0
        clc
.out:   pop es
        pop ds
        pop di
        pop si
        pop dx
        pop cx
        pop bx
        pop ax
        mov al, [cs:d_stat]
        ret

; BIOS status in AL -> DOS error code
maperr: mov ah, al
        mov al, 0
        cmp ah, 3
        je .r
        mov al, 2
        cmp ah, 0x80
        je .r
        mov al, 4
        cmp ah, 0x10
        je .r
        mov al, 6
        cmp ah, 0x40
        je .r
        mov al, 8
        cmp ah, 4
        je .r
        mov al, 12
.r:     ret

; disk_raw with the INT 24h critical error protocol
disk_io:
        push ax
.again: pop ax
        push ax
        call disk_raw
        jnc .done
        call maperr
        push bx
        push cx
        push dx
        push si
        push di
        push bp
        push ds
        push es
        push word [cs:user_ds]
        push word [cs:user_ss]
        push word [cs:user_sp]
        xor ah, ah
        mov di, ax              ; error code
        mov ax, [cs:d_op]       ; al=drive ah=2/3
        sub ah, 2
        int 0x24
        pop word [cs:user_sp]
        pop word [cs:user_ss]
        pop word [cs:user_ds]
        pop es
        pop ds
        pop bp
        pop di
        pop si
        pop dx
        pop cx
        pop bx
        cmp al, 1
        je .again
        cmp al, 2
        jne .done               ; ignore
        push cs
        pop ds
        mov word [fat_dirty], 0
        mov word [fat_valid], 0
        jmp leave22             ; abort: no PSP restore, as DOS 1.x
.done:  pop ax
        ret

; AH=op, DX=LBA, BX=kernel buffer, current drive
kdisk:  push es
        push cs
        pop es
        mov al, [drive]
        call disk_io
        pop es
        ret

; select drive AL for the FAT/dir routines
setdrv: mov [drive], al
        mov word [fatptr], fat0
        or al, al
        jz .r
        mov word [fatptr], fat1
.r:     mov word [dirsec], 0xFFFF
        ret

; geometry of the current drive, from its media byte
setgeom:
        push ax
        push bx
        mov bl, [drive]
        xor bh, bh
        mov al, 1               ; 160K
        mov bx, [media+bx]
        cmp bl, 0xFF
        je .ds
        mov byte [spc], al
        mov word [maxclus], 314
        mov word [ndir], 64
        jmp short .r
.ds:    mov byte [spc], 2
        mov word [maxclus], 316
        mov word [ndir], 112
.r:     pop bx
        pop ax
        ret

; (re)read the FAT unless it has unwritten changes
loadfat:
        push ax
        push bx
        push dx
        mov bl, [drive]
        xor bh, bh
        cmp byte [fat_dirty+bx], 0
        jne .r
        mov byte [fat_valid+bx], 1
        mov bx, [fatptr]
        mov dx, FAT_LBA
        mov ah, 2
        call kdisk
.r:     call setgeom
        pop dx
        pop bx
        pop ax
        ret
needfat:
        push bx
        mov bl, [drive]
        xor bh, bh
        cmp byte [fat_valid+bx], 0
        pop bx
        je loadfat
        jmp setgeom

flushfat:
        push ax
        push bx
        push dx
        mov bl, [drive]
        xor bh, bh
        cmp byte [fat_dirty+bx], 0
        je .r
        mov byte [fat_dirty+bx], 0
        mov bx, [fatptr]
        mov dx, FAT_LBA
        mov ah, 3
        call kdisk
        inc dx
        mov ah, 3
        call kdisk
.r:     pop dx
        pop bx
        pop ax
        ret
flush_all:
        mov al, 0
        call setdrv
        call flushfat
        mov al, 1
        call setdrv
        jmp flushfat

; AX=cluster -> AX=entry
fatget: push bx
        push cx
        mov bx, ax
        shr bx, 1
        add bx, ax
        add bx, [fatptr]
        mov cx, [bx]
        test al, 1
        jz .e
        shr cx, 1
        shr cx, 1
        shr cx, 1
        shr cx, 1
.e:     mov ax, cx
        and ax, 0x0FFF
        pop cx
        pop bx
        ret
; AX=cluster, DX=value
fatset: push ax
        push bx
        push cx
        push dx
        mov bx, ax
        shr bx, 1
        add bx, ax
        add bx, [fatptr]
        mov cx, [bx]
        test al, 1
        jz .even
        and cx, 0x000F
        shl dx, 1
        shl dx, 1
        shl dx, 1
        shl dx, 1
        jmp short .st
.even:  and cx, 0xF000
        and dx, 0x0FFF
.st:    or cx, dx
        mov [bx], cx
        mov bl, [drive]
        xor bh, bh
        mov byte [fat_dirty+bx], 1
        pop dx
        pop cx
        pop bx
        pop ax
        ret
; CF=1 unless 2<=AX<=NCLUS
valid:  cmp ax, 2
        jb .r
        cmp [maxclus], ax
.r:     ret
; -> AX = new end-of-chain cluster, CF=1 disk full
alloc:  push dx
        mov ax, 2
.l:     push ax
        call fatget
        or ax, ax
        pop ax
        jz .got
        inc ax
        cmp ax, [maxclus]
        jbe .l
        pop dx
        stc
        ret
.got:   mov dx, 0x0FFF
        call fatset
        pop dx
        clc
        ret
freechain:                      ; AX = first cluster
        push dx
.l:     call valid
        jc .r
        mov dx, ax
        call fatget
        xchg ax, dx
        push dx
        xor dx, dx
        call fatset
        pop ax
        jmp .l
.r:     pop dx
        ret

; CX=index -> SI = entry in dirbuf
dirget: push ax
        push bx
        push dx
        mov dx, cx
        shr dx, 1
        shr dx, 1
        shr dx, 1
        shr dx, 1
        add dx, ROOT_LBA
        cmp dx, [dirsec]
        je .have
        mov bx, dirbuf
        mov ah, 2
        call kdisk
        mov [dirsec], dx
.have:  mov si, cx
        and si, 15
        mov ax, 32
        mul si
        add ax, dirbuf
        mov si, ax
        pop dx
        pop bx
        pop ax
        ret
dirput: push ax
        push bx
        push dx
        mov dx, [dirsec]
        mov bx, dirbuf
        mov ah, 3
        call kdisk
        pop dx
        pop bx
        pop ax
        ret

; does entry SI match the 11-byte pattern DI ('?' wild)? ZF=1 yes
match:  push si
        push di
        push cx
        push ax
        mov cx, 11
.l:     lodsb
        mov ah, [di]
        inc di
        cmp ah, '?'
        je .n
        cmp al, ah
        jne .r
.n:     loop .l
        cmp al, al
.r:     pop ax
        pop cx
        pop di
        pop si
        ret

; search from index CX for DI. CF=1 none; else CX=index SI=entry
find:   cmp cx, [ndir]
        jae .none
        call dirget
        cmp byte [si], 0
        je .next
        cmp byte [si], 0xE5
        je .next
        mov al, [si+11]
        and al, 6               ; hidden, system
        jz .vis
        test al, [attr]
        jz .next
.vis:   call match
        jne .next
        clc
        ret
.next:  inc cx
        jmp find
.none:  stc
        ret
