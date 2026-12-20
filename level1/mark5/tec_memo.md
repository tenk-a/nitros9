# BML3 Level 1: technical notes

## Differences from the MB-S1 port

|           | MB-S1 (`../mbs1`)                           | BML3 (here)                                                                                                                                                                 |
|-----------|---------------------------------------------|-----------------------------------------------------------------------------------------------------------------------------------------------------------------------------|
| memory    | map registers, 4KB pages                    | 64KB flat; `$FFC1`/`$FFC0` make `$A000-$EFFF` RAM, the ROM stays at `$F000-$FEFF`                                                                                           |
| text VRAM | physical `$BC000`, written through a window | RAM; the CRTC start address is moved to `$0C00` (`scmark5`), written like RAM, the colour comes from `$FFD8` (screen codes and keys as `scmbs1`, `level1/mbs1/tec_memo.md`) |
| CPU       | 2 MHz                                       | 1 MHz: the FDC data loops (`rbmark5`) test the raw inverted status without COMA, the format loop (`Put`) is short                                                           |
| drives    | 2D, 2HD                                     | 2D only                                                                                                                                                                     |
| kernel    | reserves `$0000-$04FF`                      | `krn.asm` (`mark5`) also reserves the VRAM pages `$0C00-$13FF`                                                                                                              |

The text VRAM must be inside the 16KB CRTC window `$0400-$43FF`;
`$0400-$04FF` belong to the OS-9 system tables (the system stack is there),
so the screen is at `$0C00`.

