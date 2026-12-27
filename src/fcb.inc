; ===== FCB functions =====
FCB_EXT  equ 12
FCB_RSIZ equ 14
FCB_SIZE equ 16
FCB_DATE equ 20
FCB_TIME equ 22
FCB_DEV  equ 24
FCB_FIRST equ 25
FCB_CR   equ 32
FCB_RR   equ 33

; user DS:DX (ext or normal FCB) -> fcb, drive, fname, attr. CF bad drive
getfcb: mov es, [user_ds]
        mov di, dx
        mov byte [attr], 0
        mov byte [extfcb], 0
        cmp byte [es:di], 0xFF
        jne .n
        mov al, [es:di+6]
        mov [attr], al
        mov byte [extfcb], 1
        add di, 7
.n:     mov [fcb], di
        mov [fcb+2], es
        mov al, [es:di]
        dec al
        jns .d
        mov al, [curdrv]
.d:     cmp al, [ndrv]
        jae .bad
        call setdrv
        lea si, [di+1]
        mov di, fname
        call copyname
        les di, [fcb]
        clc
        ret
.bad:   les di, [fcb]
        stc
        ret
; ES:SI -> DS:DI, 11 bytes, upper case
copyname:
        push ax
        push cx
        push si
        push di
        mov cx, 11
.l:     mov al, [es:si]
        inc si
        cmp al, 'a'
        jb .s
        cmp al, 'z'
        ja .s
        sub al, 32
.s:     mov [di], al
        inc di
        loop .l
        pop di
        pop si
        pop cx
        pop ax
        ret

; fname a device? CF=0, AL=device number
isdev:  push bx
        push cx
        push si
        push di
        push es
        push ds
        pop es
        mov bx, devtab
.l:     mov si, bx
        mov di, fname
        mov cx, 8
        repe cmpsb
        je .y
        add bx, 9
        cmp bx, devtab_end
        jb .l
        stc
        jmp short .r
.y:     mov al, [bx+8]
        clc
.r:     pop es
        pop di
        pop si
        pop cx
        pop bx
        ret

; DOS date and time words -> DX=date, AX=time
stamp:  push bx
        push cx
        call gettime
        mov al, ch              ; hour
        xor ah, ah
        mov bx, ax
        mov al, cl
        mov cl, 6
        shl bx, cl
        or bx, ax
        mov cl, 5
        shl bx, cl
        mov al, dh
        shr al, 1
        or bx, ax
        push bx
        mov ax, [year]
        sub ax, 1980
        mov cl, 4
        shl ax, cl
        or al, [month]
        mov cl, 5
        shl ax, cl
        or al, [day]
        mov dx, ax
        pop ax
        pop cx
        pop bx
        ret

f_open:                         ; 0F
        call getfcb
        jc fail
        call isdev
        jc open_file
opendev:                        ; AL = device
        les di, [fcb]
        or al, 0xC0
        mov [es:di+FCB_DEV], al
        xor ax, ax
        mov [es:di+FCB_EXT], ax
        mov [es:di+FCB_SIZE], ax
        mov [es:di+FCB_SIZE+2], ax
        mov [es:di+FCB_FIRST], ax
        mov word [es:di+FCB_RSIZ], 128
        call stamp
        mov [es:di+FCB_DATE], dx
        mov [es:di+FCB_TIME], ax
        mov al, 0
        ret
open_file:
        call loadfat
        xor cx, cx
        mov di, fname
        call find
        jc fail
openent:                        ; SI = directory entry
        les di, [fcb]
        mov al, [drive]
        inc al
        mov [es:di], al
        or al, 0x40             ; clean
        dec al
        mov [es:di+FCB_DEV], al
        mov word [es:di+FCB_EXT], 0
        mov word [es:di+FCB_RSIZ], 128
        mov ax, [si+28]
        mov [es:di+FCB_SIZE], ax
        mov ax, [si+30]
        mov [es:di+FCB_SIZE+2], ax
        mov ax, [si+24]
        mov [es:di+FCB_DATE], ax
        mov ax, [si+22]
        mov [es:di+FCB_TIME], ax
        mov ax, [si+26]
        mov [es:di+FCB_FIRST], ax
        mov al, 0
        ret
