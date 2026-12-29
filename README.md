# Ente Cell

Sort the faces in your [Ente Photos](https://ente.com) library against the clock.

[<img src="https://raw.githubusercontent.com/ImranR98/Obtainium/main/assets/graphics/badge_obtainium.png" alt="Get it on Obtainium" height="60">](https://apps.obtainium.imranr.dev/redirect?r=obtainium://app/%7B%22id%22%3A%22io.github.marclawclaw.ente_cell%22%2C%22url%22%3A%22https%3A%2F%2Fgithub.com%2Fmarclawclaw%2Fente-cell%22%2C%22author%22%3A%22marclawclaw%22%2C%22name%22%3A%22Ente%20Cell%22%2C%22additionalSettings%22%3A%22%7B%5C%22apkFilterRegEx%5C%22%3A%20%5C%22ente-cell-v.%2A%5C%5C%5C%5C.apk%24%5C%22%7D%22%7D)

| | | | |
|---|---|---|---|
| ![Home](docs/home.png) | ![Game](docs/game.png) | ![Picture](docs/picture.png) | ![Review](docs/review.png) |
| ![Score](docs/score.png) | ![Top runs](docs/leaderboard.png) | ![Timeline](docs/timeline.png) | |

(The faces above are drawn, not real people.)

This is an independent app. It is not made, endorsed or supported by Ente.

## How to play

1. Log in with your Ente account. The app reads your albums and the face data
   that your Ente apps have already made. If pictures are missing face data, this
   app can scan them for faces itself, on your device.
2. Pick 2 minutes, 5 minutes or no limit. Once the pictures are ready, Start game
   goes green. Tap it to see a grid of unnamed faces. Those that look like the
   people you have named come first, four people at a time.
3. Sort them:
   - **Tap** a face to see its pictures, with the face circled, the date and the
     album. Pinch to zoom, swipe for the next one, tap to go back.
   - **Tap the star** under a picture to make it a favourite, or no longer one.
     Pictures that others shared with you cannot be favourites here.
   - **Drag one face onto another** if they are the same person. The badge shows
     how many faces were merged, and a new face takes the empty place.
   - **Drag to Skip** (bottom right, or the right side) to leave a face as it is.
   - **Drag to Ignore** (bottom left, or the left side) for strangers.
   - **Undo** takes back the last move.
4. When time is up, or you tap Finish, review the result: name each face, pick a
   person you already have (the most likely ones come first), take out a wrong
   merge, ignore, or skip. Pictures you starred or unstarred are listed there too,
   to confirm or leave out.
5. Save. **Only now does anything change in Ente.** Then you get your score.

A face you name is worth 100 points, a new person 50 more, and a face you ignore
25, all times your accuracy. **Top runs** ranks your games, with a tab for each
length, and shows who was in them. It stays on this device.

**Timeline** shows how many faces are left to name and how that changed, day by
day: what you named and ignored here, and what new pictures added. The count
starts when you first sync with a version that has it; games from before are
listed without one. It stays on this device too.

Accuracy is the share of your merges and cells that you did not have to correct
in the review. Naming a face is not a correction.

Settings has the grid size (4 × 5 by default), how many pictures a face needs to
come up, whether pictures you hid in Ente are included (they are not by default),
how much space pictures may take, and buttons to clear pictures, reset
face data, delete the recognition models and group faces again.

It also shows whether Android lets the app go on loading and saving while you are
away from it, and offers to change background use, battery optimisation and Data
Saver where they get in the way.

## Install with Obtainium

[Obtainium](https://github.com/ImranR98/Obtainium) installs apps from their
GitHub releases and keeps them up to date.

1. Install Obtainium.
2. Tap the badge above on your phone. Or, in Obtainium, choose **Add App** and
   enter `https://github.com/marclawclaw/ente-cell`.
3. Tap **Add**, then **Install**. Allow Obtainium to install apps if Android asks.

You can also download the APK from the
[releases page](https://github.com/marclawclaw/ente-cell/releases).
Android 8 or newer on an ARM device is needed.

## Privacy

- The app talks to your Ente server and downloads recognition models from Ente.
  There are no analytics.
- Your password stays on your device. The login is stored encrypted with a key in
  the Android Keystore, and is not part of Android backups.
- Faces are found on the device, and names and face data are end-to-end encrypted
  before they are sent, as in Ente's own apps.
- Decrypted pictures and face data are kept in the app's private storage until
  you clear them or log out.

## How it is built

As in Ente's Android app, the screens are Flutter and the core is Rust, joined by
[flutter_rust_bridge](https://github.com/fzyzcjy/flutter_rust_bridge). The core
uses Ente's own crates, pinned to one revision, for logging in, encryption, face
recognition, grouping and storage. This is not a fork of their app.

| Path | What |
|---|---|
| `lib/game` | Rules, review and score, in plain Dart |
| `lib/ui`, `lib/data` | Screens, settings and the link to the core |
| `rust` | The core |
| `rust_builder`, `cargokit` | Builds the core with Gradle, as Ente does |

### On Fedora

```sh
sudo dnf install git curl unzip xz java-17-openjdk-devel golang gcc gcc-c++ clang cmake ninja-build
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh
```

If `java-17-openjdk-devel` is not in your Fedora release, install Temurin 17 from
[Adoptium](https://adoptium.net/installation/linux/) instead. Then install
[Flutter](https://docs.flutter.dev/install) 3.50 and the Android SDK, and:

```sh
flutter test                                          # rules and screens
(cd rust && cargo test --lib)                         # core
(cd rust && cargo test --test server -- --ignored)    # core against a real Ente server
flutter build apk --release --target-platform android-arm64   # signed for trying out only
```

The server test builds Ente's server, so it needs Go, and it must not run as root.

After changing `rust/src/api`, regenerate the bindings:

```sh
cargo install flutter_rust_bridge_codegen --version 2.13.0 --locked
flutter_rust_bridge_codegen generate
```

### Releasing

Raise both parts of `version` in `pubspec.yaml` (`0.1.0+1` → `0.2.0+2`), push, and
run the **Release** workflow on `main` or push the tag `v0.2.0`. It runs the tests,
signs the APK that they built, checks the certificate and publishes it.

The signing key needs a backup: without it, installed apps can never be updated
again. The workflow reads it from an environment, so that only `main` and version
tags can use it. Under **Settings → Environments**, make `release`, allow only the
branch `main` and the tags `v*` to deploy, and add these environment secrets:

| Secret | Value |
|---|---|
| `SIGNING_KEY` | The output of `base64 -w0 people-game.jks` |
| `SIGNING_PASSWORD` | The keystore's password |

Every release is signed with the certificate that has this SHA-256 fingerprint:

```
19:8B:F2:61:9E:2B:1B:01:D4:47:84:D4:DE:56:5D:E9:DB:3B:0C:18:50:E0:58:14:E1:39:F7:13:B4:6D:6A:29
```

## Licence

[AGPL-3.0](LICENSE), because the core is built on Ente's crates, which are under
that licence. `cargokit` is under its [own licence](cargokit/LICENSE).
