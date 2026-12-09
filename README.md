# Ember

A tiny macOS menu bar app that turns your screen red in the evening, like f.lux but with no floor on how red it goes.

- One setting: **how red**. The slider runs from neutral (6500K) to **pure red (500K)**. Below 1000K, where f.lux stops, green fades out until only red is left.
- On or off, nothing in between: on from 6 pm, off at 7 am by default (both times editable). Changes fade over about a second.
- Brightness is left to the Mac's own brightness keys.
- Tints on top of each display's own ColorSync calibration. Re-applies after sleep, display changes, or anything else that resets the colors. On quit the normal colors come back.
- Global hotkeys (⌃⌥⌘): `E` on/off · `←/→` less/more red.

## Build

```bash
./build.sh            # -> build/Ember.app
./build.sh --install  # also copies to /Applications
```

Needs Xcode command-line tools and macOS 14+.

## License

MIT — see [LICENSE](LICENSE).