fail:   mov al, 0xFF
        ret

f_close:                        ; 10
        call getfcb
        jc fail
        mov al, [es:di+FCB_DEV]
        test al, 0x80
        jnz .ok
        test al, 0x40
        jnz .flush
        mov byte [attr], 6
        call needfat
        xor cx, cx
        mov di, fname
        call find
        jc fail
        les di, [fcb]
        mov ax, [es:di+FCB_FIRST]
        mov [si+26], ax
        mov ax, [es:di+FCB_SIZE]
        mov [si+28], ax
        mov ax, [es:di+FCB_SIZE+2]
        mov [si+30], ax
        mov ax, [es:di+FCB_DATE]
        mov [si+24], ax
        mov ax, [es:di+FCB_TIME]
        mov [si+22], ax
        or byte [es:di+FCB_DEV], 0x40
        call needfat
        call flushfat           ; FAT first, then the entry
        call dirput
        jmp short .ok
.flush: call needfat
        call flushfat
.ok:    mov al, 0
        ret

f_srchfirst:                    ; 11
        call getfcb
        jc nomore
        call loadfat
        call isdev
        jc .file
        push ax
        mov di, devent
        push ds
        pop es
        mov si, fname
        mov cx, 11
        rep movsb
        mov byte [devent+11], 0x40
        mov si, devent
        mov cx, 112
        pop ax
        jmp short found
.file:  xor cx, cx
srch:   mov di, fname
        call find
        jc nomore
found:  les di, [fcb]
        mov [es:di+FCB_SIZE], cx
        les di, [dta]
        cmp byte [extfcb], 0
        je .n
        mov al, 0xFF
        stosb
        xor ax, ax
        stosw
        stosw
        stosb
        mov al, [attr]
        stosb
.n:     mov al, [drive]
        inc al
        stosb
        mov cx, 16
        rep movsw
        mov al, 0
        ret
nomore: les di, [fcb]
        mov word [es:di+FCB_SIZE], 0xFFFF
        mov al, 0xFF
        ret
f_srchnext:                     ; 12
        call getfcb
        jc nomore
        mov cx, [es:di+FCB_SIZE]
        call needfat
        cmp cx, [ndir]
        jae nomore
        inc cx
        jmp srch

f_delete:                       ; 13
        call getfcb
        jc fail
        call loadfat
        mov byte [hit], 0xFF
        xor cx, cx
.l:     mov di, fname
        call find
        jc .e
        test byte [si+11], 1    ; read only
        jnz .n
        mov byte [si], 0xE5
        mov ax, [si+26]
        call freechain
        call dirput
        mov byte [hit], 0
.n:     inc cx
        jmp .l
.e:     call flushfat
        mov al, [hit]
        ret

f_create:                       ; 16
        call getfcb
        jc fail
        call isdev
        jnc opendev
        mov di, fname
        mov cx, 11
.w:     cmp byte [di], '?'
        je fail
        inc di
        loop .w
        call loadfat
        mov al, [attr]
        mov [newattr], al
        mov byte [attr], 6      ; also reuse hidden entries
        mov di, fname
        xor cx, cx
        call find
        jc .new
        test byte [si+11], 1
        jnz fail
        mov ax, [si+26]
        call freechain
        jmp short .fill
.new:   xor cx, cx
.f:     call dirget
        cmp byte [si], 0
        je .fill
        cmp byte [si], 0xE5
        je .fill
        inc cx
        cmp cx, [ndir]
        jb .f
        jmp fail
.fill:  push ds
        pop es
        mov di, si
        mov si, fname
        mov cx, 11
        rep movsb
        mov al, [newattr]
        stosb
        xor ax, ax
        mov cx, 10
        rep stosb
        call stamp
        stosw                   ; time
        mov ax, dx
        stosw                   ; date
        xor ax, ax
        stosw
        stosw
        stosw
        lea si, [di-32]
        call flushfat
        call dirput
        jmp openent

