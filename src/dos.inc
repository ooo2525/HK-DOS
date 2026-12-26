; ===== DOS dispatcher, console, date/time, process =====
; user register frame on the caller's stack
F_AX equ 0
F_BX equ 2
F_CX equ 4
F_DX equ 6
F_SI equ 8
F_DS equ 14
F_CS equ 20
F_FL equ 22
MAXFN equ 0x2E

int20:  xor ah, ah
        jmp short dos_entry
int21:  cmp ah, MAXFN
        jbe dos_entry
        mov al, 0
        iret
call5:  pop ax                  ; offset from PSP:5 far call
        pop ax                  ; PSP segment
        pop word [cs:temp]      ; caller's near return
        pushf
        cli
        push ax
        push word [cs:temp]
        cmp cl, 0x24
        jbe .ok
        mov al, 0
        iret
.ok:    mov ah, cl
dos_entry:
        push es
        push ds
        push bp
        push di
        push si
        push dx
        push cx
        push bx
        push ax
        mov [cs:user_ds], ds
        mov [cs:user_sp], sp
        mov [cs:user_ss], ss
        mov bx, cs
        cli
        mov ss, bx
        mov sp, iostack
        cmp ah, 12
        jbe .st
        mov sp, dskstack
.st:    sti
        cld
        mov ds, bx
        mov es, bx
        cmp ah, 12
        jbe .go
        mov word [dirsec], 0xFFFF
.go:    mov bl, ah
        xor bh, bh
        shl bx, 1
        call [fntab+bx]
dos_exit:
        cli
        mov ss, [cs:user_ss]
        mov sp, [cs:user_sp]
        mov bp, sp
        mov [bp+F_AX], al
        pop ax
        pop bx
        pop cx
        pop dx
        pop si
        pop di
        pop bp
        pop ds
        pop es
        iret

; ES:BP -> user frame
frame:  les bp, [user_sp]
        ret

f_none: mov al, 0
        ret

; --- terminate -------------------------------------------------
f_term: call frame
        mov ax, [es:bp+F_CS]
terminate:                      ; AX = PSP segment
        push cs
        pop ds
        push ax
        call flush_all
        pop ax
        mov ds, ax
        xor ax, ax
        mov es, ax
        mov si, 0x0A
        mov di, 0x22*4
        mov cx, 6
        cld
        rep movsw
        push cs
        pop ds
leave22:                        ; jump to the current INT 22h address
        xor ax, ax
        mov es, ax
        mov byte [conpos], 0
        mov ax, [es:0x22*4]
        mov [exitv], ax
        mov ax, [es:0x22*4+2]
        mov [exitv+2], ax
        cli
        mov ss, [user_ss]
        mov sp, [user_sp]
        pop ax
        pop bx
        pop cx
        pop dx
        pop si
        pop di
        pop bp
        pop ds
        pop es
        sti
        jmp far [cs:exitv]

int27:  xor ah, ah              ; default; COMMAND.COM installs its own
        jmp dos_entry

int0:   push ax
        push si
        push ds
        push cs
        pop ds
        mov si, m_div
        call puts
        pop ds
        pop si
        pop ax
        xor ah, ah
        jmp dos_entry

int23:
iret_:  iret
int24_default:
        push si
        push ds
        push cs
        pop ds
        mov si, m_derr
        call puts
.h:     hlt
        jmp .h

; --- Ctrl-C: run INT 23h with user registers, then redo the call
ctrlc:  push cs
        pop ds
        mov al, 3
        call conout
        call crlf
        mov byte [haspend], 0
        cli
        mov ss, [user_ss]
        mov sp, [user_sp]
        pop ax
        pop bx
        pop cx
        pop dx
        pop si
        pop di
        pop bp
        pop ds
        pop es
        sti
        int 0x23
        cmp ah, MAXFN
        jbe dos_entry
        iret

