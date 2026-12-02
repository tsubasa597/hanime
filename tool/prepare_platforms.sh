#!/usr/bin/env bash
# Generates the platform folders that are not committed, then applies the
# app's settings on top of Flutter's templates: name, network access, icons,
# window size and release signing. Used by CI; also works locally. Safe to
# run more than once.
#
#   tool/prepare_platforms.sh [platform,...]   (default: all)
set -euo pipefail

cd "$(dirname "$0")/.."
platforms="${1:-android,ios,macos,windows,linux}"
name=Han1meViewer

flutter create . \
  --org io.github.tsubasa597 \
  --project-name hanime \
  --platforms="$platforms" \
  --no-pub

# Copies the files under tool/platform/<platform> over the generated folder.
overlay() {
  if [[ -d "tool/platform/$1" ]]; then
    cp -R "tool/platform/$1/." "$1/"
  fi
}

if [[ "$platforms" == *android* ]]; then
  manifest=android/app/src/main/AndroidManifest.xml
  if ! grep -q 'android.permission.INTERNET' "$manifest"; then
    perl -0pi -e 's#(<manifest[^>]*>)#$1\n    <uses-permission android:name="android.permission.INTERNET" />#' "$manifest"
  fi
  perl -pi -e "s#android:label=\"hanime\"#android:label=\"$name\"\n        android:allowBackup=\"false\"#" "$manifest"
  # The adaptive H-chan icon replaces the template's PNG icons; both sets
  # under one name would clash at build time.
  rm -f android/app/src/main/res/mipmap-*/ic_launcher.png
  overlay android
  # Sign release builds with the keystore at $HANIME_KEYSTORE, when CI sets it.
  gradle=android/app/build.gradle.kts
  if ! grep -q 'Release signing (appended by tool/prepare_platforms.sh)' "$gradle"; then
    cat tool/android/release-signing.gradle.kts >> "$gradle"
  fi
fi

if [[ "$platforms" == *ios* ]]; then
  overlay ios
  plist=ios/Runner/Info.plist
  /usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName $name" "$plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleName $name" "$plist"
  # The keychain group that flutter_secure_storage stores the cookie under.
  pbxproj=ios/Runner.xcodeproj/project.pbxproj
  if ! grep -q 'CODE_SIGN_ENTITLEMENTS' "$pbxproj"; then
    perl -pi -e 's#^(\s*)(PRODUCT_BUNDLE_IDENTIFIER = io\.github\.tsubasa597\.hanime;)#$1CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements;\n$1$2#' "$pbxproj"
  fi
fi

if [[ "$platforms" == *macos* ]]; then
  overlay macos
  # The macOS app is sandboxed: without this entitlement every request fails.
  for f in macos/Runner/DebugProfile.entitlements macos/Runner/Release.entitlements; do
    /usr/libexec/PlistBuddy -c 'Add :com.apple.security.network.client bool true' "$f" 2>/dev/null ||
      /usr/libexec/PlistBuddy -c 'Set :com.apple.security.network.client true' "$f"
  done
  perl -pi -e "s#^PRODUCT_NAME = hanime\$#PRODUCT_NAME = $name#" macos/Runner/Configs/AppInfo.xcconfig
  perl -pi -e "s#hanime\.app#$name.app#g; s#/hanime\"#/$name\"#g" \
    macos/Runner.xcodeproj/project.pbxproj \
    macos/Runner.xcodeproj/xcshareddata/xcschemes/Runner.xcscheme
  perl -pi -e 's#width="800" height="600"#width="1280" height="800"#g' macos/Runner/Base.lproj/MainMenu.xib
fi

if [[ "$platforms" == *windows* ]]; then
  overlay windows
  perl -pi -e "s#\"hanime\" \"\\\\0\"#\"$name\" \"\\\\0\"#" windows/runner/Runner.rc
  perl -pi -e "s#Size size\(1280, 720\)#Size size(1280, 800)#; s#L\"hanime\"#L\"$name\"#" windows/runner/main.cpp
fi

if [[ "$platforms" == *linux* ]]; then
  perl -pi -e "s#gtk_window_set_default_size\(window, 1280, 720\)#gtk_window_set_default_size(window, 1280, 800)#; s#\"hanime\"\)#\"$name\")#" linux/runner/my_application.cc
fi

echo "Platforms ready: $platforms"
