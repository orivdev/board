<p align="center">
  <img src="Assets/Icon.png" width="128" height="128" alt="Oriv Board icon">
</p>

<h1 align="center">Oriv Board</h1>

<p align="center">
  See and steer every project your coding agents work on, from your Mac or iPhone.<br>
  Part of the <a href="https://oriv.dev">Oriv</a> app family alongside <a href="https://github.com/orivdev/browser">Oriv Browser</a>, <a href="https://github.com/orivdev/pulse">Oriv Pulse</a> and <a href="https://github.com/orivdev/layer">Oriv Layer</a>.
</p>

Agents work on many projects, on several machines, all day. Oriv Board shows what moved, what is stuck and what needs you, and lets you answer from wherever you are.

- **Today:** the questions waiting for you, what is moving, and what finished.
- **One chat for everything, and one for each project.** Your message goes to an agent in [T3 Code](https://t3.codes), which passes work on to the right session. A chat stays in one thread. It never opens extra ones without asking you.
- **Projects:** found by themselves from T3 Code on every linked machine, with pull request checks, tech stack, a short summary and the design system read from the code.
- **Library:** your usual tech stacks, designs and working agreements. New projects start from them, saved in files that Claude Code, Codex and Antigravity read.
- **Machines:** processor, memory, storage, and the jobs waiting in [Oriv Layer](https://github.com/orivdev/layer).

## Status

**Early alpha.** It runs on macOS 26 and iOS 26. The Board program is tested on Linux only by its automated checks. There are no releases yet, so you build it yourself.

## How it fits together

The **Board** is one small Rust program on a machine that is always on. It listens only on that machine (`127.0.0.1:4777`) and keeps its files in `~/.oriv-board`. The **apps** connect to it in one of two ways:

- **Directly**, over a private network such as Tailscale.
- **Through iCloud**, with no private network. The iPhone leaves a sealed request in your own private iCloud storage. A Mac on the same Apple account passes it to the Board and leaves the answer.

There is no Oriv server and no account. See [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Set up

You need T3 Code on the machine that will run the Board, and Rust 1.89 or newer. The apps need Xcode 26 and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
cd hub && cargo build --release      # target/release/oriv-board
oriv-board connect http://127.0.0.1:3773   # approve it once in T3 Code
oriv-board serve
oriv-board pair                      # a one-time code for the first device
```

[docs/SETUP.md](docs/SETUP.md) covers keeping it running, reaching it from other devices, and building the apps with the iCloud link.

## Commands

| Command | What it does |
|---|---|
| `oriv-board connect <address>` | Connect to T3 Code |
| `oriv-board serve` | Run the Board |
| `oriv-board pair` | Show a one-time code for a Mac or iPhone |
| `oriv-board decisions` | Print your usual choices, for people and agents to read |
| `oriv-board devices` | List connected devices |
| `oriv-board forget <name>` | Remove a device |

## Good to know

- Chats and summaries use your own Claude, Codex or Antigravity allowance. Summaries are written when you ask, unless you switch on "Keep summaries up to date".
- A connected device can start work on your machines. The iPhone app asks for Face ID, and you can remove a lost device in Settings.
- T3 Code's approval lasts 30 days. The Board reminds you before it ends.

## Contribute

`scripts/check.sh` builds both apps and runs the Mac tests. `cargo test` and `cargo clippy` in `hub` check the Board.

Free and open source under the [MIT license](LICENSE).
