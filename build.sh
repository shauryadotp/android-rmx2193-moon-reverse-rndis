#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
root=$PWD
tools=${BUILD_TOOLS:-"$root/toolchain/android-14"}
framework=${FRAMEWORK_APK:-"$root/inputs/framework-res.apk"}
[[ -r "$framework" ]] || { echo "Missing Moon's framework-res.apk: $framework" >&2; exit 1; }
for tool in aapt2 zipalign apksigner; do
    [[ -x "$tools/$tool" ]] || { echo "Missing build tool: $tools/$tool" >&2; exit 1; }
done
mkdir -p build
stage=$(mktemp -d "$root/build/work.XXXXXX")
trap 'rm -rf -- "$stage"' EXIT
install -d -m 700 keys
if [[ ! -f keys/overlay.p12 ]]; then
    (
        umask 077
        openssl rand -hex 32 > keys/password
        keytool -genkeypair -storetype PKCS12 -keystore keys/overlay.p12 \
            -storepass:file keys/password -alias overlay -keyalg RSA -keysize 3072 \
            -validity 3650 -dname "CN=Moon USB reverse tether"
    )
fi

module="$stage/module"
mkdir -p "$module"
cp module/{module.prop,customize.sh} "$module/"
for name in Ethernet Tethering; do
    src="$root/overlays/$name"
    work="$stage/$name"
    dest="$module/system/product/overlay/MoonReverse$name"
    mkdir -p "$work" "$dest"
    "$tools/aapt2" compile --dir "$src/res" -o "$work/compiled.zip"
    "$tools/aapt2" link -I "$framework" --manifest "$src/AndroidManifest.xml" \
        --no-resource-deduping --no-resource-removal -o "$work/unsigned.apk" "$work/compiled.zip"
    "$tools/zipalign" -f 4 "$work/unsigned.apk" "$work/aligned.apk"
    apk="$dest/MoonReverse$name.apk"
    "$tools/apksigner" sign --ks keys/overlay.p12 --ks-pass file:keys/password \
        --v4-signing-enabled false --out "$apk" "$work/aligned.apk"
    "$tools/apksigner" verify "$apk"
done

zipfile=Moon-Reverse-USB-Magisk.zip
(cd "$module" && zip -qr "$stage/$zipfile" module.prop customize.sh system)
unzip -tq "$stage/$zipfile"
mv "$stage/$zipfile" "build/$zipfile"
sha256sum "build/$zipfile"
