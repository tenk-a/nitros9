# MB-S1 と BML3 での DriveWire

内蔵の RS-232C (ACIA、`$FFC4/$FFC5` の MC6850) を使う DriveWire のディスク
`/x0 /x1` 付きの NitrOS-9 Level 1。
起動ディスクはいつもの 2D のフロッピーで、DriveWire のドライブはその
上に加わる。

    recipes/mbs1/floppy2d_dw    -> l1_mbs1_dw.d88    (MB-S1)
    recipes/mark5/floppy2d_dw   -> l1_mark5_dw.d88   (BML3)

モジュール: `rbdw` (level1/modules。`-DDWCTL=1` と、
既定で `-DDWPLAIN=1`: 素の OP_READ)、`dwio` = `modules/dwio_mbs1.asm`
(MC6850 でバイトを運ぶ。FM のバックエンドの DriveWire 4 の
仮想シリアルの入口もここにある)、
ディスクリプタ `/x0 /x1` (`dwdesc.asm`)、コマンド `dwset` (タイムアウト) と
`dwtime` (サーバから時刻を取る。startup ファイルがこれを走らせ、
サーバが答えなかったときだけ `ensuretm` が時刻を聞く)。
`dwio` は MODE-SEL `$FFD0` を 1 回書く (ビット 5 = RS で、
ACIA のクロックに RS-232C を選ぶ。
ほかのビットは ROM の値のまま: S1 モードでは `$20`、L3 モードでは `$E0`、
`-DModeVal=n`)。8N1。分周は /1 (`-DDIV16=1` で /16)。
`rbdw` は `-DDWSYNC=1` で作る (FM の移植と同じ)。
答えが途中で切れた読み出しはやり直し、`dwio` は次の要求の前にサーバと歩調を
合わせる (0 を 6 バイト送り、その後 1/4 秒の間に来たものを捨てる)。

## 通信速度

ACIA のクロックは機械の DIP スイッチ 1-2 で決まる
(EmuB-S1: `[comm0] DipSwitch` 1-4 = /64 のモードで
300 / 600 / 1200 / 2400 ボー。
/16 のモードはその 4 倍、/1 のモードは 16 倍)。
このドライバの /1 の分周では、DipSwitch 1 = 4800、**2 = 9600**、3 = 19200、
4 = 38400。ソフトウェアからは変えられない
(`dwset` は「fixed by the hardware」と出す)。サーバも同じ速さで動かすこと。

## EmuB-S1

エミュレータの COM0 はホストの TCP のポートかシリアルポートにつながる。
そのための ini のキーは無く、メニューだけで選ぶ
(COM0 > Connect > Ethernet / ポートの名前。
TCP でつなぐときは「Comm With Byte Data」= `ThroughMode = true`):

    ini:  [comm0] DipSwitch = 2, ServerHost = 127.0.0.1, ServerPort = 6890, ThroughMode = true
    host: drivewire.exe -p tcp:6890 -0 disk.img
    then  COM0 > Connect > Ethernet

実際のシリアルポートでは `drivewire.exe -p COM5 -b 9600 -0 disk.img` とし、
COM0 > Connect > COM5 を選ぶ。ホストのポートの速さは、
エミュレートする速さ以上にする
(エミュレータの [Settings of serial ports on host])。
