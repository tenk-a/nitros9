// mkdisk - build a raw FM-11 disk image, 2D or 2HD.
//
//   mkdisk OUT IPL.BIN KERNEL.BIN --fs FS.DSK [--hd | --hdd[=TYPE]] [--l2]
//
// 2D  (327,680 bytes: 40 cylinders x 2 sides x 16 sectors x 256 bytes):
//     cylinder 0 is the boot cylinder: sectors 0-1 hold the IPL (the boot ROM
//     reads 512 bytes), sectors 2.. the kernel image; the RBF file system
//     (39 cylinders = 1248 sectors) starts at cylinder 1.
// 2HD (1,021,696 bytes): cylinder 0 side 0 is the boot track (26 sectors of
//     128 bytes, the IPL in the first 512 bytes), cylinder 0 side 1 (26 sectors
//     of 256 bytes) holds the kernel image, the RBF file system (76 cylinders
//     = 3952 sectors of 256 bytes) starts at cylinder 1.
// --hdd: a hard disk image of the size of TYPE, M2230B to M2243B (M2233B when not given,
//     315 x 4 x 32 sectors of 256 bytes = 10,321,920 bytes): the IPL
//     (ipl_hd.asm) in sectors 0-1, the sectors 2-31 unused, the RBF file system from sector 32.
//     The kernel image is the file OS9Kernel of the root directory of FS (in one segment, same
//     size as the kernel argument); mkdisk writes its LSN and its size in sectors into LSN0, behind
//     the option area (DD.OPT+32, 3 bytes, and DD.OPT+35, 1 byte), where the IPL looks for it.
// The IPL gets the number of kernel sectors patched into byte 2 (nsect; the hard disk IPL does not
//     use it).
// --l2: the Level 2 kernel track, loaded at $E000 (2D: 28 sectors up to
//     $FBFF; 2HD: the 26 sectors of cylinder 0 side 1, up to $F9FF).
//
// C++ port of mkdisk (same command line, output and exit codes).
#include <cctype>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <iostream>
#include <iterator>
#include <string>
#include <vector>

typedef std::vector<unsigned char> Bytes;

static const size_t SEC = 256;
static const size_t MAXKERN = 20;  // $E800-$FBFF
static const size_t MAXKERN2 = 28; // Level 2: $E000-$FBFF
static const size_t MAXKERN2HD = 26; // Level 2 on a 2HD: one track

// the hard disks: cylinders, heads (32 sectors of 256 bytes)
static const struct { const char *name; size_t cyls, heads; } HDTYPES[] = {
    {"M2231B", 157, 4}, {"M2230B", 315, 2}, {"M2232B", 157, 6}, {"M2233B", 315, 4}, {"M2234B", 315, 6},
    {"M2235B", 315, 8}, {"M2241B", 747, 4}, {"M2242B", 747, 7}, {"M2243B", 747, 11},
};

static std::string prog = "mkdisk";

static const char *USAGE = "[-h] --fs FS [--hd | --hdd[=TYPE]] [--l2] out ipl kernel";

[[noreturn]] static void usage_error(const std::string &msg) {
    std::fprintf(stderr, "usage: %s %s\n%s: error: %s\n", prog.c_str(), USAGE, prog.c_str(), msg.c_str());
    std::exit(2);
}

[[noreturn]] static void die(const std::string &msg) {
    std::fprintf(stderr, "%s\n", msg.c_str());
    std::exit(1);
}

static Bytes read_file(const std::string &path) {
    std::ifstream f(path, std::ios::binary);
    if (!f) die(prog + ": cannot open " + path);
    return Bytes((std::istreambuf_iterator<char>(f)), std::istreambuf_iterator<char>());
}

static size_t be(const Bytes &b, size_t at, int n) {
    size_t v = 0;
    for (int i = 0; i < n; i++) v = v << 8 | b[at + i];
    return v;
}

// The file descriptor at LSN lsn of the RBF volume fs: size and the first two segments.
static void rbf_fd(const Bytes &fs, size_t lsn, size_t &size, size_t &seg_lsn, size_t &seg_n, size_t &seg2_n) {
    if ((lsn + 1) * SEC > fs.size()) die(prog + ": the file descriptor is outside the file system");
    size = be(fs, lsn * SEC + 9, 4);
    seg_lsn = be(fs, lsn * SEC + 16, 3);
    seg_n = be(fs, lsn * SEC + 19, 2);
    seg2_n = be(fs, lsn * SEC + 24, 2);
}

