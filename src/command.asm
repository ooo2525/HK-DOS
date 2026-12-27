; HK-DOS COMMAND.COM - PC DOS 1.0 style command interpreter
; build: nasm -f bin command.asm -o COMMAND.COM
        cpu 8086
        org 0x100
BUFSIZE equ 0x4000
%macro DOS 1
        mov ah, %1
        int 0x21
%endmacro
%macro SAY 1
        mov dx, %1
        DOS 9
%endmacro

start:  mov sp, stack_top
        cld
        mov ax, [2]
        mov [memtop], ax
        mov ax, cs
        add ax, (resident_end - start + 0x100 + 15) / 16
        mov [loadseg], ax
                                ; remember INT 20h (no AH=35h in 1.x)
        xor ax, ax
        mov es, ax
        mov ax, [es:0x80]
        mov [old20], ax
        mov ax, [es:0x82]
        mov [old20+2], ax
        push cs
        pop es
        mov dx, back
        mov ax, 0x2522
        int 0x21
        mov dx, ctrlc
        mov ax, 0x2523
        int 0x21
        mov dx, crit
        mov ax, 0x2524
        int 0x21
        mov dx, tsr
        mov ax, 0x2527
        int 0x21
        SAY m_banner
        mov si, autoexec        ; AUTOEXEC.BAT replaces the date prompt
        mov di, batfcb
        mov cx, 12
        rep movsb
        mov dx, batfcb
        DOS 0x0F
        or al, al
        jnz .date
        mov byte [batch], 1
        jmp main
.date:  call askdate
        jmp main

; --- return points and handlers ---------------------------------
back:   cli                     ; INT 22h: a program has ended
        mov ax, cs
        mov ss, ax
        mov sp, stack_top
        sti
        jmp main

ctrlc:  cli                     ; INT 23h
        mov ax, cs
        mov ss, ax
        mov sp, stack_top
        sti
        mov ds, ax
        mov es, ax
        cld
        DOS 0x0D
        cmp byte [batch], 0
        je main
.ask:   SAY m_term
        DOS 1
        and al, 0xDF
        cmp al, 'N'
        je main
        cmp al, 'Y'
        jne .ask
        mov byte [batch], 0
        jmp main

crit:   push ds                 ; INT 24h: only functions 1-12 allowed
        push bx
        push dx
        push ax
        push cs
        pop ds
        SAY m_crlf
        mov dx, m_wp
        or di, di
        jz .m
        mov dx, m_disk
.m:     DOS 9
        pop ax
        push ax
        mov dx, m_read
        test ah, 1
        jz .rw
        mov dx, m_write
.rw:    push ax
        DOS 9
        pop ax
        add al, 'A'
        mov dl, al
        DOS 2
.ask:   SAY m_abort
        DOS 1
        and al, 0xDF
        mov dl, 2
        cmp al, 'A'
        je .done
        mov dl, 1
        cmp al, 'R'
        je .done
        mov dl, 0
        cmp al, 'I'
        jne .ask
.done:  mov bl, dl
        SAY m_crlf
        pop ax
        mov al, bl
        pop dx
        pop bx
        pop ds
        iret

tsr:    push bp                 ; INT 27h: DX = first free offset in CS
        mov bp, sp
        push ax
        push cx
        mov ax, dx
        add ax, 15
        rcr ax, 1
        mov cl, 3
        shr ax, cl
        add ax, [bp+4]
        mov [cs:loadseg], ax
        pop cx
        pop ax
        pop bp
        jmp far [cs:old20]      ; end it, keeping the memory

; --- main loop ---------------------------------------------------
main:   push cs
        pop ds
        push cs
        pop es
        cld
        mov dx, dtabuf
        DOS 0x1A
        cmp byte [batch], 0
        je .kbd
        call batline
        jc main
        jmp .run
.kbd:   call prompt
        mov dx, inbuf
        DOS 0x0A
        SAY m_crlf
        xor bx, bx
        mov bl, [inbuf+1]
        mov si, inbuf+2
        mov di, line
        mov cx, bx
        rep movsb
        mov byte [di], 13
.run:   call execute
        jmp main

prompt: SAY m_crlf
        DOS 0x19
        add al, 'A'
        mov dl, al
        DOS 2
        mov dl, '>'
        DOS 2
        ret

execute:
        mov si, line
        call skip
        cmp byte [si], 13
        je .ret
        mov byte [hasdrv], 0
        cmp byte [si+1], ':'
        jne .p
        mov byte [hasdrv], 1
