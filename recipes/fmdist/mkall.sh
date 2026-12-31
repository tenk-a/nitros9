#!/bin/sh
# Builds every distribution recipe (recipes/*/ni*) and gathers the disks in diskimage/:
# .d77 (base, mix), .dsk (the DriveWire host volume of a mix), .img (hd).  There base mix hd
# become the level and bt mx _hdd: ni11mix -> ni11l2mx.d77, ni11hd -> ni11l2_hdd.img; basek (kanji): bk.
#   mkall.sh [NAME...]     e.g.  mkall.sh ni11mix ni20mix
set -e
N=$(cd "$(dirname "$0")/../.." && pwd)
export NITROS9DIR=$N
mkdir -p $N/diskimage
pub() {
    case $1 in
    ni77*|nil3*|nis1*) l=l1 ;;
    *) l=l2 ;;
    esac
    echo "$1" | sed -e "s/basek$/${l}bk/; s/base$/${l}bt/; s/mix$/${l}mx/; s/hd$/${l}_hdd/"
}
if [ $# -eq 0 ]; then
    set -- $(cd $N/recipes && ls -d */ni*/ | xargs -n1 basename | sort)
fi
for name in "$@"; do
    r=$(ls -d $N/recipes/*/$name)
    echo "== $name"
    make -C $r > $r/build.log 2>&1 || { echo "$name: build failed, see $r/build.log"; exit 1; }
    for e in d77 dsk img; do
        if [ -f $r/$name.$e ]; then cp $r/$name.$e $N/diskimage/$(pub $name).$e; fi
    done
done
ls -l $N/diskimage