f_rename:                       ; 17
        call getfcb
        jc fail
        lea si, [di+17]
        mov di, newpat
        call copyname
        call loadfat
        mov byte [hit], 0xFF
        xor cx, cx
.l:     mov di, fname
        call find
        jc .e
        xor bx, bx              ; build the new name
.b:     mov al, [newpat+bx]
        cmp al, '?'
        jne .s
        mov al, [si+bx]
.s:     mov [newname+bx], al
        inc bx
        cmp bx, 11
        jb .b
        push cx
        mov al, [attr]
        push ax
        mov byte [attr], 6
        mov di, newname
        xor cx, cx
        call find
        pop ax
        mov [attr], al
        pop cx
        jnc .bad
        call dirget
        push ds
        pop es
        mov di, si
        push si
        mov si, newname
        push cx
        mov cx, 11
        rep movsb
        pop cx
        pop si
        call dirput
        mov byte [hit], 0
        inc cx
        jmp .l
.e:     mov al, [hit]
        ret
.bad:   jmp fail

f_reset:                        ; 0D
        call flush_all
        mov word [fat_valid], 0
        mov al, 0
        ret
f_seldsk:                       ; 0E
        cmp dl, [ndrv]
        jae .r
        mov [curdrv], dl
.r:     mov al, [ndrv]
        ret
f_getdrv:                       ; 19
        mov al, [curdrv]
        ret
f_setdta:                       ; 1A
        mov [dta], dx
        mov cx, [user_ds]
        mov [dta+2], cx
        ret
f_fatinfo:                      ; 1B
        mov dl, 0
f_fatinfodl:                    ; 1C
        mov al, dl
        dec al
        jns .d
        mov al, [curdrv]
.d:     cmp al, [ndrv]
        jae fail
        call setdrv
        call loadfat
        call frame
        mov ax, [fatptr]
        mov [es:bp+F_BX], ax
        mov [es:bp+F_DS], cs
        mov word [es:bp+F_CX], SECSIZ
        mov ax, [maxclus]
        dec ax
        mov [es:bp+F_DX], ax
        mov al, [spc]
        ret

; --- record I/O -------------------------------------------------
; record from extent/CR -> DX:AX
seqrec: les di, [fcb]
        mov ax, [es:di+FCB_EXT]
        mov bx, 128
        mul bx
        mov bl, [es:di+FCB_CR]
        xor bh, bh
        add ax, bx
        adc dx, 0
        ret
; random record field -> DX:AX
rndrec: les di, [fcb]
        mov ax, [es:di+FCB_RR]
        mov dl, [es:di+FCB_RR+2]
        mov dh, [es:di+FCB_RR+3]
        cmp word [es:di+FCB_RSIZ], 64
        jb .r
        xor dh, dh
.r:     ret
; DX:AX -> extent/CR
setseq: les di, [fcb]
        mov bx, ax
        and bl, 127
        mov [es:di+FCB_CR], bl
        mov cx, 7
.s:     shr dx, 1
        rcr ax, 1
        loop .s
        mov [es:di+FCB_EXT], ax
        ret
setrr:  les di, [fcb]
        mov [es:di+FCB_RR], ax
        mov [es:di+FCB_RR+2], dl
        cmp word [es:di+FCB_RSIZ], 64
        jae .r
        mov [es:di+FCB_RR+3], dh
.r:     ret

f_seqread:                      ; 14
        mov byte [iowr], 0
        jmp short seq
f_seqwrite:                     ; 15
        mov byte [iowr], 1
seq:    call getfcb
        jc ioerr
        call seqrec
        mov [rec], ax
        mov [rec+2], dx
        mov cx, 1
        call xfer
        jmp short advance
f_rndread:                      ; 21
        mov byte [iowr], 0
        jmp short rnd
f_rndwrite:                     ; 22
        mov byte [iowr], 1
