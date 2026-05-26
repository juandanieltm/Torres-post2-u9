; ISR_KB.ASM — ISR personalizado para IRQ1 (teclado)
; Compila: nasm -f bin ISR_KB.ASM -o ISR_KB.COM
;
; Descripcion:
;   Reemplaza temporalmente el handler de la interrupcion INT 09h (IRQ1,
;   teclado) con un ISR propio. El programa:
;     1. Guarda el vector original de INT 09h usando AH=35h (INT 21h)
;     2. Instala el ISR propio usando AH=25h (INT 21h)
;     3. Entra en un bucle activo esperando exactamente 5 pulsaciones
;     4. Restaura el handler original y termina
;
; Conceptos clave:
;   - IVT (Interrupt Vector Table): tabla en 0000:0000 con 256 entradas
;     de 4 bytes (SEG:OFF) que mapean cada numero de interrupcion a su handler
;   - INT 09h: vector asignado a IRQ1 (teclado) por el PIC 8259A maestro
;     cuyo vector base en modo DOS real es 08h
;   - EOI (End Of Interrupt): se envia al puerto 20h al finalizar el ISR
;     para indicar al PIC que puede aceptar nuevas interrupciones
;   - IRET: instruccion de retorno de interrupcion — restaura IP, CS y FLAGS
;
; Puertos usados:
;   60h — Data Port del 8042 : leer y descartar el scancode
;   20h — PIC 8259A OCW2    : enviar EOI (valor 20h)
;
; Autor  : Torres
; Materia: Arquitectura de Computadores — Unidad 9, Post-Contenido 2
; Año    : 2026

[BITS 16]
[ORG 0x100]          ; programa .COM — CS=DS=ES=SS, carga en offset 100h

; ── Seccion de datos ─────────────────────────────────────────────────────────
contador  DW 0                              ; numero de teclas atendidas por el ISR
MAX_KEYS  EQU 5                             ; maximo de pulsaciones a capturar
old_isr   DD 0                              ; almacena SEG:OFF del handler original INT 09h
msg_tecla DB 0Dh, 0Ah, "Tecla detectada por ISR propio$"
msg_fin   DB 0Dh, 0Ah, "ISR restaurado. Fin del programa.$"

; ── Seccion de codigo ─────────────────────────────────────────────────────────
start:
    ; -----------------------------------------------------------
    ; PASO 1: Guardar el vector original de INT 09h
    ; AH=35h, AL=09h → INT 21h devuelve en ES:BX el SEG:OFF
    ; del handler actualmente instalado para INT 09h.
    ; Se guarda en la variable old_isr (doble word: OFF en [0], SEG en [+2]).
    ; -----------------------------------------------------------
    MOV  AX, 3509h       ; AH=35h: obtener vector; AL=09h: INT 09h
    INT  21h             ; ES:BX = direccion del handler actual
    MOV  [old_isr],   BX ; guardar offset del handler original
    MOV  [old_isr+2], ES ; guardar segmento del handler original

    ; -----------------------------------------------------------
    ; PASO 2: Instalar el ISR propio en el vector INT 09h
    ; AH=25h, AL=09h, DS:DX = direccion del nuevo handler.
    ; Se ajusta DS al segmento del programa (CS) para que DS:DX
    ; apunte correctamente a la etiqueta mi_isr dentro de este .COM.
    ; -----------------------------------------------------------
    PUSH DS              ; preservar DS original (apunta al PSP)
    MOV  AX, CS
    MOV  DS, AX          ; DS = CS (segmento del programa)
    MOV  DX, mi_isr      ; DX = offset de nuestro ISR dentro del segmento
    MOV  AX, 2509h       ; AH=25h: fijar vector; AL=09h: INT 09h
    INT  21h             ; instalar: IVT[09h] = CS:mi_isr
    POP  DS              ; restaurar DS

    STI                  ; asegurar que el flag IF=1 (interrupciones habilitadas)

    ; -----------------------------------------------------------
    ; PASO 3: Bucle de espera activa
    ; Se repite hasta que el contador (incrementado por el ISR)
    ; alcance MAX_KEYS. Cada pulsacion de tecla dispara INT 09h,
    ; que ejecuta mi_isr y aumenta el contador en 1.
    ; -----------------------------------------------------------
.esperar:
    MOV  AX, [contador]  ; leer contador actual
    CMP  AX, MAX_KEYS    ; comparar con el limite
    JL   .esperar        ; si contador < 5, seguir esperando

    ; -----------------------------------------------------------
    ; PASO 4: Restaurar el handler original de INT 09h
    ; Se deshabilitan las interrupciones con CLI para evitar
    ; que llegue una INT 09h durante el proceso de restauracion.
    ; LDS carga DS:DX desde la variable old_isr (far pointer).
    ; -----------------------------------------------------------
    CLI                  ; deshabilitar interrupciones momentaneamente
    LDS  DX, [old_isr]  ; DS:DX = handler original (carga far pointer)
    MOV  AX, 2509h       ; AH=25h: reinstalar vector INT 09h
    INT  21h             ; IVT[09h] = handler original restaurado
    STI                  ; re-habilitar interrupciones

    ; -----------------------------------------------------------
    ; PASO 5: Mostrar mensaje de fin y terminar
    ; -----------------------------------------------------------
    MOV  AH, 09h
    MOV  DX, msg_fin
    INT  21h             ; imprimir "ISR restaurado. Fin del programa."

    MOV  AH, 4Ch
    INT  21h             ; terminar proceso — devolver control al DOS


; ── ISR propio ───────────────────────────────────────────────────────────────
; Esta rutina es ejecutada cada vez que el hardware genera IRQ1 (teclado).
; Reemplaza completamente al handler de DOS durante la ejecucion del programa.
; Debe: preservar registros, leer scancode, mostrar mensaje, incrementar
; contador, enviar EOI al PIC y retornar con IRET.
; ─────────────────────────────────────────────────────────────────────────────
mi_isr:
    PUSH AX              ; preservar registros modificados
    PUSH DX
    PUSH DS

    ; Apuntar DS al segmento del programa para acceder a las variables
    MOV  AX, CS
    MOV  DS, AX          ; DS = CS (mismo segmento del .COM)

    ; -----------------------------------------------------------
    ; Leer y descartar el scancode del buffer del controlador 8042
    ; Es obligatorio leer el puerto 60h en cada INT 09h; si no se
    ; lee, el 8042 no libera el buffer y el teclado se bloquea.
    ; -----------------------------------------------------------
    IN   AL, 60h         ; leer scancode del Data Port (descartado aqui)

    ; -----------------------------------------------------------
    ; Mostrar el mensaje de deteccion de tecla
    ; -----------------------------------------------------------
    MOV  AH, 09h         ; funcion DOS: imprimir cadena terminada en '$'
    MOV  DX, msg_tecla   ; DS:DX apunta al mensaje
    INT  21h

    ; -----------------------------------------------------------
    ; Incrementar el contador de teclas atendidas
    ; -----------------------------------------------------------
    INC  WORD [contador] ; contador++

    ; -----------------------------------------------------------
    ; Enviar EOI (End Of Interrupt) al PIC 8259A maestro
    ; El valor 20h al puerto 20h indica fin de interrupcion no
    ; especifica; permite al PIC aceptar nuevas IRQ.
    ; -----------------------------------------------------------
    MOV  AL, 20h         ; comando EOI
    OUT  20h, AL         ; enviar al PIC maestro (puerto 20h)

    POP  DS              ; restaurar registros en orden inverso
    POP  DX
    POP  AX

    IRET                 ; retornar de la interrupcion: restaura IP, CS, FLAGS
