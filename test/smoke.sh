#!/bin/sh
# Builds the fixture app and library with bin/apkbuild and checks the artifacts.
if [ -z "${BASH_VERSION:-}" ]; then
    exec bash "$0" "$@"
fi
#
#   bash test/smoke.sh                  # uses the default SDK discovery
#   ANDROID_HOME=/opt/android-sdk bash test/smoke.sh
#
# This is the tool's contract test: an APK that installs and runs, and an AAR
# whose classes.jar can be dexed on its own and whose R.txt names its resource.
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
apkbuild=$root/bin/apkbuild
work=$(mktemp -d "${TMPDIR:-/tmp}/apkbuild-smoke.XXXXXX")
# shellcheck disable=SC2064
trap "rm -rf '$work'" EXIT

echo "== doctor"
"$apkbuild" doctor

echo "== apk"
"$apkbuild" apk \
    --manifest "$root/test/fixture/AndroidManifest.xml" \
    --sources "$root/test/fixture/src" \
    --res "$root/test/fixture/res" \
    --assets "$root/test/fixture/assets" \
    --out "$work/fixture.apk" \
    --min-sdk 24 --version-code 7 --version-name 1.2.3

python3 - "$work/fixture.apk" <<'PY'
import sys, zipfile
apk = zipfile.ZipFile(sys.argv[1])
names = set(apk.namelist())
for want in ('AndroidManifest.xml', 'classes.dex', 'resources.arsc',
             'assets/note.txt'):
    if want not in names:
        sys.exit(f"APK is missing {want}: {sorted(names)}")
if not any(n.startswith('META-INF/') for n in names):
    sys.exit("APK is not signed: no META-INF signature files")
print(f"apk entries: {len(names)}")
PY
"$("$apkbuild" tool apksigner)" verify "$work/fixture.apk"

# aapt2's --version-code/--version-name fill in only when the manifest declares
# none: a manifest that has them keeps them. Both directions matter — an app
# whose version lives in its manifest must not be rebuilt as version 1, and an
# app that relies on the flags must still get them.
python3 - "$root/test/fixture/AndroidManifest.xml" "$work/no-version.xml" <<'PY'
import re, sys
text = open(sys.argv[1], encoding='utf-8').read()
text = re.sub(r'\s+android:versionCode="[^"]*"', '', text)
text = re.sub(r'\s+android:versionName="[^"]*"', '', text)
with open(sys.argv[2], 'w', encoding='utf-8') as out:
    out.write(text)
PY
"$apkbuild" apk \
    --manifest "$work/no-version.xml" \
    --sources "$root/test/fixture/src" \
    --res "$root/test/fixture/res" \
    --out "$work/flags-version.apk" \
    --min-sdk 24 --version-code 7 --version-name 1.2.3

python3 - "$work/fixture.apk" "$work/flags-version.apk" "$("$apkbuild" tool aapt2)" <<'PY'
import subprocess, sys
def badging(apk):
    return subprocess.run([sys.argv[3], 'dump', 'badging', apk],
                          check=True, capture_output=True, text=True).stdout
manifest, flags = badging(sys.argv[1]), badging(sys.argv[2])
for want in ("versionCode='9'", "versionName='0.9.0'"):
    if want not in manifest:
        sys.exit(f"a declared {want} was replaced: {manifest.splitlines()[0]}")
for want in ("versionCode='7'", "versionName='1.2.3'"):
    if want not in flags:
        sys.exit(f"a missing {want} was not supplied: {flags.splitlines()[0]}")
print("versions: the manifest wins, the flags fill a gap")
PY

echo "== aar"
"$apkbuild" aar \
    --manifest "$root/test/fixture-lib/AndroidManifest.xml" \
    --sources "$root/test/fixture-lib/src" \
    --res "$root/test/fixture-lib/res" \
    --out "$work" \
    --group io.github.mbanucu --artifact apkbuild-fixture --version 0.1.0 \
    --pom --javadoc \
    --description "apkbuild contract fixture" \
    --url "https://github.com/MBanucu/termux-apkbuild"

python3 - "$work/apkbuild-fixture-0.1.0.aar" "$work/apkbuild-fixture-0.1.0.pom" <<'PY'
import io, sys, zipfile
aar = zipfile.ZipFile(sys.argv[1])
names = set(aar.namelist())
for want in ('AndroidManifest.xml', 'classes.jar', 'R.txt', 'res/values/strings.xml'):
    if want not in names:
        sys.exit(f"AAR is missing {want}: {sorted(names)}")
