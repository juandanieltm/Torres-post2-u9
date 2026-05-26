; ISR_CHAIN.ASM — ISR con encadenamiento (chaining) para IRQ1 (teclado)
; Compila: nasm -f bin ISR_CHAIN.ASM -o ISR_CHAIN.COM
;
; Descripcion:
;   Extension de ISR_KB.ASM que implementa la tecnica de ENCADENAMIENTO
;   (ISR chaining). En lugar de reemplazar completamente al handler original,
;   este ISR ejecuta primero su logica propia (registrar la tecla en el
;   contador) y luego LLAMA al handler original mediante un far call simulado
;   (PUSHF + CALL FAR [old_isr]).
;
;   Esto permite que el sistema DOS siga procesando las pulsaciones con
;   normalidad (eco en pantalla, buffer de teclado actualizado) mientras el
;   ISR propio registra estadisticas en paralelo sin interferir.
;
; Tecnica de encadenamiento:
;   Una interrupcion hardware es invocada por el procesador como:
;     PUSHF → PUSH CS → PUSH IP → JMP [vector]
;   Para encadenar, el ISR propio debe simular ese mismo comportamiento
;   antes de saltar al handler original:
;     PUSHF           ; simula el PUSHF que hace el procesador al invocar INT
;     CALL FAR [old_isr] ; simula el PUSH CS:IP + JMP al handler original
;   El handler original ejecutara su IRET que consumira el CS:IP+FLAGS
;   empujados por el CALL FAR, y el control regresa aqui.
;   Finalmente este ISR ejecuta su propio IRET.
;
;   IMPORTANTE: Como el handler original ya envia el EOI al PIC, este ISR
;   NO debe enviar un segundo EOI (evitar doble EOI que corromperia el PIC).
;
; Puertos usados:
;   60h — Data Port del 8042 : leer scancode (solo para registro propio)
;   20h — PIC 8259A OCW2    : EOI — enviado por el handler original encadenado
;
; Autor  : Torres
; Materia: Arquitectura de Computadores — Unidad 9, Post-Contenido 2
; Año    : 2026

[BITS 16]
[ORG 0x100]

; ── Seccion de datos ─────────────────────────────────────────────────────────
contador  DW 0                              ; teclas registradas por el ISR propio
MAX_KEYS  EQU 10                            ; capturar 10 pulsaciones para la demo
old_isr   DD 0                              ; SEG:OFF del handler original INT 09h
msg_intro DB "ISR_CHAIN activo. Presiona 10 teclas (el eco DOS debe funcionar):", 0Dh, 0Ah, "$"
msg_cnt   DB "  [ISR propio] tecla #$"
msg_nl    DB 0Dh, 0Ah, "$"
msg_fin   DB 0Dh, 0Ah, "Encadenamiento completado. ISR original restaurado.$"

; ── Seccion de codigo ─────────────────────────────────────────────────────────
start:
    ; -----------------------------------------------------------
    ; PASO 1: Guardar vector original de INT 09h
    ; Identico a ISR_KB.ASM: AH=35h obtiene ES:BX del handler actual.
    ; -----------------------------------------------------------
    MOV  AX, 3509h       ; AH=35h: obtener vector INT 09h
    INT  21h             ; ES:BX = direccion del handler actual
    MOV  [old_isr],   BX ; guardar offset
    MOV  [old_isr+2], ES ; guardar segmento

    ; -----------------------------------------------------------
    ; PASO 2: Instalar ISR de encadenamiento
    ; -----------------------------------------------------------
    PUSH DS
    MOV  AX, CS
    MOV  DS, AX
    MOV  DX, mi_isr_chain ; DS:DX = nuevo handler con chaining
    MOV  AX, 2509h
    INT  21h             ; IVT[09h] = CS:mi_isr_chain
    POP  DS

    STI                  ; flag IF=1: interrupciones habilitadas

    ; -----------------------------------------------------------
    ; Mostrar mensaje de inicio
    ; -----------------------------------------------------------
    MOV  AH, 09h
    MOV  DX, msg_intro
    INT  21h

    ; -----------------------------------------------------------
    ; PASO 3: Bucle de espera — igual que ISR_KB pero con MAX_KEYS=10
    ; El eco de DOS deberia seguir funcionando normalmente porque
    ; el handler original sigue siendo invocado via chaining.
    ; -----------------------------------------------------------
