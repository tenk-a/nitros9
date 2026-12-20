# NitroOS-9 for FM-7系 / FM-11 / MB-S1 / BML3

AI (Claude code, Codex) 作業による、NitrOS-9 の FM-7シリーズ、FM-11(BS除)、
MB-S1、ベーシックマスター レベル3 (BML3) への(何番煎じかの)移植です。無保証。

Level 2 が動くのは FM-11, FM77AV以降, S1+OS9ボード のみで
他は Level 1 のみとなります。

FM77AV40(EX) と FM-11 に関しては実機動作をみていますが、
他は実機未確認で、エミュレータでの動作をみただけです。

とくに MB-S1 / BML3 に関しては代替 ROM を用いた
S1 エミュレータ「EmuB-S1」用の移植で、
ほぼほぼ実機では動かないと思われます。

## ビルド

現状、ビルドに関しては、このリポジトリ単体では行えず、

https://github.com/tenk-a/fm-7-11-misc

の 09 フォルダ直下に

09/NitrOS9

として配置する前提になっています。詳しくは  

https://github.com/tenk-a/fm-7-11-misc/blob/main/doc/build_nitros9.md

をみてください。

## 互換性

NitrOS9 は、OS-9 と互換がありますが TSC Coco ベースで、一応L2ページサイズは4KBですが、
日本(星光電子)版で追加されただろう日本語処理等のシステムコール番号に別の機能が割当たっていたりで、
FMシリーズ用のソフトはそのままではうごかないことがあると思われます。

(表示まわりコンソールまわりは、この移植の独自仕様を追加していて、
FM シリーズままのソフトは動作しない可能性が高いです。)

## エミュレータ

以下のエミュレータを利用させていただいています。

| エミュレータ      | 機種                | 作者 補記                       |                                              |
|-------------------|---------------------|---------------------------------|----------------------------------------------|
| FM11.exe          | FM-11 6809/8088/Z80 | MIYAZAKI (Nanno-net) 氏         | [site](http://nanno.bf1.jp/)                 |
| XM7               | FM-7 系             | PI.氏/他                        | [site](http://retropc.net/ryu/xm7/)          |
| XM⑪              | FM-11 6809          | たけがみりう氏 (xm7 を元に作成) | [site](http://retropc.net/ryu/xm11/xm11.htm) |
| 77AVEMU           | FM-7 系             | captainys 氏                    | [site](https://github.com/captainys/77AVEMU) |
| EmuB-S1           | MB-S1、BML3         | Sasaji 氏                       | [site](https://github.com/bml3mk5/EmuB-S1)   |



-----------------------------------------------------------------------------
# NitrOS-9

NitrOS-9 is a community-maintained distribution of Microware OS-9 for the
Motorola 6809 and Hitachi 6309 processors. It supports the Tandy Color
Computer family and several other 6809-based systems.

## Repository layout

- `level1/`, `level2/`, and `level3/` contain operating-system source arranged
  by OS level and target platform.
- `defs/` contains shared assembler definitions.
- `lib/` contains shared libraries.
- `recipes/` contains the supported disk-image and distribution builds.
- `scripts/` contains repository maintenance, formatting, and
  reverse-engineering utilities.
- `archive/` preserves unsupported and historical material.

See [Repository layout](docs/repository-layout.md) for details and
[Supported ports](docs/supported-ports.md) for the current target matrix.

## Building

Install the following tools and ensure they are on `PATH`:

- [LWTOOLS](http://lwtools.projects.l-w.ca), including `lwasm`, `lwlink`, and
  `lwar`
- [ToolShed](https://github.com/n6il/toolshed), including the `os9` utilities
- `make`

Recipes that package BASIC09 require a sibling checkout of
[nitros9-languages](https://github.com/nitros9project/nitros9-languages).
Some expanded recipes also use
[nitros9-apps](https://github.com/nitros9project/nitros9-apps):

```text
parent/
  nitros9/
  nitros9-apps/
  nitros9-languages/
```

Set `NITROS9_APPS_DIR` or `LANGUAGES` to use another layout.

To build the CoCo 3 Level 2 floppy image:

```sh
export NITROS9DIR=$HOME/nitros9
make -C recipes/coco3/floppy
```

Each recipe writes its output into its own directory. See the
[recipe documentation](recipes/README.md) for the available builds.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for contribution and commit guidance.

Historical release notes and migrated project files are retained under
[`archive/project-history`](archive/project-history/README.md).
