<img src="media/icon.png" width="96" alt="">

# Sthmux

A small Mac terminal for running several Claude Codes at once.

![Three Claudes at work. One writes a plan that shows up live on the right, another asks a question](media/demo.gif)

The name is short for "something mux", mux as in multiplexer: many terminals in one window.

## Why

I run Claude Code in several terminals at once. [cmux](https://github.com/manaflow-ai/cmux) is made for that, but it does a lot more than I need.
So I built a small app with only the parts I use.

## What it does

- **See who needs you.** Every tab has a dot, and a blue outline marks the pane to look at.

  | Dot | Claude is |
  |---|---|
  | ◐ | working |
  | ● | finished, or asking you something |
  | ○ | idle, or you have already looked |

- **Get called over.** A Mac notification tells you when a Claude finishes or has a question, unless you are in that tab already. Click it to go there.
- **Side tabs and split panes.** Drag any tab or pane to a side and it snaps into place. Right-click a tab to rename it.
- **A reader for Markdown.** ⌘-click a file name to open it next to the terminal. It updates while Claude writes, and new parts light up.
- **Picks up where you left off.** Quit or restart, and your tabs, layout and Claude chats come back.
- **Its own look, your keys.** Dark and frosted out of the box. Font and keys come from your Ghostty settings, if you have them. Press ⌘, to change anything.

It leaves your Claude, Ghostty and shell settings alone. No account, no tracking.

![A Claude asking before it creates a file, with a blue outline around its pane](media/question.png)

## Install

You need a Mac with an Apple chip, macOS 27, and [Claude Code](https://code.claude.com). The dots need zsh, the Mac's default shell.

1. Download `sthmux-1.1.zip` from [Releases](https://github.com/nlanhson/sthmux/releases) and unzip it.
2. Move `sthmux.app` to your Applications folder and open it.
3. macOS will stop it the first time, because I don't pay for an Apple developer account. Go to
   **System Settings → Privacy & Security**, scroll down and press **Open Anyway**. You only do this once.
4. Type `claude` in a tab, like you always do.

## Keys

| Keys | |
|---|---|
| ⌘T, ⌘N | New tab, new side tab |
| ⌘D, ⌘⇧D | Split right, split down |
| ⌘W, ⌘⇧W | Close the tab, close the side tab |
| ⌃⌘T | Bring back the last closed tab |
| ⌘⇧U | Go to the Claude that has waited longest |
| ⌘1 to ⌘9 | Go to a side tab |
| ⌃1 to ⌃9 | Go to a tab in the pane |
| ⌥⌘ arrows | Move between panes |
| ⌃⌘ arrows, ⌃⌘= | Resize a pane, make all equal |
| ⌘⇧Enter | Make one pane fill the window, and back |
| ⌘B | Show or hide the side panel |
| ⌘F | Find |
| ⌘, and ⌘⇧, | Open the settings, reload them |

## Settings

⌘, opens `~/.config/sthmux/config`, a text file with one `name = value` per line. The names are
[Ghostty's](https://ghostty.org/docs/config/reference), so any Ghostty theme works too:

```
theme = Gruvbox Dark
background-opacity = 1
```

Sthmux reads your Ghostty settings first, then its own look, then this file. The last one wins.

## Build it yourself

You need Xcode 27 and 6 GB of free space.

```sh
git clone https://github.com/nlanhson/sthmux.git
cd sthmux
./scripts/app.sh install
```

The first time takes a while, because it also builds the terminal engine. The app goes to `~/Applications`. Run the tests with `swift test`.

## How it is made

Swift and AppKit, with [Ghostty](https://ghostty.org)'s engine drawing the terminals. The dots come from Claude Code's own hooks, added only for
Claudes started inside Sthmux. All the layout rules live in `SthmuxCore`, apart from the Mac code.

A Linux version is next.

## License

[MIT](LICENSE). Ghostty and the other open source parts are listed in [NOTICES](NOTICES.md). Sthmux is not made by or connected to Anthropic, Ghostty or cmux.
