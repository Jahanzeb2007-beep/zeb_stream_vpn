#!/usr/bin/env python3
"""Run AFTER `flutter create --platforms=android .`

Turns the freshly generated android/ folder into the ZEB Stream VPN project:
package id, minSdk, permissions, label, MainActivity, gradle memory.
Fails loudly (non-zero exit) if an expected pattern is missing, so a silent
half-patched build can never happen.
"""
import glob
import os
import re
import shutil
import sys

PKG = os.environ.get("ZEB_VPN_PACKAGE", "com.zeb.streamvpn")
LABEL = "ZEB Stream VPN"
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ANDROID = os.path.join(ROOT, "android")
APP = os.path.join(ANDROID, "app")


def fail(msg):
    print("PREPARE ERROR: " + msg)
    sys.exit(1)


def read(p):
    with open(p, encoding="utf-8") as f:
        return f.read()


def write(p, s):
    with open(p, "w", encoding="utf-8") as f:
        f.write(s)


def patch_gradle():
    kts = os.path.join(APP, "build.gradle.kts")
    groovy = os.path.join(APP, "build.gradle")
    if os.path.exists(kts):
        path, is_kts = kts, True
    elif os.path.exists(groovy):
        path, is_kts = groovy, False
    else:
        fail("android/app/build.gradle(.kts) not found")
    s = read(path)

    # namespace + applicationId
    if is_kts:
        s, n1 = re.subn(r'namespace\s*=\s*"[^"]*"', 'namespace = "%s"' % PKG, s)
        s, n2 = re.subn(r'applicationId\s*=\s*"[^"]*"', 'applicationId = "%s"' % PKG, s)
        s, n3 = re.subn(r'minSdk\s*=\s*[^\n]+', 'minSdk = 26', s)
    else:
        s, n1 = re.subn(r'namespace\s*(=)?\s*["\'][^"\']*["\']', 'namespace "%s"' % PKG, s)
        s, n2 = re.subn(r'applicationId\s*(=)?\s*["\'][^"\']*["\']', 'applicationId "%s"' % PKG, s)
        s, n3 = re.subn(r'minSdkVersion\s+[^\n]+', 'minSdkVersion 26', s)
    if not (n1 and n2 and n3):
        fail("could not patch namespace/applicationId/minSdk (%s,%s,%s)" % (n1, n2, n3))

    # Java 17 (libbox + plugin are built for 17)
    s = re.sub(r'VERSION_1_8|VERSION_11', 'VERSION_17', s)
    s = re.sub(r'jvmTarget\s*=\s*"(1\.8|11)"', 'jvmTarget = "17"', s)

    # No R8/shrinking: the Go bridge (gomobile) is looked up by name via JNI.
    if is_kts:
        s, n4 = re.subn(r'(buildTypes\s*\{\s*release\s*\{)',
                        r'\1\n            isMinifyEnabled = false\n            isShrinkResources = false', s, count=1)
    else:
        s, n4 = re.subn(r'(buildTypes\s*\{\s*release\s*\{)',
                        r'\1\n            minifyEnabled false\n            shrinkResources false', s, count=1)
    if not n4:
        fail("could not find buildTypes { release { in build.gradle")

    # OpenVPN runs as its own process from libovpnexec.so, so native libraries
    # must be extracted at install time (openvpn_flutter requirement).
    if "useLegacyPackaging" not in s:
        s, n5 = re.subn(
            r'(?m)^(android\s*\{)[ \t]*$',
            r'\1\n    packaging {\n        jniLibs {\n            useLegacyPackaging = true\n        }\n    }',
            s, count=1)
        if not n5:
            fail("could not find android { block to enable useLegacyPackaging")

    # Release signing (APK installs normally, never the debug key).
    # The workflow exports ZEB_KEYSTORE_PATH / _PASSWORD / ZEB_KEY_ALIAS / _PASSWORD.
    if os.environ.get("ZEB_KEYSTORE_PATH"):
        if is_kts:
            block = (
                '\n    signingConfigs {\n'
                '        create("release") {\n'
                '            storeFile = file(System.getenv("ZEB_KEYSTORE_PATH"))\n'
                '            storePassword = System.getenv("ZEB_KEYSTORE_PASSWORD")\n'
                '            keyAlias = System.getenv("ZEB_KEY_ALIAS")\n'
                '            keyPassword = System.getenv("ZEB_KEY_PASSWORD")\n'
                '        }\n'
                '    }'
            )
            sign_line = 'signingConfig = signingConfigs.getByName("release")'
        else:
            block = (
                '\n    signingConfigs {\n'
                '        release {\n'
                '            storeFile file(System.getenv("ZEB_KEYSTORE_PATH"))\n'
                '            storePassword System.getenv("ZEB_KEYSTORE_PASSWORD")\n'
                '            keyAlias System.getenv("ZEB_KEY_ALIAS")\n'
                '            keyPassword System.getenv("ZEB_KEY_PASSWORD")\n'
                '        }\n'
                '    }'
            )
            sign_line = 'signingConfig signingConfigs.release'
        s, n6 = re.subn(r'(?m)^(android\s*\{)[ \t]*$', lambda m: m.group(1) + block, s, count=1)
        if not n6:
            fail("could not add signingConfigs block")
        s = re.sub(r'(?m)^[ \t]*signingConfig\s*=?\s*signingConfigs\.(getByName\("debug"\)|debug)[ \t]*\n', '', s)
        s, n7 = re.subn(r'(buildTypes\s*\{\s*release\s*\{)', lambda m: m.group(1) + '\n            ' + sign_line, s, count=1)
        if not n7:
            fail("could not attach release signingConfig")
    else:
        print("WARNING: ZEB_KEYSTORE_PATH not set - release APK will use the debug key")
    write(path, s)
    print("patched", path)


