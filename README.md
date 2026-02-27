# OpenHood OBD-2 Core

A secure, offline-first OBD-2 communication library for Flutter.

## Features

- **4-Layer Security Architecture**: Actively blocks dangerous commands (like Mode 04/08) to ensure vehicle safety.
- **Offline-First**: Reads real-time diagnostic data without requiring an internet connection.
- **Multi-Protocol Support**: Handles various OBD-2 protocols via ELM327 adapters (Bluetooth, WiFi, USB).
- **Diagnostic Trouble Codes (DTC)**: Parses and interprets error codes.

## Installation

Add this package to your `pubspec.yaml` as a git dependency:

```yaml
dependencies:
  openhood_obd_core:
    git:
      url: https://github.com/3lehr/openhood_obd_core.git
```

## License

MIT License
