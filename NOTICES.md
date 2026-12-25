# Notices

Sthmux is MIT licensed, see `LICENSE`. It is built with the work of others. The full license texts are in
`Resources/licenses`, and in every copy of the app under `Contents/Resources/licenses`.

- **[Ghostty](https://github.com/ghostty-org/ghostty)** v1.4.0, MIT. The terminal engine, its themes, shell setup and
  terminfo. `TerminalView.swift`, `Keys.swift` and `Clipboard.swift` follow its Mac app.
- **[swift-cmark](https://github.com/swiftlang/swift-cmark)**, BSD 2-Clause. Turns Markdown into pages for the reader.

Inside the Ghostty engine:

- MIT: libxev, zig-objc, uucode, Dear ImGui, Dear Bindings, simdutf, Wuffs, the Zig standard library
- BSD and similar: FreeType (FTL), Highway, libpng, Oniguruma, zlib, glslang, Hoehrmann's UTF-8 decoder, Unicode data
- Apache 2.0: SPIRV-Cross
- MPL 2.0: [z2d](https://github.com/vancluever/z2d), unchanged
- Fonts: JetBrains Mono (OFL 1.1), Symbols Nerd Font (MIT)

Next to it, as separate files the shell reads:

- Color themes from iTerm2-Color-Schemes, MIT
- bash-preexec, MIT
- Ghostty's bash and zsh shell setup, which started as Kitty's, GPL 3.0. They are plain, unchanged scripts in
  `Contents/Resources/ghostty/shell-integration`

Portions of this software are copyright © The FreeType Project (www.freetype.org). All rights reserved.