; --- console ----------------------------------------------------
; AL out with tab expansion, column tracking, printer echo
conout: push ax
        push bx
        push cx
        push dx
        cmp al, 9
        jne .nt
.tab:   mov al, ' '
        call conout
        test byte [cs:col], 7
        jnz .tab
        jmp short .ret
.nt:    cmp al, 3
        jne .n3
        mov al, '^'
        call conout
        mov al, 'C'
.n3:    cmp al, 8
        jne .nbs
        cmp byte [cs:col], 0
        je .emit
        dec byte [cs:col]
        push ax
        mov ah, 3
        xor bh, bh
        int 0x10
        pop ax
        or dl, dl
        jnz .emit
        or dh, dh
        jz .ret
        dec dh
        mov dl, 79
        mov ah, 2
        int 0x10
        jmp short .ret
.nbs:   cmp al, 13
        jne .ncr
        mov byte [cs:col], 0
        jmp short .emit
.ncr:   cmp al, 32
        jb .emit
        inc byte [cs:col]
.emit:  call bios_out
        cmp byte [cs:echoprn], 0
        je .ret
        call bios_print
.ret:   pop dx
        pop cx
        pop bx
        pop ax
        ret

crlf:   mov al, 13
        call conout
        mov al, 10
        jmp conout

; zero-terminated DS:SI
puts:   push ax
.l:     lodsb
        or al, al
        jz .e
        call conout
        jmp .l
.e:     pop ax
        ret

; ^S pauses, ^C breaks
chkbrk: call keyready
        jz .r
        cmp al, 0x13
        jne .nc
        call getkey
        call getkey
.nc:    cmp al, 3
        jne .r
        call getkey
        jmp ctrlc
.r:     ret

; wait for a key with ^C check
inchk:  call getkey
        cmp al, 3
        je ctrlc
        cmp al, 0x13
        jne .p
        call getkey
        jmp inchk
.p:     cmp al, 0x10
        jne .n
        mov byte [echoprn], 1
        jmp inchk
.n:     cmp al, 0x0E
        jne .r
        mov byte [echoprn], 0
        jmp inchk
.r:     ret

f_conin:                        ; 1
        call inchk
        call conout
        ret
f_conout:                       ; 2
        mov al, dl
        call conout
        jmp chkbrk
f_auxin:                        ; 3
        call chkbrk
        jmp bios_auxin
f_auxout:                       ; 4
        call chkbrk
        mov al, dl
        jmp bios_auxout
f_list:                         ; 5
        call chkbrk
        mov al, dl
        jmp bios_print
f_rawio:                        ; 6
        mov al, dl
        cmp al, 0xFF
        jne .out
        call frame
        call keyready
        jz .none
        call getkey
        and byte [es:bp+F_FL], 0xBF
        ret
.none:  or byte [es:bp+F_FL], 0x40
        mov al, 0
        ret
.out:   jmp conout
f_rawin:                        ; 7
        jmp getkey
f_in:                           ; 8
        jmp inchk
f_print:                        ; 9
        mov es, [user_ds]
        mov si, dx
.l:     mov al, [es:si]
        inc si
        cmp al, '$'
        je .r
        call conout
        jmp .l
.r:     jmp chkbrk
f_bufin:                        ; 10
        mov es, [user_ds]
        mov di, dx
        jmp readline
f_constat:                      ; 11
        call chkbrk
        call keyready
        mov al, 0
        jz .r
        mov al, 0xFF
.r:     ret
f_flush:                        ; 12
        push ax
        mov byte [haspend], 0
        mov byte [brkflag], 0
.l:     mov ah, 1
        int 0x16
        jz .e
        xor ah, ah
        int 0x16
        jmp .l
.e:     pop ax
        cmp al, 1
        je .do
        cmp al, 6
        je .do
        cmp al, 7
        je .do
        cmp al, 8
        je .do
        cmp al, 10
        je .do
        mov al, 0
        ret
