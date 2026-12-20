********************************************************************
* kkhookv - the device memory of kkhook.asm (the calls of a kana-kanji FEP
*           process); used inside the static data area definitions of the
*           console driver
*
* Edt/Rev  YYYY/MM/DD  Modified by
* Comment
* ------------------------------------------------------------------
*   1      2026/12/17  NitrOS-9 FM ports
* Taken out of scfm11.

SS.KkOn             equ       $D8                 FEP: register / unregister
SS.KkGet            equ       $D9                 FEP: take the queued keys
SS.KkPut            equ       $DA                 FEP: bytes into the input buffer
SS.KkOut            equ       $DB                 FEP: bytes to the screen
FepSize             equ       32                  FEP key queue (a power of 2)
KkPID               rmb       1                   the FEP process (SS.KkOn), 0 = none
KkSig               rmb       1                   its signal code
FepGet              rmb       1                   FepQ output index
FepPut              rmb       1                   FepQ input index
FepCnt              rmb       1                   keys in FepQ
PFSkip              rmb       1                   1 = the next key is the number after $FF (a PF key)
