#!/usr/bin/env bash
set -euo pipefail
mkdir -p dist AppDir/usr/lib/relay AppDir/usr/bin AppDir/usr/share/{applications,icons/hicolor/512x512/apps}
cp -a build/linux/x64/release/bundle/. AppDir/usr/lib/relay/
cp web/icons/Icon-512.png AppDir/usr/share/icons/hicolor/512x512/apps/relay.png
cp web/icons/Icon-512.png AppDir/relay.png
cp LICENSE AppDir/usr/lib/relay/
cat > AppDir/relay.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=Relay
Comment=Share files between devices
Exec=relay
Icon=relay
Categories=Network;FileTransfer;
Terminal=false
EOF
cp AppDir/relay.desktop AppDir/usr/share/applications/
printf '%s\n' '#!/bin/sh' 'exec /usr/lib/relay/relay "$@"' > AppDir/usr/bin/relay
printf '%s\n' '#!/bin/sh' 'exec "$(dirname "$0")/usr/lib/relay/relay" "$@"' > AppDir/AppRun
chmod +x AppDir/usr/bin/relay AppDir/AppRun
mkdir -p deb/DEBIAN
cp -a AppDir/usr deb/
cat > deb/DEBIAN/control <<'EOF'
Package: relay-share
Version: 0.1.0
Architecture: amd64
Maintainer: Relay contributors <Shahal806@users.noreply.github.com>
Depends: libgtk-3-0, libsecret-1-0, libgstreamer1.0-0, libgstreamer-plugins-base1.0-0, libpulse0, pulseaudio-utils, ffmpeg, libstdc++6, libasound2t64 | libasound2, libx11-6
Recommends: gstreamer1.0-plugins-good, gstreamer1.0-libav, zenity
Description: Relay cross-platform device sharing
EOF
dpkg-deb --root-owner-group --build deb dist/relay-0.1.0-amd64.deb
dpkg-deb --info dist/*.deb
tar -czf dist/relay-0.1.0-linux-x64.tar.gz -C AppDir/usr/lib/relay .
curl -fsSL --retry 3 https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage -o tool
echo 'e8c1169c4af66c3184d7ee110713d4be04befe671fa358e2c1591ee840553b03  tool' | sha256sum -c -
chmod +x tool
ARCH=x86_64 ./tool --appimage-extract-and-run AppDir dist/Relay-0.1.0-x86_64.AppImage
chmod +x dist/*.AppImage
dist/*.AppImage --appimage-extract >/dev/null
test -x squashfs-root/usr/lib/relay/relay
ldd AppDir/usr/lib/relay/relay