rnd:    call getfcb
        jc ioerr
        call rndrec
        mov [rec], ax
        mov [rec+2], dx
        call setseq
        mov cx, 1
        jmp xfer
advance:                        ; add CX records to the position
        push ax
        mov ax, [rec]
        mov dx, [rec+2]
        add ax, cx
        adc dx, 0
        mov [rec], ax
        mov [rec+2], dx
        call setseq
        pop ax
        ret
ioerr:  mov al, 1
        ret
f_blkread:                      ; 27
        mov byte [iowr], 0
        jmp short blk
f_blkwrite:                     ; 28
        mov byte [iowr], 1
blk:    push cx
        call getfcb
        pop cx
        jc ioerr
        push cx
        call rndrec
        pop cx
        mov [rec], ax
        mov [rec+2], dx
        call xfer
        call frame
        mov [es:bp+F_CX], cx
        call advance
        push ax
        mov ax, [rec]
        mov dx, [rec+2]
        call setrr
        pop ax
        ret

; rec, CX=count, iowr, fcb -> CX=records done, AL=status
xfer:   les di, [fcb]
        mov byte [status], 0
        mov bx, [es:di+FCB_RSIZ]
        or bx, bx
        jnz .rs
        mov bx, 128
        mov [es:di+FCB_RSIZ], bx
.rs:    mov [rsize], bx
        mov [want], cx
        ; limit to the space left in the DTA segment
        mov ax, [dta]
        neg ax
        xor dx, dx
        cmp word [dta], 0
        jne .room
        mov dx, 1
.room:  cmp dx, bx
        jae .fits
        div bx
        cmp cx, ax
        jbe .fits
        mov cx, ax
        mov byte [status], 2
.fits:  mov ax, cx
        mul bx
        mov [len], ax
        mov [len+2], dx
        mov [want_b], ax
        mov [want_b+2], dx
        mov ax, [dta]
        mov [cur], ax
        mov ax, [dta+2]
        mov [cur+2], ax
        xor ax, ax
        mov [done], ax
        mov [done+2], ax
        test byte [es:di+FCB_DEV], 0x80
        jnz devio
        mov ax, [rec]
        mul bx
        mov [pos], ax
        mov [pos+2], dx
        mov ax, [rec+2]
        mul bx
        add [pos+2], ax
        call needfat
        cmp byte [iowr], 0
        jne dowrite
        ; --- read ---
        mov ax, [es:di+FCB_SIZE]
        mov dx, [es:di+FCB_SIZE+2]
        sub ax, [pos]
        sbb dx, [pos+2]
        jc .eof
        mov bx, ax
        or bx, dx
        jz .eof
        or dx, dx
        jnz .l0
        cmp word [len+2], 0
        jne .clip
        cmp ax, [len]
        jae .l0
.clip:  mov [len], ax
        mov word [len+2], 0
        jmp short .l0
.eof:   xor cx, cx
        mov al, 1
        ret
.l0:
.l:     call chunk              ; BX=cluster index, SI=offset, CX=bytes
        jcxz .end
        call map_read
        jc .end
        cmp cx, SECSIZ
        jne .part
        les bx, [cur]
        mov al, [drive]
        mov ah, 2
        call disk_io
        jmp short .adv
.part:  mov bx, secbuf
        mov ah, 2
        call kdisk
        push cx
        add si, secbuf
        les di, [cur]
        rep movsb
        pop cx
.adv:   call step
        jmp .l
.end:   jmp iodone
; --- write ---
dowrite:
        and byte [es:di+FCB_DEV], 0xBF
        call stamp
        les di, [fcb]
        mov [es:di+FCB_DATE], dx
        mov [es:di+FCB_TIME], ax
        cmp word [want], 0
        je setsize
.l:     call chunk
        or cx, cx
        jnz .w0
        jmp .end
.w0:    call map_write
        jc .end
        cmp cx, SECSIZ
        jne .part
        les bx, [cur]
        mov al, [drive]
        mov ah, 3
        call disk_io
        jmp short .adv