.do:    mov bl, al
        xor bh, bh
        shl bx, 1
        mov ah, al
        jmp [fntab+bx]

; --- line editor, ES:DI = [max][len][chars..CR] -----------------
readline:
        mov al, [es:di]
        or al, al
        jnz .ok
        ret
.ok:    mov [rl_max], al
        mov bl, [es:di+1]
        xor bh, bh
        cmp bl, al
        jae .notmpl
        cmp byte [es:di+bx+2], 13
        je .tmpl
.notmpl: xor bx, bx
.tmpl:  mov [rl_tlen], bl
        mov cx, bx
        xor bx, bx
        jcxz .start
.cp:    mov al, [es:di+bx+2]
        mov [rl_tmpl+bx], al
        inc bx
        loop .cp
.start: mov al, [col]
        mov [rl_col], al
        mov byte [rl_len], 0
        mov byte [rl_tpos], 0
        mov byte [rl_ins], 0
.key:   call getkey
        cmp al, 3
        je ctrlc
        cmp al, 13
        je .cr
        cmp al, 8
        je .bs
        cmp al, 0x7F
        je .bs
        cmp al, 27
        je .esc
        cmp al, 10
        je .lf
        cmp al, 0x10
        je .pon
        cmp al, 0x0E
        je .poff
        or al, al
        jz .ext
        call .add
        jmp .key
.pon:   mov byte [echoprn], 1
        jmp .key
.poff:  mov byte [echoprn], 0
        jmp .key
.lf:    call crlf
        jmp .key
.ext:   call getkey             ; scan code
        cmp al, 0x3B            ; F1
        je .f1
        cmp al, 0x4D            ; right
        je .f1
        cmp al, 0x4B            ; left
        je .bs
        cmp al, 0x3D            ; F3
        je .f3
        cmp al, 0x3C            ; F2
        je .f2
        cmp al, 0x3E            ; F4
        je .f4
        cmp al, 0x3F            ; F5
        je .f5
        cmp al, 0x40            ; F6
        je .f6
        cmp al, 0x52            ; Ins
        je .ins
        cmp al, 0x53            ; Del
        jne .key
        mov al, [rl_tpos]
        cmp al, [rl_tlen]
        jae .key
        inc byte [rl_tpos]
        jmp .key
.ins:   xor byte [rl_ins], 1
        jmp .key
.f6:    mov al, 0x1A
        call .add
        jmp .key
.f1:    call .copy1
        jmp .key
.f3:    call .copy1
        jnc .f3
        jmp .key
.f2:    call .find
        jc .key
.f2l:   cmp [rl_tpos], cl
        jae .key
        call .copy1
        jmp .f2l
.f4:    call .find
        jc .key
        mov [rl_tpos], cl
        jmp .key
.f5:    mov al, '@'
        call conout
        mov bl, [rl_len]
        mov [rl_tlen], bl
        xor bh, bh
        or bx, bx
        jz .restart
.f5c:   dec bx
        mov al, [rl_line+bx]
        mov [rl_tmpl+bx], al
        jnz .f5c
        jmp short .restart
.esc:   mov al, '\'
        call conout
.restart:
        call crlf
.pad:   mov al, [col]
        cmp al, [rl_col]
        jae .rs
        mov al, ' '
        call conout
        jmp .pad
.rs:    mov byte [rl_len], 0
        mov byte [rl_tpos], 0
        mov byte [rl_ins], 0
        jmp .key
.bs:    cmp byte [rl_len], 0
        je .key
        dec byte [rl_len]
        cmp byte [rl_tpos], 0
        je .bsc
        cmp byte [rl_ins], 0
        jne .bsc
        dec byte [rl_tpos]
.bsc:   mov dl, [rl_col]        ; column after the remaining chars
        xor bx, bx
        mov cl, [rl_len]
        xor ch, ch
        jcxz .era
.cc:    mov al, [rl_line+bx]
        inc bx
        cmp al, 9
        jne .c1
        or dl, 7
        jmp short .c2