.p:     mov di, execfcb
        mov ax, 0x2901
        int 0x21
        cmp al, 0xFF
        je baddrive
        mov [tailptr], si
        cmp byte [execfcb+1], ' '
        jne .named
        cmp byte [hasdrv], 0    ; "B:" changes the drive
        je badcmd
        mov dl, [execfcb]
        dec dl
        DOS 0x0E
.ret:   ret
.named: cmp byte [hasdrv], 0
        jne external
        cmp byte [execfcb+9], ' '
        jne external
        mov bx, cmdtab
.t:     mov si, bx
        mov di, execfcb+1
        mov cx, 8
        repe cmpsb
        je .hit
        add bx, 10
        cmp bx, cmdtab_end
        jb .t
        jmp external
.hit:   call parseargs
        jmp [bx+8]

badcmd: SAY m_bad
        ret
baddrive:
        SAY m_drive
        ret
notfound:
        SAY m_nf
        ret

skip:   cmp byte [si], ' '
        je .n
        cmp byte [si], 9
        je .n
        ret
.n:     inc si
        jmp skip

; parse the two arguments into fcb1/fcb2; AL of each kept in ok1/ok2
parseargs:
        mov si, [tailptr]
        mov di, fcb1
        mov ax, 0x2901
        int 0x21
        mov [ok1], al
        ; step over switches or junk up to the next blank
.j:     cmp byte [si], ' '
        je .s
        cmp byte [si], 9
        je .s
        cmp byte [si], 13
        je .s
        inc si
        jmp .j
.s:     mov di, fcb2
        mov ax, 0x2901
        int 0x21
        mov [ok2], al
        ret

; --- internal commands -------------------------------------------
c_rem:  ret
c_pause:
        SAY m_pause
        mov ax, 0x0C08
        int 0x21
        SAY m_crlf
        ret

c_dir:  cmp byte [ok1], 0xFF
        je baddrive
        cmp byte [fcb1+1], ' '
        jne .n
        mov di, fcb1+1
        mov cx, 8
        mov al, '?'
        rep stosb
.n:     cmp byte [fcb1+9], ' '
        jne .e
        mov di, fcb1+9
        mov cx, 3
        mov al, '?'
        rep stosb
.e:     mov word [count], 0
        mov dx, fcb1
        DOS 0x11
.l:     or al, al
        jnz .end
        mov si, dtabuf+1
        mov cx, 8
        call putn
        call space
        mov cx, 3
        call putn
        mov ax, [dtabuf+29]
        mov dx, [dtabuf+31]
        call putnum
        call space
        call space
        mov bx, [dtabuf+25]
        mov ax, bx              ; month
        mov cl, 5
        shr ax, cl
        and ax, 15
        call two
        call dash
        mov ax, bx
        and ax, 31
        call two
        call dash
        mov ax, bx
        mov cl, 9
        shr ax, cl
        add ax, 80
        mov cl, 100
        div cl
        mov al, ah
        xor ah, ah
        call two
        SAY m_crlf
        inc word [count]
        mov dx, fcb1
        DOS 0x12
        jmp .l
.end:   cmp word [count], 0
        je notfound
        mov ax, [count]
        xor dx, dx
        call putnum
        SAY m_files
        ret

putn:   lodsb
        mov dl, al
        DOS 2
        loop putn
        ret
space:  mov dl, ' '
        DOS 2
        ret
dash:   mov dl, '-'
        DOS 2
        ret
two:    mov cl, 10              ; AX < 100 as two digits
        div cl
        add ax, '00'
        push ax
        mov dl, al
        DOS 2
        pop dx
        mov dl, dh
        DOS 2
        ret
; DX:AX right aligned in 9 columns
putnum: mov di, numend
        mov cx, 10
.d:     mov bx, ax
        mov ax, dx
        xor dx, dx
        div cx
        mov bp, ax
        mov ax, bx
        div cx
        add dl, '0'
        dec di
        mov [di], dl
        mov dx, bp
        mov bx, ax
        or bx, dx
        jnz .d
.pad:   cmp di, numend-9
        jbe .out
        dec di
        mov byte [di], ' '
        jmp .pad
.out:   mov dl, [di]
        DOS 2
        inc di
        cmp di, numend
        jb .out
        ret

c_erase:
        cmp byte [ok1], 0xFF
        je baddrive
        cmp byte [fcb1+1], ' '
        je .inv
        mov si, fcb1+1
        mov cx, 11