.part:  les di, [fcb]           ; keep old data if inside the file
        mov ax, [pos]
        and ax, 0xFE00
        mov bx, [pos+2]
        cmp bx, [es:di+FCB_SIZE+2]
        ja .zero
        jb .old
        cmp ax, [es:di+FCB_SIZE]
        jae .zero
.old:   mov bx, secbuf
        mov ah, 2
        call kdisk
        jmp short .merge
.zero:  push cx
        push ds
        pop es
        mov di, secbuf
        mov cx, 256
        xor ax, ax
        rep stosw
        pop cx
.merge: push cx
        push si
        lea di, [si+secbuf]
        push ds
        pop es
        lds si, [cur]
        rep movsb
        push cs
        pop ds
        pop si
        pop cx
        mov bx, secbuf
        mov ah, 3
        call kdisk
.adv:   call step
        les di, [fcb]           ; grow the file
        mov ax, [pos]
        mov dx, [pos+2]
        cmp dx, [es:di+FCB_SIZE+2]
        ja .grow
        jb .l
        cmp ax, [es:di+FCB_SIZE]
        jbe .l
.grow:  mov [es:di+FCB_SIZE], ax
        mov [es:di+FCB_SIZE+2], dx
        jmp .l
.end:   jmp iodone

; BX=sector index in file -> DX=LBA, CF=1 none / disk full
map_read:
        mov word [mapfn], cluster_at
        jmp short mapsec
map_write:
        mov word [mapfn], cluster_alloc
mapsec: push bx
        mov byte [secoff], 0
        cmp byte [spc], 2
        jne .c
        mov al, bl
        and al, 1
        mov [secoff], al
        shr bx, 1
.c:     call [mapfn]
        jc .r
        cmp byte [spc], 2
        je .ds
        add ax, 5
        jmp short .d
.ds:    shl ax, 1
        add ax, 6
        add al, [secoff]
        adc ah, 0
.d:     mov dx, ax
        clc
.r:     pop bx
        ret

; next piece: BX=sector index in file, SI=offset, CX=bytes (0 = finished)
chunk:  mov ax, [pos]
        mov dx, [pos+2]
        mov si, ax
        and si, 511
        mov cx, 9
.s:     shr dx, 1
        rcr ax, 1
        loop .s
        mov bx, ax
        mov cx, SECSIZ
        sub cx, si
        cmp word [len+2], 0
        jne .r
        cmp cx, [len]
        jbe .r
        mov cx, [len]
.r:     ret
step:   add [pos], cx
        adc word [pos+2], 0
        add [cur], cx
        add [done], cx
        adc word [done+2], 0
        sub [len], cx
        sbb word [len+2], 0
        ret

; bytes done -> records, pad a partial read record, status
iodone: mov ax, [done]
        mov dx, [done+2]
        div word [rsize]
        mov cx, ax
        mov ax, [done]
        cmp ax, [want_b]
        jne .short
        mov ax, [done+2]
        cmp ax, [want_b+2]
        jne .short
        mov al, [status]
        ret
.short: cmp byte [iowr], 0
        jne .one
        or dx, dx
        jz .one
        push cx
        mov cx, [rsize]
        sub cx, dx
        les di, [cur]
        xor al, al
        rep stosb
        pop cx
        inc cx
        mov al, 3
        ret
.one:   mov al, 1
        ret

; block write with CX=0: make the file exactly [pos] bytes long
setsize:
        mov ax, [pos]
        mov dx, [pos+2]
        add ax, 511
        adc dx, 0
        mov cx, 9
.s:     shr dx, 1
        rcr ax, 1
        loop .s
        mov bx, ax              ; clusters wanted
        or dx, dx
        jnz .full
        cmp byte [spc], 2
        jne .s1
        inc bx
        shr bx, 1
.s1:    mov ax, [maxclus]
        dec ax
        cmp bx, ax
        ja .full
        les di, [fcb]
        or bx, bx
        jnz .some
        mov ax, [es:di+FCB_FIRST]
        call freechain
        les di, [fcb]
        mov word [es:di+FCB_FIRST], 0
        jmp short .set
