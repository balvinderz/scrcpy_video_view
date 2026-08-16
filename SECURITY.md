# Security policy

## Supported versions

Security fixes are applied to the latest released version.

## Reporting a vulnerability

Do not open a public GitHub issue for a suspected vulnerability. Use GitHub's
private vulnerability reporting feature on the repository Security tab.

Include reproduction steps, affected versions, expected impact, and any
suggested mitigation. Please avoid including real device serial numbers,
credentials, or other private data.

The plugin launches user-configured executables and communicates with an
authorized Android device through adb. Applications should only provide trusted
`adbPath`, `scrcpyPath`, and `serverPath` values.
