#!/bin/bash
# Makes the two zips from package/ (rebuild package/CampingSet/CampingSet.pck first with pack.gd, see the README):
#   out/CampingSet-mod.zip         the CampingSet folder to drop into GDWeave/mods
#   out/CampingSet-<version>.zip   the Thunderstore upload
set -e
cd "$(dirname "$0")"
mkdir -p out
V=$(python3 -c "import json;print(json.load(open('thunderstore/manifest.json'))['version_number'])")
rm -f out/CampingSet-mod.zip out/CampingSet-$V.zip
(cd package && zip -qr ../out/CampingSet-mod.zip CampingSet)
T=$(mktemp -d)
cp thunderstore/manifest.json thunderstore/README.md thunderstore/CHANGELOG.md thunderstore/icon.png $T/
cp LICENSE $T/
mkdir -p $T/GDWeave/mods/CampingSet
cp package/CampingSet/manifest.json package/CampingSet/CampingSet.pck $T/GDWeave/mods/CampingSet/
(cd $T && zip -qr - .) > out/CampingSet-$V.zip
rm -rf $T
echo "out/CampingSet-mod.zip"
echo "out/CampingSet-$V.zip"