// The file NAME of the root directory of the RBF volume fs (case does not matter): the first LSN, the
// size in bytes, and whether it is in one segment.  false when there is no such file.
static bool rbf_find(const Bytes &fs, const std::string &name, size_t &lsn, size_t &size, bool &one) {
    if (fs.size() < SEC) die(prog + ": the file system image is too short");
    size_t dsize, dlsn, dn, dn2;
    rbf_fd(fs, be(fs, 8, 3), dsize, dlsn, dn, dn2);  // DD.DIR
    if (dsize > dn * SEC) dsize = dn * SEC;
    if ((dlsn + dn) * SEC > fs.size()) die(prog + ": the root directory is outside the file system");
    std::string want;
    for (char c : name) want += (char)std::tolower((unsigned char)c);
    for (size_t off = 0; off + 32 <= dsize; off += 32) {
        const unsigned char *e = &fs[dlsn * SEC + off];
        if (!e[0]) continue;
        std::string nm;
        for (int i = 0; i < 29; i++) {
            nm += (char)std::tolower(e[i] & 0x7F);
            if (e[i] & 0x80) break;
        }
        if (nm != want) continue;
        size_t fdl = (size_t)e[29] << 16 | (size_t)e[30] << 8 | e[31], n, n2;
        rbf_fd(fs, fdl, size, lsn, n, n2);
        one = n2 == 0;
        return true;
    }
    return false;
}