def patch_main_activity():
    for old in glob.glob(os.path.join(APP, "src", "main", "*", "**", "MainActivity.*"), recursive=True):
        os.remove(old)
        print("removed", old)
    dest_dir = os.path.join(APP, "src", "main", "kotlin", *PKG.split("."))
    os.makedirs(dest_dir, exist_ok=True)
    src = read(os.path.join(ROOT, "android_overlay", "MainActivity.kt"))
    src = src.replace("package com.zeb.streamvpn", "package " + PKG, 1)
    write(os.path.join(dest_dir, "MainActivity.kt"), src)
    print("wrote MainActivity.kt in", dest_dir)


def patch_manifest():
    path = os.path.join(APP, "src", "main", "AndroidManifest.xml")
    s = read(path)
    perms = [
        "android.permission.INTERNET",
        "android.permission.ACCESS_NETWORK_STATE",
        "android.permission.QUERY_ALL_PACKAGES",
        "android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS",
        "android.permission.CAMERA",
    ]
    block = "".join(
        '    <uses-permission android:name="%s" />\n' % p
        for p in perms if p not in s
    )
    block += '    <uses-feature android:name="android.hardware.camera" android:required="false" />\n'
    if "<application" not in s:
        fail("<application not found in manifest")
    s = s.replace("<application", block + "    <application", 1)
    s, n = re.subn(r'android:label="[^"]*"', 'android:label="%s"' % LABEL, s, count=1)
    if not n:
        fail("android:label not found in manifest")
    if "android:allowBackup" not in s:
        s = s.replace("<application", '<application android:allowBackup="false" android:usesCleartextTraffic="true"', 1)
    write(path, s)
    print("patched", path)


def patch_gradle_properties():
    path = os.path.join(ANDROID, "gradle.properties")
    s = read(path) if os.path.exists(path) else ""
    s = re.sub(r'(?m)^org\.gradle\.jvmargs=.*\n?', '', s)
    s += "\norg.gradle.jvmargs=-Xmx5G -XX:MaxMetaspaceSize=2G -XX:+HeapDumpOnOutOfMemoryError\n"
    write(path, s)
    print("patched", path)


if __name__ == "__main__":
    if not os.path.isdir(APP):
        fail("android/app not found - run `flutter create --platforms=android .` first")
    patch_gradle()
    patch_main_activity()
    patch_manifest()
    patch_gradle_properties()
    print("PREPARE OK:", PKG)