.q:     lodsb
        cmp al, '?'
        jne .go
        loop .q
.ask:   SAY m_sure
        DOS 1
        and al, 0xDF
        push ax
        SAY m_crlf
        pop ax
        cmp al, 'N'
        je .r
        cmp al, 'Y'
        jne .ask
.go:    mov dx, fcb1
        DOS 0x13
        or al, al
        jnz notfound
.r:     ret
.inv:   SAY m_param
        ret

c_rename:
        cmp byte [ok1], 0xFF
        je baddrive
        cmp byte [fcb1+1], ' '
        je c_erase.inv
        cmp byte [fcb2+1], ' '
        je c_erase.inv
        mov si, fcb2+1
        mov di, fcb1+17
        mov cx, 11
        rep movsb
        mov dx, fcb1
        DOS 0x17
        or al, al
        jz .r
        SAY m_ren
.r:     ret

c_type: cmp byte [ok1], 0
        jne .bad
        mov dx, fcb1
        DOS 0x0F
        or al, al
        jnz notfound
        mov word [fcb1+14], 1
        xor ax, ax
        mov [fcb1+33], ax
        mov [fcb1+35], ax
.l:     mov dx, buffer
        DOS 0x1A
        mov cx, 512
        mov dx, fcb1
        DOS 0x27
        jcxz .r
        mov si, buffer
.c:     lodsb
        cmp al, 0x1A
        je .r
        mov dl, al
        DOS 2
        loop .c
        jmp .l
.r:     ret
.bad:   SAY m_param
        ret

; COPY source [destination]
c_copy: cmp byte [ok1], 0xFF
        je baddrive
        cmp byte [ok2], 0xFF
        je baddrive
        cmp byte [fcb1+1], ' '
        je c_erase.inv
        cmp byte [fcb2+1], ' '  ; no name: keep the source names
        jne .havedst
        mov di, fcb2+1
        mov cx, 11
        mov al, '?'
        rep stosb
.havedst:
        mov word [count], 0
        mov si, fcb1            ; a device is not in the directory
        mov di, srcfcb
        mov cx, 12
        rep movsb
        mov dx, srcfcb
        DOS 0x0F
        or al, al
        jnz .search
        test byte [srcfcb+24], 0x80
        jz .search
        call copyone
        jmp .total
.search:
        mov dx, fcb1
        DOS 0x11
.next:  or al, al
        jnz .total
        mov al, [dtabuf]        ; build the source FCB from the match
        mov [srcfcb], al
        mov si, dtabuf+1
        mov di, srcfcb+1
        mov cx, 11
        rep movsb
        mov dx, srcfcb
        DOS 0x0F
        or al, al
        jnz .total
        call copyone
        jc .total
        mov dx, dtabuf          ; copyone moved the DTA
        DOS 0x1A
        mov dx, fcb1
        DOS 0x12
        jmp .next
.total: cmp word [count], 0
        jne .t
        cmp byte [copyerr], 0
        je notfound
.t:     mov byte [copyerr], 0
        mov ax, [count]
        xor dx, dx
        call putnum
        SAY m_copied
        ret

; srcfcb is open. CF=1: stop
copyone:
        mov al, [fcb2]          ; destination drive
        or al, al
        jnz .d
        DOS 0x19
        inc al
.d:     mov [dstfcb], al
        xor bx, bx              ; destination name from the pattern
.n:     mov al, [fcb2+1+bx]
        cmp al, '?'
        jne .s
        mov al, [srcfcb+1+bx]
.s:     mov [dstfcb+1+bx], al
        inc bx
        cmp bx, 11
        jb .n
        test byte [srcfcb+24], 0x80
        jnz .open
        mov si, srcfcb
        mov di, dstfcb
        mov cx, 12
        repe cmpsb
        jne .open
        SAY m_self
        mov byte [copyerr], 1
        clc
        ret
.open:  mov dx, dstfcb
        DOS 0x16
        or al, al
        jnz .full
        mov word [srcfcb+14], 1
        mov word [dstfcb+14], 1
        xor ax, ax
        mov [srcfcb+33], ax
        mov [srcfcb+35], ax
        mov [dstfcb+33], ax
        mov [dstfcb+35], ax
        mov dx, buffer
        DOS 0x1A