int main(int argc, char **argv) {
    if (argc > 0) {
        prog = argv[0];
        size_t p = prog.find_last_of("/\\");
        if (p != std::string::npos) prog = prog.substr(p + 1);
    }
    std::vector<std::string> pos;
    std::vector<std::string> extra;
    std::string fs;
    std::string hdtype = "M2233B";
    bool have_fs = false, hd = false, hdd = false, l2 = false, only_pos = false;
    const char *longs[] = {"--help", "--fs", "--hd", "--hdd", "--l2"};
    for (int i = 1; i < argc; i++) {
        std::string a = argv[i];
        if (only_pos || a.size() < 2 || a[0] != '-') {
            pos.push_back(a);
            continue;
        }
        if (a == "--") { only_pos = true; continue; }
        if (a == "-h") a = "--help";
        std::string val;
        bool has_val = false;
        if (a.compare(0, 2, "--") == 0) {
            size_t eq = a.find('=');
            std::string name = a.substr(0, eq);
            if (eq != std::string::npos) { has_val = true; val = a.substr(eq + 1); }
            std::vector<std::string> m;
            for (const char *l : longs) {
                if (name == l) { m.assign(1, l); break; }
                if (std::strncmp(l, name.c_str(), name.size()) == 0) m.push_back(l);
            }
            if (m.size() > 1) {
                std::string s;
                for (size_t k = 0; k < m.size(); k++) s += (k ? ", " : "") + m[k];
                usage_error("ambiguous option: " + name + " could match " + s);
            }
            if (m.empty()) { extra.push_back(argv[i]); continue; }
            name = m[0];
            if (name == "--help") {
                std::printf("usage: %s %s\n\npositional arguments:\n  out\n  ipl\n  kernel\n\noptions:\n"
                            "  -h, --help  show this help message and exit\n  --fs FS\n  --hd\n  --hdd[=TYPE]  M2230B to M2243B (M2233B)\n  --l2\n",
                            prog.c_str(), USAGE);
                return 0;
            }
            if (name == "--hd" || name == "--hdd" || name == "--l2") {
                if (has_val && name == "--hdd") hdtype = val;
                else if (has_val) usage_error("argument " + name + ": ignored explicit argument '" + val + "'");
                (name == "--hd" ? hd : name == "--hdd" ? hdd : l2) = true;
            } else {
                if (!has_val) {
                    if (i + 1 >= argc || (argv[i + 1][0] == '-' && argv[i + 1][1] != 0))
                        usage_error("argument --fs: expected one argument");
                    val = argv[++i];
                }
                fs = val;
                have_fs = true;
            }
        } else {
            extra.push_back(a);  // unknown short option
        }
    }
    std::string missing;
    const char *pn[] = {"out", "ipl", "kernel"};
    for (size_t k = pos.size(); k < 3; k++) missing += (missing.empty() ? "" : ", ") + std::string(pn[k]);
    if (!have_fs) missing += (missing.empty() ? "" : ", ") + std::string("--fs");
    if (!missing.empty()) usage_error("the following arguments are required: " + missing);
    for (size_t k = 3; k < pos.size(); k++) extra.push_back(pos[k]);
    if (!extra.empty()) {
        std::string s;
        for (size_t k = 0; k < extra.size(); k++) s += (k ? " " : "") + extra[k];
        usage_error("unrecognized arguments: " + s);
    }
    const std::string &out = pos[0];
    Bytes ipl = read_file(pos[1]);
    Bytes kern = read_file(pos[2]);
    Bytes fsd = read_file(fs);
    if (ipl.size() > 512) die("IPL is larger than 512 bytes");
    size_t n = (kern.size() + SEC - 1) / SEC;
    if (hd && hdd) usage_error("--hd and --hdd do not go together");
    size_t maxk = l2 ? (hd ? MAXKERN2HD : MAXKERN2) : MAXKERN;
    if (n > maxk)
        die("kernel needs " + std::to_string(n) + " sectors, only " + std::to_string(maxk) + " fit");
    if (ipl.size() < 3) die(prog + ": IPL is too short to patch");
    ipl[2] = (unsigned char)n;
    Bytes img;
    size_t fs_at;
    if (hdd) {
        // hard disk: the IPL in sectors 0-1, the RBF volume from sector 32; the kernel is the
        // file OS9Kernel of the volume, its place goes into LSN0 (DD.OPT+32: LSN, DD.OPT+35: sectors)
        size_t total = 0;
        for (const auto &t : HDTYPES)
            if (hdtype == t.name) total = t.cyls * t.heads * 32 * SEC;
        if (!total) usage_error("argument --hdd: unknown type '" + hdtype + "'");
        if (fsd.size() + 32 * SEC > total) die("file system image too large");
        size_t klsn, ksize;
        bool one;
        if (!rbf_find(fsd, "OS9Kernel", klsn, ksize, one)) die(prog + ": no file OS9Kernel in " + fs);
        if (!one) die(prog + ": OS9Kernel is not in one segment");
        if (ksize != kern.size()) die(prog + ": OS9Kernel in " + fs + " is not the kernel file");
        const size_t DDKRN = 63 + 32;
        fsd[DDKRN] = (unsigned char)(klsn >> 16);
        fsd[DDKRN + 1] = (unsigned char)(klsn >> 8);
        fsd[DDKRN + 2] = (unsigned char)klsn;
        fsd[DDKRN + 3] = (unsigned char)n;
        img.assign(total, 0);
        std::copy(ipl.begin(), ipl.end(), img.begin());
        fs_at = 32 * SEC;
    } else if (hd) {
        size_t boot = 26 * 128;
        img.assign(boot + 26 * 256 + 3952 * SEC, 0);
        std::copy(ipl.begin(), ipl.end(), img.begin());
        std::copy(kern.begin(), kern.end(), img.begin() + boot);
        fs_at = boot + 26 * 256;
        if (fsd.size() > 3952 * SEC) die("file system image too large");
    } else {
        img.assign(40 * 32 * SEC, 0);
        std::copy(ipl.begin(), ipl.end(), img.begin());
        std::copy(kern.begin(), kern.end(), img.begin() + 2 * SEC);
        fs_at = 32 * SEC;
        if (fsd.size() > 39 * 32 * SEC) die("file system image too large");
    }
    std::copy(fsd.begin(), fsd.end(), img.begin() + fs_at);
    std::ofstream o(out, std::ios::binary);
    if (!o) die(prog + ": cannot write " + out);
    o.write((const char *)img.data(), (std::streamsize)img.size());
    o.close();
    if (!o) die(prog + ": write error on " + out);
    std::printf("%s: %zu bytes, kernel %zu sectors\n", out.c_str(), img.size(), n);
    return 0;
}
