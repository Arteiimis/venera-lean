# Venera Lean

[![flutter](https://img.shields.io/badge/flutter-3.50.1-blue)](https://flutter.dev/)

Venera Lean is an independently maintained comic reader for Windows and Android.

It is a local comic reader that uses JavaScript scripts to access your personal comic collection, whether stored locally, on a NAS, or on other personal storage. Please do not use this software for illegal purposes.

Reading statistics, follow updates, the toolbox and reader page margins are not included. Backups use their own format and WebDAV prefix, and updates come only from [this repository's releases](https://github.com/Arteiimis/venera-lean/releases). Only Windows and Android are built and released.

## Features
- Read local comics
- Use javascript to create comic sources
- Read comics from network sources
- Manage favorite comics
- Download comics
- View comments, tags, and other information of comics if the source supports
- Login to comment, rate, and other operations if the source supports

## Downloads

Windows (portable zip) and Android (signed APKs) builds are published on the [releases page](https://github.com/Arteiimis/venera-lean/releases). The Windows zip is not code signed, so SmartScreen may warn about an unknown publisher on first launch.

## Contributing

Open an [issue](https://github.com/Arteiimis/venera-lean/issues) with a link to your fork, branch, or commits to propose a change.

## Build from source
1. Clone the repository
2. Install flutter, see [flutter.dev](https://flutter.dev/docs/get-started/install)
3. Install rust, see [rustup.rs](https://rustup.rs/)
4. Build for your platform: e.g. `flutter build apk`

## Create a new comic source
See [Comic Source](doc/comic_source.md)

## Thanks

### Tags Translation
[EhTagTranslation](https://github.com/EhTagTranslation/Database)

The Chinese translation of the manga tags and the icons some of them carry are from this project, whose database is licensed CC BY-NC-SA 4.0.

## Headless Mode
See [Headless Doc](doc/headless_doc.md)

## License

GPL-3.0, inherited from [Venera Prime](https://github.com/venera-app/venera-prime) and [Venera](https://github.com/venera-app/venera). See [LICENSE](LICENSE).

