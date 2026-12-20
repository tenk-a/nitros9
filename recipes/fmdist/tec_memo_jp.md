# FM の配布ディスクの作り方

- 規則は `dist.mak.inc`。`text/` には `LICENSE`、
  中身ごとの README (`readme_*.txt`。
  `@NAME@` `@MACHINE@` `@DW@` `@LEVEL@` を埋める) と、
  それに足す注意書き (`note_PORT.txt`、`note_PORT_KIND.txt`、
  `note_NAME.txt`) がある。
- UNIX 風のコマンド (`09/nitros9prog`)、kkfep、tkkfep (`09/kkfep`)、
  辞書 (`tools/kkdic`) と `d77img`
  (FM-11 / MB-S1 の生のイメージの D77 を作る) は、
  fm-7-11-misc のツリー `RETROROOT`
  (既定: これを `09/NitrOS9` として持つツリー) から取る。