.some:  dec bx
        call cluster_alloc
        jc .full
        push ax
        call fatget
        call freechain
        pop ax
        mov dx, 0x0FFF
        call fatset
.set:   les di, [fcb]
        mov ax, [pos]
        mov [es:di+FCB_SIZE], ax
        mov ax, [pos+2]
        mov [es:di+FCB_SIZE+2], ax
        xor cx, cx
        mov al, 0
        ret
.full:  xor cx, cx
        mov al, 1
        ret

; BX=index -> AX=cluster, CF=1 past end of chain
cluster_at:
        push bx
        push di
        push es
        les di, [fcb]
        mov ax, [es:di+FCB_FIRST]
.l:     call valid
        jc .r
        or bx, bx
        jz .r
        call fatget
        dec bx
        jmp .l
.r:     pop es
        pop di
        pop bx
        ret
; like cluster_at but extends the chain. CF=1 disk full
cluster_alloc:
        push bx
        push dx
        push di
        push es
        les di, [fcb]
        mov ax, [es:di+FCB_FIRST]
        call valid
        jnc .l
        call alloc
        jc .r
        mov [es:di+FCB_FIRST], ax
.l:     or bx, bx
        jz .ok
        mov dx, ax
        call fatget
        call valid
        jnc .n
        call alloc
        jc .r
        xchg ax, dx
        call fatset
        xchg ax, dx
.n:     dec bx
        jmp .l
.ok:    clc
.r:     pop es
        pop di
        pop dx
        pop bx
        ret

; --- character devices through FCBs -----------------------------
devio:  mov al, [es:di+FCB_DEV]
        and al, 0x1F
        mov [devno], al
        mov cx, [len]
        cmp word [len+2], 0
        je .c
        mov cx, 0xFFFF
.c:     les di, [cur]
        or cx, cx
        jnz .go
        jmp .end
.go:
        cmp byte [iowr], 0
        jne .wr
        cmp byte [devno], 1
        je .aux
        cmp byte [devno], 0
        jne .end                ; NUL, PRN: end of file
        ; CON: edited lines, handed out piece by piece
.con:   cmp byte [conpos], 0
        jne .copy
        mov byte [conline], 128
        mov byte [conline+1], 0
        push cx
        push es
        push di
        push ds
        pop es
        mov di, conline
        call readline
        pop di
        pop es
        pop cx
        mov al, 10
        call conout
        mov byte [conpos], 1
        cmp byte [conline+2], 0x1A
        jne .copy
        mov byte [conpos], 0
        mov al, 0x1A
        stosb
        inc word [done]
        les di, [fcb]
        and byte [es:di+FCB_DEV], 0xBF
        jmp short .end
.copy:  mov bl, [conpos]
        xor bh, bh
        dec bx
        mov al, [conline+1]
        xor ah, ah
        cmp bx, ax
        ja .lf
        mov al, [conline+bx+2]  ; includes the CR
        stosb
        inc word [done]
        inc byte [conpos]
        loop .copy
        jmp short .end
.lf:    mov al, 10
        stosb
        inc word [done]
        mov byte [conpos], 0
        loop .more              ; like DOS 1.x: read lines until ^Z
        jmp short .end
.more:  jmp .con
.aux:   call bios_auxin
        stosb
        inc word [done]
        cmp al, 0x1A
        je .end
        loop .aux
        jmp short .end
.wr:    mov al, [es:di]
        inc di
        inc word [done]
        cmp al, 0x1A
        je .eofw
        mov bl, [devno]
        cmp bl, 0
        jne .w1
        call conout
        jmp short .w3
.w1:    cmp bl, 1
        jne .w2
        call bios_auxout
        jmp short .w3
.w2:    cmp bl, 2
        jne .w3
        call bios_print
.w3:    loop .wr
.eofw:  mov ax, [want_b]        ; a write always reports success
        mov [done], ax
        mov ax, [want_b+2]
        mov [done+2], ax
        xor di, di
.end:   mov ax, [done]
        add [cur], ax
        jmp iodone

