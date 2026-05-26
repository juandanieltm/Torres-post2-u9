# Torres-Post2-U9

**Materia:** Arquitectura de Computadores  
**Unidad:** 9 — Entrada y Salida Avanzados  
**Actividad:** Post-Contenido 2  
**Programa:** Ingeniería de Sistemas — UFPS  
**Autor:** Torres  
**Año:** 2026

---

## Objetivo

Se Implementa una Rutina de Servicio de Interrupción (ISR) personalizada en ensamblador x86 que reemplaza temporalmente el handler del **IRQ1 (teclado)**, programar el **PIC 8259A** para enmascarar y desenmascarar interrupciones, y verificar el flujo completo de atención de interrupción hardware en DOSBox.

---

## Conceptos clave

### PIC 8259A y el vector IRQ1

El PIC 8259A maestro traduce las líneas IRQ 0–7 a vectores de interrupción. En modo DOS real, el vector base es `08h`:

| IRQ | Dispositivo | Vector INT |
|---|---|---|
| IRQ0 | Timer | INT 08h |
| IRQ1 | Teclado | INT 09h |
| IRQ7 | LPT1 | INT 0Fh |

- **IMR** (Interrupt Mask Register): puerto `21h`. Bit N=1 enmascara IRQ-N; bit N=0 la habilita.
- **EOI** (End Of Interrupt): valor `20h` al puerto `20h` — indica al PIC que el ISR terminó.
- **IRET**: instrucción de retorno de interrupción — restaura IP, CS y FLAGS desde la pila.

### IVT (Interrupt Vector Table)

Tabla en `0000:0000` con 256 entradas de 4 bytes (SEG:OFF). Cada entrada mapea un número de interrupción a la dirección de su handler.

- `INT 21h AH=35h AL=N` → obtener vector N (retorna ES:BX)
- `INT 21h AH=25h AL=N` → fijar vector N a DS:DX

---

## Prerrequisitos