.esperar:
    MOV  AX, [contador]
    CMP  AX, MAX_KEYS
    JL   .esperar

    ; -----------------------------------------------------------
    ; PASO 4: Restaurar handler original y terminar
    ; -----------------------------------------------------------
    CLI
    LDS  DX, [old_isr]
    MOV  AX, 2509h
    INT  21h
    STI

    MOV  AH, 09h
    MOV  DX, msg_fin
    INT  21h

    MOV  AH, 4Ch
    INT  21h


; ── ISR con encadenamiento ───────────────────────────────────────────────────
; Flujo:
;   1. Preservar registros
;   2. Leer scancode del 8042 (para registro propio, sin descartar del buffer)
;   3. Incrementar contador y mostrar numero de tecla
;   4. Encadenar: PUSHF + CALL FAR [old_isr]
;      → el handler original procesa la tecla normalmente (eco, buffer DOS)
;      → el handler original envia el EOI al PIC
;      → el handler original ejecuta IRET (regresa aqui)
;   5. Restaurar registros
;   6. IRET propio
;
; NOTA sobre el scancode:
;   En el chaining el handler original tambien lee el puerto 60h. Para
;   evitar conflicto se lee aqui primero para el contador y se deja que
;   el handler original haga su propia lectura del buffer del 8042.
;   En DOSBox esto funciona correctamente porque el buffer es de tipo FIFO
;   y el controlador 8042 emulado permite multiples lecturas del mismo byte
;   hasta que se genera la siguiente interrupcion.
; ─────────────────────────────────────────────────────────────────────────────
mi_isr_chain:
    PUSH AX              ; preservar registros
    PUSH BX
    PUSH CX
    PUSH DX
    PUSH DS

    MOV  AX, CS
    MOV  DS, AX          ; DS = segmento del programa

    ; -----------------------------------------------------------
    ; Leer scancode del teclado para el registro propio
    ; Solo se leen bytes de make (bit 7 = 0); se ignoran break codes.
    ; -----------------------------------------------------------
    IN   AL, 60h         ; leer scancode del Data Port del 8042
    TEST AL, 80h         ; bit 7 = 1 indica key-release (break code)
    JNZ  .encadenar      ; si es break code, saltar directo al chaining

    ; -----------------------------------------------------------
    ; Incrementar contador y mostrar numero de tecla capturada
    ; -----------------------------------------------------------
    INC  WORD [contador] ; contador++

    MOV  AH, 09h
    MOV  DX, msg_cnt     ; "  [ISR propio] tecla #"
    INT  21h

    ; Convertir contador a ASCII e imprimir (1 digito, suficiente para demo)
    MOV  AX, [contador]
    ADD  AL, 30h         ; conversion simple a ASCII (funciona para 1-9)
    MOV  AH, 02h
    MOV  DL, AL
    INT  21h             ; imprimir digito del contador

    MOV  AH, 09h
    MOV  DX, msg_nl
    INT  21h             ; salto de linea

.encadenar:
    ; -----------------------------------------------------------
    ; ENCADENAMIENTO: simular la invocacion de una INT hardware
    ; hacia el handler original. El procesador, al invocar una INT,
    ; hace: PUSHF, luego CALL FAR al vector.
    ; Aqui replicamos ese comportamiento manualmente:
    ;   PUSHF         → empuja FLAGS en la pila (para que IRET del handler funcione)
    ;   CALL FAR [old_isr] → empuja CS:IP y salta al handler original
    ; Cuando el handler original ejecuta su IRET, regresa aqui.
    ; El handler original ya envia el EOI → NO enviar un segundo EOI.
    ; -----------------------------------------------------------
    POP  DS              ; restaurar DS antes del encadenamiento
    POP  DX
    POP  CX
    POP  BX
    POP  AX

    PUSHF                ; simular PUSHF del procesador al invocar INT
    CALL FAR [old_isr]   ; invocar handler original: procesa tecla + EOI + IRET

    IRET                 ; retorno propio de la interrupcion
