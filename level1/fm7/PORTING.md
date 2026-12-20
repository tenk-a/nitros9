# The FM-7 family machines and NitrOS-9

| Machine | NitrOS-9 |
|---------|----------|
| FM-7, FM-77 | Level 1 (64KB main RAM, no MMR needed) |
| FM77AV, AV20, AV20EX | Level 1, Level 2 (128KB) |
| FM77AV40, AV40EX, AV40SX | Level 1, Level 2 (extended MMR, RAM up to 1MB) |
| FM-8 | not supported: no main CPU timer IRQ, no keyboard registers on the main CPU |

- Level 1 uses only the 64KB main map. On the machines with the MMR it stays in
  the identity map (physical `$30000`-`$3FFFF`).
- The machine differences are in the `defs` of the port and in a few modules
  (boot, clock, console, disk); the kernel and the shared modules stay generic.
- Shared code never reads `$FD0F` (a stock FM-8 has no such switch).

## Disk layout

2D: 40 cylinders x 2 sides x 16 sectors x 256 bytes. Cylinder 0 holds the IPL
(sector 1) and the kernel image; the RBF volume starts at cylinder 1.

## Sources of the hardware facts

MAME `fm7.cpp`, 77AVEMU, the XM7 source and public memory map pages.
