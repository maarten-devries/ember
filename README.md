# Ember

A tiny macOS menu bar app that warms (and dims) your screen, like f.lux but with no floor on how warm it goes.

- Temperature from 6500K down to **500K = pure red**. Below 1000K, where f.lux stops, green fades out until only red is left.
- Software dimming down to 5%. This goes below the display's lowest hardware brightness.
- Three-phase schedule (Day → Evening → Late night) with smooth fades. Or use Manual mode with presets (Candle, Ember, Deep red, Cave).
- Tints on top of each display's own ColorSync calibration. Re-applies after sleep, display changes, or anything else that resets the colors. On quit the normal colors come back.
- Global hotkeys (⌃⌥⌘): `E` on/off · `←/→` warmer/cooler · `↓/↑` dimmer/brighter · `S` back to schedule.

## Build

```bash
./build.sh            # -> build/Ember.app
./build.sh --install  # also copies to /Applications
```

Needs Xcode command-line tools and macOS 14+.

## License

MIT — see [LICENSE](LICENSE).