.l:     mov cx, BUFSIZE
        mov dx, srcfcb
        DOS 0x27
        jcxz .close
        mov byte [last], 0
        test byte [srcfcb+24], 0x80
        jz .w
        mov di, buffer          ; devices: stop before ^Z
        mov bx, cx
        mov al, 0x1A
        repne scasb
        jne .nz
        mov byte [last], 1
        sub bx, cx
        dec bx
        mov cx, bx
        jcxz .close
        jmp short .w
.nz:    mov cx, bx
.w:     mov bx, cx
        mov dx, dstfcb
        DOS 0x28
        or al, al
        jnz .full
        cmp byte [last], 0
        jne .close
        jmp .l
.close: test byte [srcfcb+24], 0x80
        jnz .c
        mov ax, [srcfcb+20]     ; keep the source date and time
        mov [dstfcb+20], ax
        mov ax, [srcfcb+22]
        mov [dstfcb+22], ax
.c:     mov dx, dstfcb
        DOS 0x10
        inc word [count]
        clc
        ret
.full:  SAY m_space
        mov dx, dstfcb
        DOS 0x10
        mov dx, dstfcb
        DOS 0x13
        mov byte [copyerr], 1
        stc
        ret

; --- batch files --------------------------------------------------
; next line into 'line' with %n replaced; CF=1 nothing to run
batline:
        mov dx, batfcb
        DOS 0x0F
        or al, al
        jnz .end
        mov word [batfcb+14], 1
        mov ax, [batpos]
        mov [batfcb+33], ax
        mov word [batfcb+35], 0
        mov di, line
.l:     call batchar
        jc .eof
        cmp al, 10
        je .l
        cmp al, 13
        je .got
        cmp al, '%'
        jne .put
        call batchar
        jc .eof
        cmp al, '%'
        je .put
        sub al, '0'
        cmp al, 9
        ja .l
        call param
        jmp .l
.put:   cmp di, line+127
        jae .l
        stosb
        jmp .l
.eof:   mov byte [batch], 0
        cmp di, line
        je .none
.got:   mov al, 13
        stosb
        call prompt             ; echo the command
        mov si, line
.e:     lodsb
        cmp al, 13
        je .done
        mov dl, al
        DOS 2
        jmp .e
.done:  SAY m_crlf
        mov dx, dtabuf
        DOS 0x1A
        clc
        ret
.end:   mov byte [batch], 0
.none:  stc
        ret
; one character of the batch file, CF=1 at its end
batchar:
        mov dx, onechar
        DOS 0x1A
        mov cx, 1
        mov dx, batfcb
        DOS 0x27
        jcxz .e
        mov ax, [batfcb+33]
        mov [batpos], ax
        mov al, [onechar]
        cmp al, 0x1A
        je .e
        clc
        ret
.e:     stc
        ret
; append batch parameter AL (0-9) to DI
param:  mov cl, al
        mov si, batargs
        call skip
.f:     cmp byte [si], 13
        je .r
        or cl, cl
        jz .c
.w:     lodsb
        cmp al, 13
        je .r
        cmp al, ' '
        ja .w
        dec si
        call skip
        dec cl
        jmp .f
.c:     lodsb
        cmp al, ' '
        jbe .r
        cmp di, line+127
        jae .r
        stosb
        jmp .c
.r:     ret

; --- external programs --------------------------------------------
external:
        mov dx, execfcb
        cmp byte [execfcb+9], ' '
        jne .one
        mov si, exts
.try:   mov di, execfcb+9
        mov cx, 3
        rep movsb
        push si
        DOS 0x0F
        pop si
        or al, al
        jz found
        cmp si, exts_end
        jb .try
        jmp badcmd
.one:   DOS 0x0F
        or al, al
        jnz badcmd
found:  cmp byte [execfcb+24], 0x80
        jae badcmd              ; a device name
        cmp word [execfcb+9], 'BA'
        jne .notbat
        cmp byte [execfcb+11], 'T'
        jne .notbat
        mov si, execfcb
        mov di, batfcb
        mov cx, 12
        rep movsb
        mov si, line            ; %0.. come from this command line
        mov di, batargs
        mov cx, 128
        rep movsb
        mov byte [batch], 1
        mov word [batpos], 0
        ret
.notbat:
        cmp word [execfcb+9], 'CO'
        jne .x
        cmp byte [execfcb+11], 'M'
        je load
.x:     cmp word [execfcb+9], 'EX'
        jne badcmd
        cmp byte [execfcb+11], 'E'
        jne badcmd