f_filesize:                     ; 23
        call getfcb
        jc fail
        mov byte [attr], 6
        call loadfat
        xor cx, cx
        mov di, fname
        call find
        jc fail
        les di, [fcb]
        mov cx, [es:di+FCB_RSIZ]
        or cx, cx
        jnz .r
        mov cx, 128
.r:     xor dx, dx
        mov ax, [si+30]
        div cx
        mov bx, ax
        mov ax, [si+28]
        div cx
        or dx, dx
        jz .e
        add ax, 1
        adc bx, 0
.e:     mov [es:di+FCB_RR], ax
        mov [es:di+FCB_RR+2], bl
        cmp cx, 64
        jae .ok
        mov [es:di+FCB_RR+3], bh
.ok:    mov al, 0
        ret
f_setrr:                        ; 24
        call getfcb
        call seqrec
        jmp setrr

; --- 29: parse DS:SI into FCB at ES:DI, AL=flags ----------------
f_parse:
        mov bl, al              ; flags
        call frame
        mov di, [es:bp+10]      ; user DI
        mov es, [es:bp+16]      ; user ES
        mov ds, [cs:user_ds]
        xor dl, dl              ; result
        test bl, 1
        jz .sk
        call .blanks
        lodsb
        call .issep
        je .sk
        dec si
.sk:    call .blanks
        xor dh, dh              ; drive
        lodsb
        call .letter
        jz .nodrv
        cmp byte [si], ':'
        jne .nodrv
        inc si
        sub al, '@'
        mov dh, al
        jbe .bad
        cmp al, [cs:ndrv]
        jbe .dr
.bad:   mov dl, 0xFF
.dr:    mov [es:di], dh
        jmp short .name
.nodrv: dec si
        test bl, 2
        jnz .name
        mov byte [es:di], 0
.name:  inc di
        mov cx, 8
        test bl, 4
        jz .n1
        mov al, [si]
        call .letter
        jnz .n1
        add di, 8
        jmp short .ext
.n1:    call .word
.ext:   mov cx, 3
        cmp byte [si], '.'
        jne .noext
        inc si
        call .word
        jmp short .tail
.noext: test bl, 8
        jnz .skx
        mov al, ' '
        rep stosb
        jmp short .tail
.skx:   add di, 3
.tail:  xor ax, ax
        stosw
        stosw
        push cs
        pop ds
        call frame
        mov [es:bp+F_SI], si
        mov al, dl
        ret
.word:  lodsb                   ; CX chars into ES:DI, blank filled
        call .letter
        jz .fill
        jcxz .word
        cmp al, '*'
        jne .ns
        or dl, 1
        mov al, '?'
        rep stosb
        jmp .word
.ns:    cmp al, '?'
        jne .st
        or dl, 1
.st:    stosb
        dec cx
        jmp .word
.fill:  dec si
        mov al, ' '
        rep stosb
        ret
.blanks: lodsb
        cmp al, ' '
        je .blanks
        cmp al, 9
        je .blanks
        dec si
        ret
; upper-case AL; ZF=1 if it ends a name
.letter: and al, 0x7F
        cmp al, 'a'
        jb .t
        cmp al, 'z'
        ja .t
        sub al, 32
.t:     cmp al, ' '
        jbe .yes
        cmp al, '.'
        je .r
        cmp al, '"'
        je .r
        cmp al, '/'
        je .r
        cmp al, '['
        je .r
        cmp al, ']'
        je .r
.issep: cmp al, ':'
        je .r
        cmp al, '+'
        je .r
        cmp al, '='
        je .r
        cmp al, ';'
        je .r
        cmp al, ','
.r:     ret
.yes:   cmp al, al
        ret

; --- INT 25h / 26h ----------------------------------------------
int25:  sti
        cld
        push bp
        mov bp, 0x0200
        jmp short abs_int
int26:  sti
        cld
        push bp
        mov bp, 0x0300
abs_int:
        push cx
        call abs_rw
        pop cx
        pop bp
        retf                    ; flags stay on the stack
