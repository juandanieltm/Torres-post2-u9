; MASK_KB.ASM — Enmascarar/desenmascarar IRQ1 con el PIC 8259A
; Compila: nasm -f bin MASK_KB.ASM -o MASK_KB.COM
;
; Descripcion:
;   Demuestra el control del IMR (Interrupt Mask Register) del PIC 8259A
;   maestro para deshabilitar y rehabilitar la IRQ1 (teclado) por software.
;   El programa:
;     1. Lee el IMR actual del puerto 21h y lo conserva en la pila
;     2. Enmascara IRQ1 (pone el bit 1 del IMR a 1) → teclado deshabilitado
;     3. Muestra un mensaje de confirmacion
;     4. Espera aproximadamente 3 segundos usando el timer BIOS (INT 1Ah)
;     5. Restaura el IMR original → teclado rehabilitado
;     6. Muestra mensaje de restauracion y termina
;
; Conceptos clave:
;   - IMR (Interrupt Mask Register): registro del PIC en el puerto 21h.
;     Bit N=1 → IRQ-N enmascarada (deshabilitada)
;     Bit N=0 → IRQ-N activa (habilitada)
;   - Bit 1 del IMR corresponde a IRQ1 (teclado)
;   - Puerto 21h: escritura → actualiza IMR; lectura → retorna IMR actual
;   - INT 1Ah AH=00h: devuelve el contador de ticks del timer en CX:DX
;     El timer oscila a ~18.2 Hz → 55 ticks ≈ 3 segundos
;   - Durante el enmascaramiento, los scancodes se acumulan en el buffer
;     interno del 8042 pero NO generan INT 09h (el PIC los bloquea)
;
; Puertos usados:
;   21h — PIC 8259A IMR : leer/escribir Interrupt Mask Register
;
; Autor  : Torres
; Materia: Arquitectura de Computadores — Unidad 9, Post-Contenido 2
; Año    : 2026

[BITS 16]
[ORG 0x100]

; ── Seccion de datos ─────────────────────────────────────────────────────────
msg_mask   DB "IRQ1 enmascarado (teclado deshabilitado)...$"
msg_unmask DB 0Dh, 0Ah, "IRQ1 restaurado.$"

; ── Seccion de codigo ─────────────────────────────────────────────────────────
start:
    ; -----------------------------------------------------------
    ; PASO 1: Leer el IMR actual y preservarlo en la pila
    ; Leer antes de modificar es fundamental para no alterar el
    ; estado de las demas IRQ (timer, COM, etc.).
    ; -----------------------------------------------------------
    IN   AL, 21h         ; leer IMR actual del PIC 8259A maestro (puerto 21h)
    PUSH AX              ; guardar en la pila para restaurar despues

    ; -----------------------------------------------------------
    ; PASO 2: Enmascarar IRQ1 — poner bit 1 del IMR a 1
    ; OR con 02h (0000 0010b) pone el bit 1 a 1 sin alterar los demas.
    ; Resultado: el PIC ignora las senales de IRQ1 (teclado).
    ; -----------------------------------------------------------
    OR   AL, 02h         ; bit 1 = IRQ1 → mascara = 1 (deshabilitar)
    OUT  21h, AL         ; escribir nuevo IMR: IRQ1 enmascarada

    ; -----------------------------------------------------------
    ; PASO 3: Notificar al usuario que el teclado esta deshabilitado
    ; -----------------------------------------------------------
    MOV  AH, 09h         ; funcion DOS: imprimir cadena terminada en '$'
    MOV  DX, msg_mask    ; DS:DX apunta al mensaje
    INT  21h

    ; -----------------------------------------------------------
    ; PASO 4: Esperar ~3 segundos usando el timer BIOS
    ; INT 1Ah AH=00h devuelve en CX:DX el numero de ticks desde
    ; el arranque del sistema. El timer avanza ~18.2 ticks por segundo.
    ; 18.2 ticks/s × 3 s ≈ 55 ticks → se suma 55 al valor inicial de DX.
    ;
    ; NOTA: Esta implementacion es valida cuando DX no hace overflow
    ; (condicion suficiente para un retardo de laboratorio de 3 s).
    ; -----------------------------------------------------------
    MOV  AH, 00h
    INT  1Ah             ; leer ticks actuales → CX (parte alta) : DX (parte baja)
    MOV  BX, DX          ; guardar tick inicial en BX
    ADD  BX, 55          ; calcular tick objetivo (inicial + 55 ≈ 3 s)

.wait:
    MOV  AH, 00h
    INT  1Ah             ; leer ticks actuales de nuevo
    CMP  DX, BX          ; comparar tick actual con el objetivo
    JL   .wait           ; si DX < objetivo, seguir esperando

    ; -----------------------------------------------------------
    ; PASO 5: Restaurar el IMR original
    ; Se extrae de la pila el valor guardado antes de enmascarar.
    ; OUT 21h recupera el estado previo de todas las IRQ.
    ; -----------------------------------------------------------
    POP  AX              ; recuperar IMR original de la pila
    OUT  21h, AL         ; restaurar IMR — IRQ1 habilitada de nuevo

    ; -----------------------------------------------------------
    ; PASO 6: Notificar restauracion y terminar
    ; -----------------------------------------------------------
    MOV  AH, 09h
    MOV  DX, msg_unmask  ; DS:DX apunta al mensaje de restauracion
    INT  21h             ; imprimir "IRQ1 restaurado."

    MOV  AH, 4Ch
    INT  21h             ; terminar proceso — devolver control al DOS