.c1:    cmp al, 32
        jae .c2
        inc dl
.c2:    inc dl
        loop .cc
.era:   cmp [col], dl
        jbe .key
        mov al, 8
        call conout
        mov al, ' '
        call conout
        mov al, 8
        call conout
        jmp .era
.cr:    call conout             ; echo CR
        mov bl, [rl_len]
        xor bh, bh
        mov [es:di+1], bl
        mov byte [es:di+bx+2], 13
        or bx, bx
        jz .done
.st:    dec bx
        mov al, [rl_line+bx]
        mov [es:di+bx+2], al
        jnz .st
.done:  ret
; append AL if room, echo it
.add:   mov bl, [rl_len]
        xor bh, bh
        mov ah, bl
        inc ah
        cmp ah, [rl_max]
        jae .full
        mov [rl_line+bx], al
        inc byte [rl_len]
        cmp al, 9
        je .e1
        cmp al, 32
        jae .e1
        push ax
        mov al, '^'
        call conout
        pop ax
        add al, 64
.e1:    call conout
        mov al, [rl_tpos]
        cmp al, [rl_tlen]
        jae .ar
        cmp byte [rl_ins], 0
        jne .ar
        inc byte [rl_tpos]
.ar:    ret
.full:  mov al, 7
        jmp conout
; copy one template char; CF=1 if none left
.copy1: mov bl, [rl_tpos]
        cmp bl, [rl_tlen]
        jae .none
        xor bh, bh
        mov al, [rl_len]
        inc al
        cmp al, [rl_max]
        jae .none
        mov al, [rl_tmpl+bx]
        mov ah, [rl_ins]
        push ax
        mov byte [rl_ins], 0
        call .add
        pop ax
        mov [rl_ins], ah
        clc
        ret
.none:  stc
        ret
; next key, find it in template after tpos: CL=index
.find:  call getkey
        mov cl, [rl_tpos]
        xor ch, ch
.fl:    inc cx
        cmp cl, [rl_tlen]
        jae .none
        mov bx, cx
        cmp [rl_tmpl+bx], al
        jne .fl
        clc
        ret

; --- date / time ------------------------------------------------
; CX:DX = ticks; advances the date after midnight
ticks:  push ax
        xor ah, ah
        int 0x1A
        or al, al
        jz .r
        call nextday
.r:     pop ax
        ret
nextday: push ax
        push bx
        call monlen
        inc byte [day]
        cmp [day], al
        jbe .r
        mov byte [day], 1
        inc byte [month]
        cmp byte [month], 12
        jbe .r
        mov byte [month], 1
        inc word [year]
.r:     pop bx
        pop ax
        ret
; AL = days in [month] of [year]
monlen: mov bl, [month]
        xor bh, bh
        mov al, [mdays+bx-1]
        cmp bl, 2
        jne .r
        test byte [year], 3
        jnz .r
        inc al
.r:     ret
; CH=hour CL=min DH=sec DL=1/100
gettime: push ax
        push bx
        push si
        call ticks
        mov si, cx              ; hs = ticks*5 + ticks*32281/65536
        mov bx, dx
        mov ax, dx
        mov cx, 32281
        mul cx
        push dx
        mov ax, si
        mul cx
        pop cx
        add ax, cx
        adc dx, 0
        mov cx, 5
.m:     add ax, bx
        adc dx, si
        loop .m
        mov cx, 6000
        div cx                  ; ax=minutes dx=hs
        mov bx, ax
        mov ax, dx
        mov cl, 100
        div cl                  ; al=sec ah=hs
        mov dh, al
        mov dl, ah
        mov ax, bx
        mov cl, 60
        div cl
        mov ch, al
        mov cl, ah
        pop si
        pop bx
        pop ax
        ret