load:   call parseargs
        mov ax, [memtop]
        sub ax, [loadseg]
        jbe toobig
        cmp ax, 0x200
        jb toobig
        mov [avail], ax
        mov dx, [loadseg]
        DOS 0x26
        mov es, [loadseg]
        mov si, fcb1
        mov di, 0x5C
        mov cx, 16
        rep movsb
        mov si, fcb2
        mov di, 0x6C
        mov cx, 16
        rep movsb
        mov si, [tailptr]       ; command tail
        mov di, 0x81
        xor bl, bl
.tl:    lodsb
        stosb
        cmp al, 13
        je .te
        inc bl
        cmp bl, 126
        jb .tl
        mov al, 13
        stosb
.te:    mov [es:0x80], bl
        mov word [execfcb+14], 1
        xor ax, ax
        mov [execfcb+33], ax
        mov [execfcb+35], ax
        cmp word [execfcb+9], 'EX'
        je loadexe
        ; .COM: everything goes to loadseg:100h
        mov ax, [avail]
        cmp ax, 0x1000
        jbe .sz
        mov ax, 0x1000
.sz:    mov cl, 4
        shl ax, cl              ; 0 means 64K
        mov [sp0], ax
        sub ax, 0x200
        mov [room], ax
        push ds
        mov dx, 0x100
        mov ds, [loadseg]
        DOS 0x1A
        pop ds
        mov cx, [room]
        mov dx, execfcb
        DOS 0x27
        cmp cx, [room]
        jae toobig
        call ready
        mov ax, [loadseg]
        mov bx, [sp0]
        sub bx, 2
        mov dx, [argax]
        cli
        mov ss, ax
        mov sp, bx
        sti
        xor bx, bx
        push bx                 ; RET goes to PSP:0 (INT 20h)
        push ax
        mov bh, 1
        push bx
        mov ds, ax
        mov es, ax
        mov ax, dx
        retf
toobig: push cs
        pop ds
        SAY m_big
        ret

; set the program's DTA and work out AL/AH (bad drive flags)
ready:  push ds
        mov dx, 0x80
        mov ds, [loadseg]
        DOS 0x1A
        pop ds
        mov al, [ok1]
        mov ah, [ok2]
        cmp al, 0xFF
        je .a
        xor al, al
.a:     cmp ah, 0xFF
        je .b
        xor ah, ah
.b:     mov [argax], ax
        ret

loadexe:
        mov dx, buffer
        DOS 0x1A
        mov cx, 28
        mov dx, execfcb
        DOS 0x27
        cmp cx, 28
        jne badcmd
        cmp word [buffer], 0x5A4D
        jne badcmd
        mov ax, [buffer+4]      ; pages -> paragraphs of load image
        mov cl, 5
        shl ax, cl
        sub ax, [buffer+8]
        mov bx, [buffer+2]
        or bx, bx
        jz .full
        sub ax, 32
        add bx, 15
        mov cl, 4
        shr bx, cl
        add ax, bx
.full:  mov [imgpar], ax
        add ax, [buffer+10]     ; minimum extra memory
        jc toobig
        add ax, 0x10
        jc toobig
        cmp ax, [avail]
        ja toobig
        mov ax, [loadseg]
        add ax, 0x10
        mov [startseg], ax
        mov [dest], ax
        mov ax, [buffer+8]
        mov bx, 16
        mul bx
        mov [execfcb+33], ax
        mov [execfcb+35], dx
.rd:    mov cx, [imgpar]
        jcxz .rel
        cmp cx, 0x800
        jbe .n
        mov cx, 0x800
.n:     sub [imgpar], cx
        mov ax, cx
        add ax, [dest]
        push ax
        mov bx, cx
        push ds
        xor dx, dx
        mov ds, [dest]
        DOS 0x1A
        pop ds
        mov cl, 4
        shl bx, cl
        mov cx, bx
        mov dx, execfcb
        DOS 0x27
        pop word [dest]
        jmp .rd
.rel:   mov ax, [buffer+24]
        mov [execfcb+33], ax
        mov word [execfcb+35], 0
        mov dx, onechar
        DOS 0x1A
        mov bx, [buffer+6]
.r:     or bx, bx
        jz .go
        mov cx, 4
        mov dx, execfcb
        DOS 0x27
        mov di, [onechar]
        mov ax, [onechar+2]
        add ax, [startseg]
        mov es, ax
        mov ax, [startseg]
        add [es:di], ax
        dec bx
        jmp .r