if not aar.read('R.txt').strip():
    sys.exit("AAR has an empty R.txt")
classes = zipfile.ZipFile(io.BytesIO(aar.read('classes.jar')))
if 'com/example/apkbuildlib/Greeting.class' not in classes.namelist():
    sys.exit("AAR classes.jar does not contain Greeting.class")
if 'com/example/apkbuildlib/R.class' not in classes.namelist():
    sys.exit("AAR classes.jar does not contain the generated R.class")
with open(sys.argv[2], encoding='utf-8') as f:
    pom = f.read()
for want in ('<artifactId>apkbuild-fixture</artifactId>', '<version>0.1.0</version>',
             '<packaging>aar</packaging>',
             '<developerConnection>scm:git:git@github.com:MBanucu/termux-apkbuild.git</developerConnection>'):
    if want not in pom:
        sys.exit(f"POM is missing {want}")
if 'apkbuild-fixture.git' in pom:
    sys.exit("POM's SCM section names the artifact as a repository")
print(f"aar entries: {len(names)}")
PY

# An implementation dependency: on the compile classpath, and dexed into the
# APK. A Gradle-free app gets the second part from --include.
"$apkbuild" apk \
    --manifest "$root/test/fixture/AndroidManifest.xml" \
    --sources "$root/test/fixture/src" \
    --res "$root/test/fixture/res" \
    --classpath "$work/apkbuild-fixture-0.1.0.jar" \
    --include "$work/apkbuild-fixture-0.1.0.jar" \
    --out "$work/with-dependency.apk" \
    --version-code 9 --version-name 0.9.0 >/dev/null

"$apkbuild" apk \
    --manifest "$root/test/fixture/AndroidManifest.xml" \
    --sources "$root/test/fixture/src" \
    --res "$root/test/fixture/res" \
    --out "$work/without-dependency.apk" \
    --version-code 9 --version-name 0.9.0 >/dev/null

python3 - "$work/with-dependency.apk" "$work/without-dependency.apk" <<'PY'
import sys, zipfile
def has(apk, descriptor):
    data = zipfile.ZipFile(apk).read('classes.dex')
    return descriptor.encode() in data
want = 'Lcom/example/apkbuildlib/Greeting;'
if not has(sys.argv[1], want):
    sys.exit("--include did not dex the dependency jar into the APK")
if has(sys.argv[2], want):
    sys.exit("the dependency appeared without --include")
print("include: the dependency is dexed in, and only when asked for")
PY

echo "== aar without the generated R class"
"$apkbuild" aar \
    --manifest "$root/test/fixture-lib/AndroidManifest.xml" \
    --sources "$root/test/fixture-lib-nor/src" \
    --res "$root/test/fixture-lib/res" \
    --out "$work/nor" \
    --group io.github.mbanucu --artifact apkbuild-fixture --version 0.1.0 \
    --no-r-class >/dev/null

python3 - "$work/nor/apkbuild-fixture-0.1.0.aar" <<'PY'
import io, sys, zipfile
aar = zipfile.ZipFile(sys.argv[1])
if not aar.read('R.txt').strip():
    sys.exit("--no-r-class dropped the R.txt symbols too")
classes = zipfile.ZipFile(io.BytesIO(aar.read('classes.jar')))
names = classes.namelist()
if any(name.endswith('/R.class') or name.endswith('/R$string.class') for name in names):
    sys.exit(f"--no-r-class still compiled {[n for n in names if 'R' in n]}")
if 'com/example/apkbuildlibnor/Plain.class' not in names:
    sys.exit("--no-r-class dropped the library's own classes")
print("no-r-class: R.txt kept, R class not compiled")
PY

echo "== vendor"
"$root/bin/apkbuild-vendor" "$work/vendor" >/dev/null
same=$("$work/vendor/bin/apkbuild" version)
source=$("$apkbuild" version)
[ "$same" = "$source" ] || { echo "vendored tool reports '$same', source '$source'" >&2; exit 1; }
grep -q "$source" "$work/vendor/VERSION" || { echo "vendored VERSION does not name $source" >&2; exit 1; }
( cd "$work/vendor" && sha256sum -c SHA256SUMS >/dev/null )
echo "vendored $source: same version, checksums intact"

echo "OK: apk, aar, pom and javadoc built"
