; ===== IO system: far-callable jump table (86-DOS 1.25 order) =====
        jmp near init
        jmp near io_status
        jmp near io_inp
        jmp near io_outp
        jmp near io_print
        jmp near io_auxin
        jmp near io_auxout
        jmp near io_read
        jmp near io_write
        jmp near io_dskchg
        jmp near io_stub        ; SETDATE
        jmp near io_stub        ; SETTIME
        jmp near io_stub        ; FLUSH
        jmp near io_stub        ; MAPDEV

io_stub:   retf
io_status: push ds
        push cs
        pop ds
        call keyready
        pop ds
        retf
io_inp: push ds
        push cs
        pop ds
        call getkey
        pop ds
        retf
io_outp: call bios_out
        retf
io_print: call bios_print
        retf
io_auxin: call bios_auxin
        retf
io_auxout: call bios_auxout
        retf
io_dskchg: xor ah, ah           ; unknown
        clc
        retf
io_read: push bp
        mov bp, 0x0200
        jmp short io_rw
io_write: push bp
        mov bp, 0x0300
io_rw:  call abs_rw
        pop bp
        retf

; AL=drive CX=count DX=sector DS:BX=buffer BP=200h/300h
; returns CF, AL=DOS error code, CX=sectors not done
abs_rw: push es
        push bx
        push dx
        push si
        mov si, ax
        mov ax, ds
        mov es, ax
        clc
        jcxz .done
        push es
        push bx
        push dx
        push cs
        pop es
        mov bx, secbuf
        mov ax, si
        mov ah, 2
        mov dx, 1
        call disk_raw
        pop dx
        pop bx
        pop es
.loop:  mov ax, si
        and ax, 0x00FF          ; drive
        or ax, bp               ; operation
        call disk_raw
        jc .bad
        inc dx
        mov ax, es
        add ax, 32
        mov es, ax
        loop .loop
        clc
        jmp short .done
.bad:   call maperr             ; AL=DOS code
        stc
.done:  pushf
        push ax
        push ds
        push cs
        pop ds
        mov byte [fat_valid], 0
        mov byte [fat_valid+1], 0
        mov word [dirsec], 0xFFFF
        pop ds
        pop ax
        popf
        pop si
        pop dx
        pop bx
        pop es
        ret

bios_out: push ax
        push bx
        push bp
        mov ah, 0x0E
        mov bx, 7
        int 0x10
        pop bp
        pop bx
        pop ax
        ret
bios_print: push ax
        push dx
        mov ah, 0
        xor dx, dx
        int 0x17
        pop dx
        pop ax
        ret
bios_auxin: push dx
        push ax
        mov ah, 2
        xor dx, dx
        int 0x14
        pop dx                  ; keep caller AH
        mov ah, dh
        pop dx
        ret
bios_auxout: push ax
        push dx
        mov ah, 1
        xor dx, dx
        int 0x14
        pop dx
        pop ax
        ret

; ZF=1: no key.  Else AL=next char (not consumed). DS=CS
keyready:
        cmp byte [cs:brkflag], 0
        jne .brk
        cmp byte [cs:haspend], 0
        jne .pend
        push ax
        mov ah, 1
        int 0x16
        jz .none
        cmp al, 0xE0
        jne .ext
        xor al, al
.ext:   mov [cs:peekch], al
        pop ax
        mov al, [cs:peekch]
        cmp al, al
        jmp short .nz
.none:  pop ax
        ret
.brk:   mov al, 3
        jmp short .nz
.pend:  mov al, [cs:pend]
.nz:    push ax
        mov al, 1
        or al, al
        pop ax
        ret

; wait for a key, AL=char. Extended keys: 0 then scan code
getkey: cmp byte [cs:brkflag], 0
        je .nobrk
        mov byte [cs:brkflag], 0
        push ax
        mov ah, 1
        int 0x16
        jz .e
        xor ah, ah
        int 0x16                ; drop the 0000 the BIOS queued
.e:     pop ax
        mov al, 3
        ret
.nobrk: cmp byte [cs:haspend], 0
        je .read
        mov byte [cs:haspend], 0
        mov al, [cs:pend]
        ret
.read:  push bx
        mov bl, ah
        xor ah, ah
        int 0x16
        cmp al, 0xE0
        je .x
        or al, al
        jnz .done
.x:     mov [cs:pend], ah
        mov byte [cs:haspend], 1
        xor al, al
.done:  mov ah, bl
        pop bx
        ret

int1b:  mov byte [cs:brkflag], 1
        iret
