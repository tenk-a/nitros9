// mkkanjitest - the Shift_JIS test files of the kanji consoles (scfm7k, scfm7k4).
//
//   mkkanjitest OUTDIR
//
// Writes OUTDIR/kj1 ... kj9, kja, kjd: text with LF line ends (the recipe copies them with
// line end conversion).  The characters come from JIS X 0208 row / column numbers through the
// JIS -> Shift_JIS formula, so no host code page is needed; every trail byte is >= $40.
//   kj1  ASCII, kanji, hiragana, katakana, half-width katakana mixed
//   kj2  hiragana (row 4) and katakana (row 5)
//   kj3, kj9, kja  symbol rows 1-3, 4-6, 7-8, 40 characters a line
//   kj4  level 1 kanji: rows 16 and 47, a few common words
//   kj5  scroll: 30 lines
//   kj6  wrap: 41 kanji (82 columns), ASCII over 80 columns
//   kj7  half-width katakana and ASCII only
//   kj8  ASCII and kanji lines in turn, an invalid trail byte, a lone lead byte
//   kjd  one JIS row with the column numbers (the row from the environment ROW, default 0x24)
// kj3, kj4, kj9, kja and kjd begin with a form feed (the screen cleared).
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <string>

typedef std::string Bytes;

static Bytes sj(int r, int c) {
    int s1 = ((r - 0x21) >> 1) + 0x81, s2;
    if (s1 > 0x9F) s1 += 0x40;
    if (r & 1) {
        s2 = c + 0x1F;
        if (s2 >= 0x7F) s2++;
    } else {
        s2 = c + 0x7E;
    }
    return Bytes(1, (char)s1) + (char)s2;
}

static Bytes row(int r, int c0 = 0x21, int c1 = 0x7E) {
    Bytes b;
    for (int c = c0; c <= c1; c++) b += sj(r, c);
    return b;
}

// one JIS row as lines of 40 characters (80 columns)
static Bytes rows40(int r, int c0 = 0x21, int c1 = 0x7E) {
    Bytes b;
    for (int c = c0; c <= c1; c += 40) b += row(r, c, c + 39 < c1 ? c + 39 : c1) + "\n";
    return b;
}

static Bytes range(int a, int b) {
    Bytes s;
    for (int c = a; c < b; c++) s += (char)c;
    return s;
}

static Bytes times(const Bytes &s, int n) {
    Bytes b;
    while (n-- > 0) b += s;
    return b;
}

static const Bytes NICHI = sj(0x46, 0x7C), HON = sj(0x4B, 0x5C), GO = sj(0x38, 0x6C);
static const Bytes KAN = sj(0x34, 0x41), JI = sj(0x3B, 0x7A);

static void put(const std::string &dir, const char *name, const Bytes &data) {
    std::string path = dir + "/" + name;
    std::ofstream o(path, std::ios::binary);
    o.write(data.data(), (std::streamsize)data.size());
    o.close();
    if (!o) {
        std::fprintf(stderr, "mkkanjitest: cannot write %s\n", path.c_str());
        std::exit(1);
    }
}

int main(int argc, char **argv) {
    if (argc != 2) {
        std::fprintf(stderr, "usage: mkkanjitest OUTDIR\n");
        return 1;
    }
    std::string out = argv[1];
    std::error_code ec;
    std::filesystem::create_directories(out, ec);
    const Bytes nl = "\n";
    put(out, "kj1", "Hello " + KAN + JI + " " + row(0x24, 0x22, 0x2A) + " " + row(0x25, 0x22, 0x2A) + " abc "
                        + range(0xB1, 0xB6) + " end" + nl + "Line 2 plain ASCII" + nl + NICHI + HON + GO
                        + " ABC" + nl + "last" + nl);
    put(out, "kj2", row(0x24, 0x21, 0x48) + nl + row(0x24, 0x49, 0x73) + nl + row(0x25, 0x21, 0x48) + nl
                        + row(0x25, 0x49, 0x76) + nl);
    put(out, "kj3", "" + rows40(0x21) + rows40(0x22) + rows40(0x23));
    put(out, "kj9", "" + rows40(0x24) + rows40(0x25) + rows40(0x26));
    put(out, "kja", "" + rows40(0x27) + rows40(0x28));
    put(out, "kj4", "" + rows40(0x30) + rows40(0x4F, 0x21, 0x53) + rows40(0x38, 0x21, 0x50) + NICHI + HON + GO + KAN
                        + JI + nl);
    Bytes kj5;
    for (int i = 0; i < 30; i++) {
        char n[8];
        std::snprintf(n, sizeof n, "%02d ", i);
        kj5 += n + KAN + JI + sj(0x24, 0x22) + " x" + nl;
    }
    put(out, "kj5", kj5);
    put(out, "kj6", row(0x30, 0x21, 0x49) + nl + "A" + row(0x30, 0x21, 0x48) + "B" + nl
                        + times("0123456789", 9) + nl + times(KAN, 3) + times("0123456789", 8) + "XY" + JI + nl
                        + "end" + nl);
    put(out, "kj7", "ASCII abc 123" + nl + range(0xA1, 0xE0) + nl + range(0xB1, 0xB6) + " and ASCII" + nl);
    put(out, "kj8", "ascii 1" + nl + KAN + JI + " ascii after kanji" + nl + "ascii 2" + nl + "A" + "\x82\x20"
                        + "B" + nl + "C" + "\x82" + nl + KAN + nl + JI + nl + "ascii 3" + nl);
    const char *env = std::getenv("ROW");
    int r = env ? (int)std::strtol(env, nullptr, 0) : 0x24;
    Bytes kjd = "";
    for (int i = 0, c = 0x21; c < 0x7F; i++, c++) {
        char h[4];
        std::snprintf(h, sizeof h, "%02X", c);
        kjd += h + sj(r, c) + " ";
        if (i % 11 == 10) kjd += nl;
    }
    put(out, "kjd", kjd + nl);
    return 0;
}