| Requisito | Detalle |
|---|---|
| Software | DOSBox 0.74 o superior con NASM 2.x accesible desde el prompt de DOS |
| Conocimientos previos | IVT, INT 21h AH=25h/35h para instalar/obtener handlers, flag IF |
| Archivos base | Ninguno — todos los archivos se crean desde cero |
| Directorio de trabajo | `C:\U9P2\` dentro de DOSBox |

### Configuración del entorno

```
mkdir C:\U9P2
cd U9P2
nasm -v
```

---

## Programa 1 — ISR_KB.ASM (Paso 2)

### Descripción

Reemplaza temporalmente el handler de `INT 09h` (IRQ1, teclado) con un ISR propio. Captura exactamente **5 pulsaciones**, muestra un mensaje por cada una y luego restaura el handler original.

### Flujo del programa

1. Guardar vector original con `AH=35h INT 21h` → `ES:BX` guardado en `old_isr`
2. Instalar ISR propio con `AH=25h INT 21h` → `IVT[09h] = CS:mi_isr`
3. `STI` → habilitar interrupciones (`IF=1`)
4. Bucle activo hasta `contador >= 5`
5. `CLI` → restaurar handler original → `STI` → terminar

### Flujo del ISR (`mi_isr`)

1. Preservar `AX`, `DX`, `DS`
2. Ajustar `DS = CS` para acceder a variables del programa
3. `IN AL, 60h` → leer y descartar scancode del 8042
4. Imprimir `"Tecla detectada por ISR propio"`
5. `INC WORD [contador]`
6. `MOV AL, 20h` / `OUT 20h, AL` → enviar EOI al PIC
7. Restaurar registros → `IRET`

### Compilación y ejecución

```
nasm -f bin ISR_KB.ASM -o ISR_KB.COM
ISR_KB
```

### Resultado esperado

```
Tecla detectada por ISR propio
Tecla detectada por ISR propio
Tecla detectada por ISR propio
Tecla detectada por ISR propio
Tecla detectada por ISR propio
ISR restaurado. Fin del programa.
```

### ✔ Checkpoint 1

> El programa `ISR_KB.COM` compila sin errores y muestra "Tecla detectada por ISR propio" exactamente 5 veces al presionar teclas, luego termina con el mensaje de restauración.

---

## Programa 2 — MASK_KB.ASM (Paso 3)

### Descripción

Demuestra el control del **IMR del PIC 8259A** para enmascarar y desenmascarar el IRQ1 por software. El teclado queda deshabilitado durante ~3 segundos (medidos con el timer BIOS via `INT 1Ah`).

### Lógica del enmascaramiento

```
IN  AL, 21h      ; leer IMR actual
OR  AL, 02h      ; bit 1 = IRQ1 → ponerlo a 1 (enmascarar)
OUT 21h, AL      ; escribir IMR modificado
```

### Lógica del timer (3 segundos)

El timer BIOS oscila a ~18.2 Hz → `18.2 × 3 ≈ 55 ticks`:

```
INT 1Ah AH=00h   ; leer ticks en CX:DX
MOV BX, DX
ADD BX, 55       ; objetivo = tick_actual + 55
; bucle hasta DX >= BX
```

### Compilación y ejecución

```
nasm -f bin MASK_KB.ASM -o MASK_KB.COM
MASK_KB
```

### Resultado esperado

```
IRQ1 enmascarado (teclado deshabilitado)...
[~3 segundos sin respuesta a teclas]
IRQ1 restaurado.
```

### ✔ Checkpoint 2

> Durante la ejecución de `MASK_KB.COM`, las pulsaciones de teclado no producen salida en pantalla mientras el IRQ1 está enmascarado. Al finalizar el retardo, el programa muestra "IRQ1 restaurado." y termina correctamente.

---

## Programa 3 — ISR_CHAIN.ASM (Paso 4)

### Descripción

Implementa la técnica de **encadenamiento de ISR (ISR chaining)**. En lugar de reemplazar completamente el handler original, el ISR propio ejecuta su lógica (registrar la tecla) y luego **invoca al handler original** mediante un far call simulado, permitiendo que el sistema DOS procese normalmente las pulsaciones (eco en pantalla, buffer de teclado).

### Técnica de encadenamiento

Una interrupción hardware sigue el flujo: `PUSHF → PUSH CS:IP → JMP [vector]`. Para encadenar al handler original, el ISR propio simula ese mismo mecanismo:

```asm
PUSHF                  ; simular el PUSHF del procesador
CALL FAR [old_isr]     ; simular PUSH CS:IP + JMP al handler original
IRET                   ; retorno propio
```

El handler original ejecuta su propio `IRET` (regresa al punto tras el `CALL FAR`) y ya envió el EOI al PIC. **No se debe enviar un segundo EOI** desde el ISR encadenador.

### ¿Cuándo es útil el chaining?

- Keyloggers de depuración que registran teclas sin interferir con el SO
- Monitores de rendimiento que observan eventos sin reemplazar handlers
- TSR (Terminate and Stay Resident) que extienden comportamiento del sistema

### Compilación y ejecución

```
nasm -f bin ISR_CHAIN.ASM -o ISR_CHAIN.COM
ISR_CHAIN
```

### Resultado esperado

Al presionar teclas, el programa muestra el número de tecla capturada **y** el eco de DOS sigue funcionando normalmente:

```
ISR_CHAIN activo. Presiona 10 teclas (el eco DOS debe funcionar):
a  [ISR propio] tecla #1
b  [ISR propio] tecla #2
c  [ISR propio] tecla #3
...
Encadenamiento completado. ISR original restaurado.
```

### ✔ Checkpoint 3

> El programa `ISR_CHAIN.COM` registra las teclas en el contador propio y además el sistema responde normalmente a las pulsaciones (el eco de DOS sigue funcionando), demostrando el encadenamiento correcto.

---

## Estructura del repositorio

```
Torres-Post2-U9/
├── README.md
├── ISR_KB.ASM
├── MASK_KB.ASM
├── ISR_CHAIN.ASM
└── capturas/
    ├── entorno_nasm.png
    ├── checkpoint1_ISR_KB.png
    ├── checkpoint2_MASK_KB.png
    └── checkpoint3_ISR_CHAIN.png
```

---

## Historial de commits

| # | Mensaje |
|---|---|
| 1 | `init: estructura del repo y README base` |
| 2 | `feat: ISR_KB.ASM — ISR personalizado para IRQ1 con contador de 5 teclas` |
| 3 | `feat: MASK_KB.ASM — enmascaramiento de IRQ1 con IMR del PIC 8259A` |
| 4 | `feat: ISR_CHAIN.ASM — encadenamiento de ISR con handler original` |
| 5 | `docs: capturas de pantalla checkpoints 1, 2 y 3` |

---

## Rúbrica de autoevaluación

| Criterio | Nivel | Justificación |
|---|---|---|
| Implementación (40%) | Excelente (90–100%) | Los 3 programas compilan sin errores. IVT, IMR, EOI e IRET usados correctamente en cada caso. |
| Funcionalidad (25%) | Excelente (90–100%) | Checkpoints 1, 2 y 3 verificados en DOSBox: ISR propio, enmascaramiento y chaining funcionan como se esperaba. |
| Documentación (20%) | Excelente (90–100%) | Cada instrucción y sección comentada con su propósito. README explica ISR, instalación de vector y encadenamiento. |
| Estilo y Convenciones (15%) | Excelente (90–100%) | Indentación consistente, etiquetas descriptivas, secciones bien delimitadas, comentarios en español técnico. |
