## 0.0.1

- Initial macOS release.
- Stream scrcpy H.264 packets directly over an adb-forwarded socket.
- Decode frames with VideoToolbox and render them as a Flutter texture.
- Discover authorized adb devices and configure size, frame rate, and bitrate.
- Clean up adb forwarding and the temporary server on normal and forced exit.
- Expose typed `ScrcpyVideoErrorCode` failures for targeted setup and
  compatibility guidance.