.go:    call ready
        mov ax, [startseg]
        mov bx, ax
        add ax, [buffer+14]     ; SS
        add bx, [buffer+22]     ; CS
        mov [entry+2], bx
        mov bx, [buffer+20]
        mov [entry], bx
        mov bx, [buffer+16]     ; SP
        mov dx, [argax]
        mov es, [loadseg]
        cli
        mov ss, ax
        mov sp, bx
        sti
        mov ax, dx
        push es
        pop ds
        jmp far [cs:entry]

; --- date prompt ---------------------------------------------------
askdate:
.again: SAY m_date
        mov dx, inbuf
        DOS 0x0A
        SAY m_crlf
        mov si, inbuf+2
        call number
        jc .again
        mov dh, al
        call sep
        jc .again
        call number
        jc .again
        mov dl, al
        call sep
        jc .again
        call number
        jc .again
        cmp ax, 100
        jae .y
        add ax, 1900
        cmp ax, 1980
        jae .y
        add ax, 100
.y:     mov cx, ax
        DOS 0x2B
        or al, al
        jnz .again
        ret
number: xor bx, bx
        mov cx, 0
.l:     mov al, [si]
        sub al, '0'
        cmp al, 9
        ja .e
        inc si
        inc cx
        cmp cx, 4
        ja .bad
        xor ah, ah
        push ax
        mov ax, bx
        mov bp, 10
        push dx
        mul bp
        pop dx
        mov bx, ax
        pop ax
        add bx, ax
        jmp .l
.e:     mov ax, bx
        cmp cx, 1
        ret                     ; CF=1 if no digits
.bad:   stc
        ret
sep:    lodsb
        cmp al, '-'
        je .ok
        cmp al, '/'
        je .ok
        stc
        ret
.ok:    clc
        ret

; --- data ----------------------------------------------------------
cmdtab: db 'DIR     '
        dw c_dir
        db 'COPY    '
        dw c_copy
        db 'ERASE   '
        dw c_erase
        db 'RENAME  '
        dw c_rename
        db 'TYPE    '
        dw c_type
        db 'REM     '
        dw c_rem
        db 'PAUSE   '
        dw c_pause
cmdtab_end:
exts:   db 'COMEXEBAT'
exts_end:
autoexec: db 0,'AUTOEXECBAT'
m_banner: db 13,10,'HK-DOS Command 1.0',13,10,'$'
m_date:   db 13,10,"Enter today's date (m-d-y): $"
m_crlf:   db 13,10,'$'
m_bad:    db 'Bad command or file name',13,10,'$'
m_drive:  db 'Invalid drive specification',13,10,'$'
m_nf:     db 'File not found',13,10,'$'
m_param:  db 'Invalid parameter',13,10,'$'
m_ren:    db 'Duplicate file name or File not found',13,10,'$'
m_self:   db 'File cannot be copied onto itself',13,10,'$'
m_space:  db 'Insufficient disk space',13,10,'$'
m_copied: db ' File(s) copied',13,10,'$'
m_files:  db ' File(s)',13,10,'$'
m_sure:   db 'Are you sure (Y/N)? $'
m_pause:  db 'Strike a key when ready . . . $'
m_term:   db 13,10,'Terminate batch job (Y/N)? $'
m_big:    db 'Program too big to fit in memory',13,10,'$'
m_wp:     db 'Write protect error$'
m_disk:   db 'Disk error$'
m_read:   db ' reading drive $'
m_write:  db ' writing drive $'
m_abort:  db 13,10,'Abort, Retry, Ignore? $'
batch:    db 0
copyerr:  db 0
batpos:   dw 0
inbuf:    db 128,0
          times 129 db 13

; uninitialised storage (not part of the file)
absolute $
line:     resb 128
batargs:  resb 128
execfcb:  resb 37
fcb1:     resb 37
fcb2:     resb 37
srcfcb:   resb 37
dstfcb:   resb 37
batfcb:   resb 37
dtabuf:   resb 64
numbuf:   resb 12
numend:
onechar:  resb 4
memtop:   resw 1
loadseg:  resw 1
old20:    resw 2
tailptr:  resw 1
count:    resw 1
avail:    resw 1
sp0:      resw 1
room:     resw 1
argax:    resw 1
imgpar:   resw 1
dest:     resw 1
startseg: resw 1
entry:    resw 2
hasdrv:   resb 1
ok1:      resb 1
ok2:      resb 1
last:     resb 1
          resb 512
stack_top:
resident_end:
buffer:   resb BUFSIZE
