# Interface v1

This is the contract consumers pin. Additive changes are allowed within v1; a
removed flag or a changed default is v2.

## Commands

| Command | Does | Required |
| --- | --- | --- |
| `doctor` | Prints the resolved SDK, tools and Java level. | — |
| `version` | Prints `apkbuild <version>`, the value a vendored `VERSION` records. | — |
| `sdk` | Prints `ANDROID_HOME`, `ANDROID_JAR`, `ANDROID_API`, `BUILD_TOOLS` as `key=value`. | — |
| `tool NAME` | Prints the resolved path of `aapt2`, `d8`, `zipalign`, `apksigner` or `javac`, so a consumer checks a signature with the same binary the build used. | `NAME` |
| `compile` | `javac` source directories into a classes directory. | `--sources`, `--out` |
| `link` | `aapt2 compile` + `aapt2 link` a manifest into an APK base. | `--manifest`, `--out` |
| `dex` | `d8` a jar or classes directory. | `--in`, `--out` |
| `package` | Copies an APK base, adds `classes*.dex` and optional `lib/`. | `--base`, `--dex`, `--out` |
| `sign` | `zipalign` + `apksigner`. | `--in`, `--out` |
| `apk` | The whole pipeline: link, compile, dex, package, sign. | `--manifest`, `--sources`, `--out` |
| `aar` | A library AAR, sources jar, optional javadoc and POM. | `--manifest`, `--sources`, `--out`, coordinates |

`bin/apkbuild-vendor DIR` is the supported way to put the tool into a consumer:
it copies `bin/apkbuild` and `lib/apkbuild.sh` to `DIR`, writes `DIR/VERSION` and
`DIR/SHA256SUMS`, and is not part of the build interface itself.

### Common options

- `--min-sdk N` (default: `android:minSdkVersion` from the manifest, then `24`)
  and `--target-sdk N` (default: platform).
- `--version-code N` and `--version-name S`: applied only when the manifest does
  not declare them. aapt2 ignores these flags for a manifest that has the
  attribute, so a consumer's release version cannot be silently replaced by the
  tool's default of `1` / `1.0`.
- `--release N` (default `JAVA_RELEASE`, then `17`).
- `--classpath PATH` may be repeated; entries are joined with `:`.
- `--res DIR` compiles and links resources. An AAR with resources is linked
  with `aapt2 link --static-lib` and carries the original `res/` plus `R.txt`.
- `--include JAR` (APK only) may be repeated: the jar is dexed into the APK,
  which is what Gradle does with an `implementation` dependency. `--classpath`
  only resolves names and leaves the classes out of the APK.
- `--assets DIR`, `--jni DIR` (APK only). JNI is compiled for `--abi`
  (default `arm64-v8a`) with `clang --target=<abi>-linux-android<minSdk>`; the
  library is named after the directory (or after `--jni-name`), with `-` as `_`,
  so `--jni app/jni --jni-name native-terminal` becomes `libnative_terminal.so`.
- `--no-r-class` (AAR only): do not compile the generated `R` into
  `classes.jar`, the way Gradle's non-transitive AAR does not. `R.txt` still
  carries the symbols. The default keeps the `R` class, which a Gradle-free app
  can use directly.
- `--pom`, `--javadoc`, `--description`, `--url`, `--license-name`,
  `--license-url`, `--dependency G:A:V` (AAR only). The POM's SCM section names
  the repository in `--url`, not the artifact, so two artifacts of one
  repository share one SCM URL.

## Resolution

1. `ANDROID_JAR` if set; otherwise the SDK from `ANDROID_HOME`,
   `ANDROID_SDK_ROOT`, `~/android-sdk`, `/usr/lib/android-sdk`, and the platform
   `ANDROID_API` or the newest installed.
2. `aapt2`/`d8`/`zipalign`/`apksigner`: explicit variable, then `PATH`, then
   `<build-tools>/<tool>`.
3. Signing: `--keystore`/`--store-password`/`--key-alias`/`--key-password`, then
   `KEYSTORE`/`KEYSTORE_PASSWORD`/`KEY_ALIAS`/`KEY_PASSWORD`. With none set, a
   debug key is created at `~/.android/debug.keystore`.

## Output layout

```
<out>/<artifact>-<version>.aar          classes.jar, AndroidManifest.xml, R.txt, res/
<out>/<artifact>-<version>.jar          the same classes, for a test classpath
<out>/<artifact>-<version>-sources.jar
<out>/<artifact>-<version>-javadoc.jar  only with --javadoc
<out>/<artifact>-<version>.pom          only with --pom
```

The intermediate work directory is under `TMPDIR` and is removed on exit,
including on failure. The keystore is never written under the output directory.

## Failures

`set -euo pipefail` is on. A missing SDK, platform, tool, manifest, source
directory or keystore is a non-zero exit with one line naming the missing thing
and the install/override that fixes it. Commands do not continue past a failed
step, and no partial artifact is reported as built.
