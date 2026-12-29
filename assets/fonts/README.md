# Fonts

Both families are open source (SIL Open Font License 1.1) and were downloaded from the
[google/fonts](https://github.com/google/fonts) repository:

- **Yatra One** (`YatraOne-Regular.ttf`) — display / wordmark. Latin + Devanagari.
  Source: `ofl/yatraone/`.
- **Hind** (`Hind-Regular.ttf`, `Hind-Medium.ttf`, `Hind-SemiBold.ttf`, `Hind-Bold.ttf`) — UI text.
  Latin + Devanagari. Source: `ofl/hind/`.

They were chosen because both cover Latin and Devanagari, so a future Hindi locale will render
with the same typography. `UITheme` adds Godot's built-in fallback font after them for other scripts.
