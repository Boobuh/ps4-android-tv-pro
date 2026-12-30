/*
 * ps4-kexec - a kexec() implementation for Orbis OS / FreeBSD
 *
 * Copyright (C) 2015-2016 shuffle2 <godisgovernment@gmail.com>
 * Copyright (C) 2015-2016 Hector Martin "marcan" <marcan@marcan.st>
 *
 * This code is licensed to you under the 2-clause BSD license. See the LICENSE
 * file for more information.
 */

.intel_syntax noprefix

#if defined(__linux__) && defined(__ELF__)
.section .note.GNU-stack,"",%progbits
#endif

.equ setup_sects, 0x1f1
.equ shdr_syssize, 0x1f4
.equ pref_address, 0x258

.text

#void jmp_to_linux(
#    uintptr_t copy_list,       rdi  {src, dst, len} entries, len 0 ends
#    uintptr_t bootargs,        rsi
#    uintptr_t new_cr3,         rdx
#    uintptr_t gdt_ptr,         rcx
#    uintptr_t image_pa         r8   physical kernel dest (b313: may be relocated)
#);
.globl jmp_to_linux
jmp_to_linux:
    # switch to new gdt + data segments
    cli
    lgdt [rcx]
    #xor eax, eax
    mov eax, 0x18
    mov ds, eax
    mov ss, eax
    mov es, eax
    mov fs, eax
    mov gs, eax

    # switch to our own page tables (in low mem)
    mov cr3, rdx

    # now we're on our own page tables, so we can obliterate the rest of memory
    # save args
    mov r12, rdi
    mov r13, rsi

    # Gather the staged pieces into place: the kernel's protected-mode code
    # at image_pa (r8; 0x6000000 or the b313-relocated base) and the initramfs
    # after the kernel's workspace. The loader guarantees no source piece
    # overlaps any destination. r8 is preserved below (not touched by the
    # gather or the scratch stamp) and used for the entry jump.
    cld
1:
    mov rcx, [r12 + 16]             # len
    test rcx, rcx
    jz 2f
    mov rsi, [r12]                  # src
    mov rdi, [r12 + 8]              # dst
    rep movsb
    add r12, 24
    jmp 1b
2:

    # b204: ATV1 thunk stamp — dual NVS + soft-RAM mirror (UART proxy).
    mov eax, 0x41545631             # ATV_EARLY_SCRATCH_THUNK ('ATV1')
    mov dword ptr [0x7efe8000], eax
    mov dword ptr [0x7f000000], eax
    mov dword ptr [0x7efe8010], 0x41545653 # 'ATVS'
    mov dword ptr [0x7efe8014], eax

    # b320 diag: battery-backed CMOS checkpoint (survives hard-power, unlike the
    # NVS/RAM above). idx|0x80 keeps NMI disabled. [0x40]=0xA5 magic, [0x41]=0x31
    # (THUNK/at-lretq). Reaching here means the gather completed and we are one
    # instruction from entering the kernel. Kernel re-inits NMI after the jump.
    mov al, 0xC0
    out 0x70, al
    mov al, 0xA5
    out 0x71, al
    mov al, 0xC1
    out 0x70, al
    mov al, 0x31
    out 0x71, al

    # make a tiny stack - we just need it for the lretq.
    # what we jump to will not use this stack
    lea rsp, [rip + jmp_to_linux_end + 0x200]
    and rsp, -0x10
    push 0x10                       # cs = GDT[2]
    lea r14, [r8 + 0x200]           # image_pa + startup_64 (b313: relocatable)
    push r14                        # rip
    mov rsi, r13                    # bootargs
    lretq
jmp_to_linux_end:

.data

.globl jmp_to_linux_size
jmp_to_linux_size: .quad jmp_to_linux_end - jmp_to_linux

.att_syntax prefix