f_getdate:                      ; 2A
        call ticks
        call frame
        mov ax, [year]
        mov [es:bp+F_CX], ax
        mov al, [day]
        mov ah, [month]
        mov [es:bp+F_DX], ax
        ; weekday: 1 Jan 1980 was a Tuesday
        mov ax, [year]
        sub ax, 1980
        mov bx, ax
        mov cx, 365
        mul cx
        add bx, 3
        shr bx, 1
        shr bx, 1
        add ax, bx              ; leap days before this year
        mov cl, [month]
        xor ch, ch
        dec cx
        xor bx, bx
        jcxz .d
.m:     mov dl, [mdays+bx]
        xor dh, dh
        add ax, dx
        inc bx
        loop .m
.d:     cmp byte [month], 2
        jbe .nl
        test byte [year], 3
        jnz .nl
        inc ax
.nl:    mov bl, [day]
        xor bh, bh
        add ax, bx
        inc ax                  ; -1 (day) +2 (Tuesday)
        xor dx, dx
        mov cx, 7
        div cx
        mov al, dl
        ret
f_setdate:                      ; 2B
        cmp cx, 1980
        jb .bad
        cmp cx, 2099
        ja .bad
        or dh, dh
        jz .bad
        cmp dh, 12
        ja .bad
        or dl, dl
        jz .bad
        push word [year]
        push word [day]         ; day, month
        mov [year], cx
        mov [month], dh
        call monlen
        cmp dl, al
        ja .undo
        mov [day], dl
        add sp, 4
        mov al, 0
        ret
.undo:  pop word [day]
        pop word [year]
.bad:   mov al, 0xFF
        ret
f_gettime:                      ; 2C
        call gettime
        call frame
        mov [es:bp+F_CX], cx
        mov [es:bp+F_DX], dx
        mov al, 0
        ret
f_settime:                      ; 2D
        cmp ch, 23
        ja .bad
        cmp cl, 59
        ja .bad
        cmp dh, 59
        ja .bad
        cmp dl, 99
        ja .bad
        mov bx, dx
        mov al, 60
        mul ch
        xor ch, ch
        add ax, cx
        mov cx, 6000
        mul cx                  ; dx:ax
        mov si, ax
        mov di, dx
        mov al, 100
        mul bh
        xor bh, bh
        add ax, bx
        add si, ax
        adc di, 0
        mov cx, 11932
        mov ax, si
        mul cx
        mov bx, dx
        mov ax, di
        mul cx
        add ax, bx
        adc dx, 0
        mov cx, dx
        mov dx, ax
        mov ah, 1
        int 0x1A
        mov al, 0
        ret
.bad:   mov al, 0xFF
        ret
f_verify:                       ; 2E
        and al, 1
        mov [verify], al
        ret

; --- vectors and program segments -------------------------------
f_setvect:                      ; 25
        xor bx, bx
        mov es, bx
        mov bl, al
        shl bx, 1
        shl bx, 1
        mov [es:bx], dx
        mov cx, [user_ds]
        mov [es:bx+2], cx
        ret
f_newpsp:                       ; 26
        push ax
        call frame
        mov ds, [es:bp+F_CS]
        mov es, dx
        xor si, si
        xor di, di
        mov cx, 0x80
        rep movsw
        mov ax, [2]
        push cs
        pop ds
        call setpsp
        pop ax
        ret
; AX = top of memory (segment), DX = PSP segment
setpsp: push ds
        mov es, dx
        xor cx, cx
        mov ds, cx
        mov si, 0x22*4
        mov di, 0x0A
        mov cx, 6
        rep movsw
        mov [es:2], ax
        sub ax, dx
        cmp ax, 0x0FFF
        jbe .d
        mov ax, 0x0FFF
.d:     mov bx, 0x0C
        sub bx, ax
        mov cl, 4
        shl ax, cl
        mov [es:6], ax
        mov [es:8], bx
        mov word [es:0], 0x20CD
        mov byte [es:5], 0x9A
        pop ds
        ret
