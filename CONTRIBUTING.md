# Contributing

Thanks for helping improve `scrcpy_video_view`.

## Before opening an issue

- Search existing issues first.
- Verify that `adb devices -l` lists the device as authorized.
- Include the scrcpy, Flutter, macOS, Android, and device versions.
- Include the controller logs after removing device serials and other sensitive
  information.

Use GitHub's bug report form for runtime failures and compatibility problems.
Use a normal issue for focused feature proposals.

## Development setup

1. Install Flutter with macOS desktop support, adb, and scrcpy.
2. Run `flutter pub get` from the repository root.
3. Run the automated checks:

   ```sh
   dart format --output=none --set-exit-if-changed .
   flutter analyze
   flutter test
   cd example
   flutter pub get
   flutter test
   flutter build macos --debug
   ```

4. For live testing, connect an authorized Android device and run
   `flutter run -d macos` from `example/`.

## Pull requests

- Keep changes focused and explain their user-visible effect.
- Add or update tests for protocol parsing and method-channel behavior.
- Update the README and changelog when public behavior changes.
- Do not commit build outputs, IDE metadata, device identifiers, or logs.
- Confirm that adb forwards and the temporary server are removed after testing.

By contributing, you agree that your contribution is licensed under the
repository's BSD 3-Clause License.
