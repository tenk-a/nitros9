# How the FM distribution disks are made

- The rules are `dist.mak.inc`; `text/` holds `LICENSE`,
  the README of each content
  (`readme_*.txt`, `@NAME@` `@MACHINE@` `@DW@` `@LEVEL@` are filled in) and
  notes added to it (`note_PORT.txt`, `note_PORT_KIND.txt`, `note_NAME.txt`).
- The UNIX-like commands (`09/nitros9prog`), kkfep, tkkfep (`09/kkfep`),
  the dictionaries (`tools/kkdic`) and `d77img`
  (D77 of the raw FM-11 / MB-S1 images) come from the fm-7-11-misc tree
  `RETROROOT` (default: the tree that holds this one as `09/NitrOS9`).
