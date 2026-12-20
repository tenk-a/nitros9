// mkdisk - build a raw FM-7 / FM77AV disk image: 2D (40 cylinders) or 2DD (80 cylinders),
// 2 sides x 16 sectors x 256 bytes.
//
//   mkdisk OUT IPL.BIN KERNEL.BIN [--fs FS.DSK] [--cyls 40|80] [--l2]
//
// Cylinder 0 is the boot cylinder: sector 0 is the IPL (byte 2, nsect, gets the number of
// kernel sectors), sectors 1-31 hold the kernel image.  With --fs the RBF file system image
// (39 cylinders on a 2D, 79 on a 2DD) is placed from cylinder 1.
// The kernel may have 20 sectors ($E800-$FBFF); with --l2 28 (Bt.Start $E000-$FBFF).
#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <iterator>
#include <string>
#include <vector>

typedef std::vector<unsigned char> Bytes;

static const size_t SEC = 256;
static const size_t CYLSEC = 32;

[[noreturn]] static void die(const std::string &msg) {
    std::fprintf(stderr, "%s\n", msg.c_str());
    std::exit(1);
}

[[noreturn]] static void usage() {
    die("usage: mkdisk OUT IPL.BIN KERNEL.BIN [--fs FS.DSK] [--cyls 40|80] [--l2]");
}

static Bytes read_file(const std::string &path) {
    std::ifstream f(path, std::ios::binary);
    if (!f) die("mkdisk: cannot open " + path);
    return Bytes((std::istreambuf_iterator<char>(f)), std::istreambuf_iterator<char>());
}

int main(int argc, char **argv) {
    std::vector<std::string> pos;
    std::string fs;
    size_t cyls = 40, maxkern = 20;
    for (int i = 1; i < argc; i++) {
        std::string a = argv[i];
        if (a == "--fs" || a == "--cyls") {
            if (++i >= argc) usage();
            if (a == "--fs") {
                fs = argv[i];
            } else {
                cyls = std::strtoul(argv[i], nullptr, 10);
                if (cyls != 40 && cyls != 80) die("mkdisk: --cyls must be 40 or 80");
            }
        } else if (a == "--l2") {
            maxkern = 28;
        } else if (a.size() > 1 && a[0] == '-') {
            usage();
        } else {
            pos.push_back(a);
        }
    }
    if (pos.size() != 3) usage();
    Bytes ipl = read_file(pos[1]);
    Bytes kern = read_file(pos[2]);
    if (ipl.size() > SEC) die("IPL is larger than one sector");
    if (ipl.size() < 3) die("mkdisk: IPL is too short to patch");
    size_t n = (kern.size() + SEC - 1) / SEC;
    if (n > maxkern)
        die("kernel needs " + std::to_string(n) + " sectors, only " + std::to_string(maxkern) + " fit below $FC00");
    ipl[2] = (unsigned char)n;
    size_t total = cyls * CYLSEC;
    Bytes img(total * SEC, 0);
    std::copy(ipl.begin(), ipl.end(), img.begin());
    std::copy(kern.begin(), kern.end(), img.begin() + SEC);
    if (!fs.empty()) {
        Bytes fsd = read_file(fs);
        if (fsd.size() > (total - CYLSEC) * SEC) die("file system image too large");
        std::copy(fsd.begin(), fsd.end(), img.begin() + CYLSEC * SEC);
    }
    std::ofstream o(pos[0], std::ios::binary);
    o.write((const char *)img.data(), (std::streamsize)img.size());
    o.close();
    if (!o) die("mkdisk: cannot write " + pos[0]);
    return 0;
}
