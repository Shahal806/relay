# Relay

Account-free, peer-to-peer file and clipboard sharing between phones and computers using Flutter and WebRTC.

> **Status:** In active development (source only; packaged releases are not yet published).

## Overview

Relay transfers files, folders, links, and clipboard content directly between devices on the same network or across separate networks while both devices stay online.

- **No accounts required:** Connect via QR code, temporary sharing code, sharing link, nearby discovery, or remembered trusted devices.
- **Explicit trust controls:** Incoming files require approval for new devices, with per-device controls for automatic acceptance and clipboard access.
- **Cross-platform target:** Android, Windows, Linux, and Web (built with Flutter + `flutter_webrtc`).

## Documentation

- [Product specification](docs/spec.md)
- [Implementation roadmap](docs/roadmap.md)

## Local Development

Requires the Flutter SDK (`Dart >= 3.10.0`).

```bash
flutter pub get
flutter test
```

## License

See [LICENSE](LICENSE).
