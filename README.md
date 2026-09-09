# Unquarantine

A small native macOS app for removing the `com.apple.quarantine` extended attribute from an application bundle.

## Use

Open Unquarantine and choose an unverified `.app` in the Open dialog. Unquarantine runs the equivalent of:

```sh
xattr -dr com.apple.quarantine "/path/to/App.app"
```

The path is passed directly to `/usr/bin/xattr`; it is not evaluated by a shell. On success, macOS shows a notification such as:

> App "Example" is out of quarantine

The Open dialog starts at `/Applications`, where one `.app` bundle can be selected. If the selected app has no quarantine attribute, macOS instead shows:

> App "Example" was not in quarantine

## Build

Requires Xcode 26 or later on Apple Silicon. The build contains Apple Silicon (`arm64`) code only:

```sh
./build.sh
```

The ad-hoc signed application is created at `build/Unquarantine.app`.

You can also build it as a normal Xcode project:

```sh
xcodebuild -project Unquarantine.xcodeproj -scheme Unquarantine -configuration Release build
```

The deployment target is macOS 26.0, and it is compatible with later macOS releases including macOS 27. Each released update increments the patch version.

## Security note

Removing quarantine bypasses a macOS safety check. Only use Unquarantine with applications you trust and obtained from a source you can verify.
