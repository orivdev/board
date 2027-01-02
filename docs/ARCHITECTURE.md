# How Oriv Board works

## Parts

| Part | Where | What it does |
|---|---|---|
| `hub/` | One always-on machine | Collects, remembers and passes messages on |
| `App/` | Mac and iPhone | Shows it, one SwiftUI codebase |

The Board reads T3 Code through its MCP connection, which you approve once. Through one connection it sees every machine linked in T3 Code. It reads pull requests with `gh` and the job queue with `oriv-layer status --json`.

## Threads

Threads pile up quickly, so the Board is strict about them:

- The main chat is one thread. Each project has at most one chat thread.
- A new project's first thread is also its chat.
- Choosing another agent changes the thread's agent. It does not open a new thread.
- "Start over" opens one new thread and archives the old one.
- Summaries and design readouts run the agent's command once, without permission to change anything, and leave no thread.
- The agents in both chats are told to use the threads that exist, and to ask before opening one. That part is an instruction, not a lock.

## Messages and answers

- Each chat message, and each "Hand over task", carries a number. When a send gets no clear answer, the app says it may have arrived and keeps the number: sending the same words again to the same chat reuses it. The Board remembers the numbers it passed on for 30 days in `board.json`, also across a restart, and answers a repeat as it did the first time, without passing it on again. Changed words are a new message.
- A one-tap answer waits 5 seconds so you can undo it. On iPhone, leaving the app doesn't cut that short: the app waits out the rest, then sends it, unless iOS ends its background time first. On the Mac, quitting, or closing the window on a Mac that doesn't pass messages on, sends it first and waits at most 10 seconds. An answer whose outcome isn't known is marked "may already have been sent" until the Board shows it is settled.
- Today says "Nothing needs you" only for a current picture. Until the first refresh works, while refreshes fail, and while the Board can't read T3 Code on a machine, it says it is checking, or can't check, and from when the picture is.
- A waiting question that can't be read, by the Board or by the app, still shows as a row that says so and points to T3 Code. The other questions stay.

## Keeping track

To keep track, the Board only reads. It asks one kind of thing at a time, waits for the answer, then pauses:

| What | While an app is open | Otherwise |
|---|---|---|
| Oriv Layer jobs | 6 seconds | 1 minute |
| Sessions in T3 Code | 15 seconds | 1 minute |
| The step each working session is on (at most 8) | 15 seconds | not read |
| Processor, memory, storage | 1 minute | 5 minutes |
| Projects and agents | 5 minutes | 15 minutes |
| GitHub, per project | 5 minutes while it moves, hourly when quiet | the same |

An app counts as open for two minutes after it last asked for something. The Mac app asks only while its window can be seen and someone used that Mac in the last three minutes, so a Mac that passes messages on for an iPhone doesn't keep the Board busy. Opening one refreshes everything at once. T3 Code already keeps a plain description of each command an agent runs, so the live step costs no AI.

Project summaries and automatically read tasks use AI. The agent you choose reads the last messages of up to six sessions and answers with one line, a status, a goal and tasks. A working project gets a new one at most every 30 minutes, and others 10 minutes after they change. Nothing is written when nothing was said. `summary_limit` in `config.json` caps a day at 80.

Your own changes to a task win over what an agent reads later, and a task you remove does not come back for two weeks. Finished tasks stay for a week. `day.json` holds the times agents worked.

## Chief of staff

The hub can watch all Board projects for work that stalled, questions that still need you, failures, releases and machine or site trouble. A watcher records changes about once a minute without AI. Site checks run separately. It takes two failed checks at least five minutes apart to mark a site down. The checker uses public addresses and reports whether the configured address responds. It does not follow redirects or test what a visitor can do on the site.

The Chief is off by default. Open it from the Mac sidebar or from Today on iPhone. Turn it on in the app, through the paired-device API, or with `chief.on` in `config.json`. Its local-time defaults are an 08:00 brief, reviews at 11:00, 15:00 and 20:00 when things have changed, and quiet hours from 22:30 to 07:00. Ask now and owner-started history reviews can run in quiet hours. A missed brief can run later the same day. A failed brief can retry once after the rest period. A written brief closes that local date. The hub keeps a small project picture for the local brief and collects ordinary events for ten minutes before checking them. Ask accepts a single line of up to 1,500 characters, with a limit of 3,200 JSON-encoded bytes. The hub checks the question again before a paid run and closes unsafe or oversized questions without sending or displaying them.

The hub starts one Chief Claude Code run at a time. Project summaries share the configured key, have their own cost totals in Settings, and run outside the Chief’s limits. Private runs have no tools. A site review gets only WebSearch and WebFetch, and its only Board input is the site's public address and the public description you entered. Findings are treated as untrusted evidence in a later private run. The role in `roles/chief.md` is yours to edit. The hub passes Claude Code an explicit tool list, and relies on the installed CLI to enforce it. Managed settings still apply on that machine. Brain entries live in Markdown under `brain/`, with project filenames derived from the project ID and diary files named by date.

Each suggestion and note carries a revision for the contents the owner reviewed. Clients send it with approval, decline, keep, edit or removal. A stale revision is refused and the app reads the latest item. Keep all submits the revisions captured when the owner opened its confirmation. Chief writes return an explicit done, refused or unclear outcome, and the app keeps unclear request IDs for retries.

The hub records the budget before it starts Claude and charges the full reservation if the cost is unknown. Defaults are 20 runs and $2 a day, with up to $0.60 per run. Recorded usage comes from Claude or the reservation. A history review shows a separate budget ceiling and an estimate based on its size and previously reported learning costs. A signed-in plan can have its own limits, and the final cost depends on what Claude reports. The key set in the Mac app or by `oriv-board key` is kept in `claude.key` with mode 0600 and passed to Claude in its environment. The app sends key changes only over a direct Board connection. The iCloud client, relay and hub reject relayed key requests. Without that file, the hub uses Claude's sign-in and removes any inherited Anthropic API key from the child. This also applies to Claude summaries.

Suggestions and candidate notes wait for you. Approving a message sends its displayed or edited text to the selected top-level session. Approving an idea adds your own next task. A confirmed delivery failure returns the suggestion to the queue. If delivery is uncertain, the Board keeps the approval and offers to open the chat so you can check what happened. The Board checks evidence IDs, projects, destinations and quoted history. It cannot establish that a model's claim follows from a citation. History filtering removes recognizable credentials and excludes known automated records. Logs can lack reliable markers for pasted text or unfamiliar secrets, so review the folders you choose. Only the selected and filtered interactive history is sent to Claude. History selection is available in the Mac app and local CLI.

### Paired-device API

The `chief` snapshot includes the brief, review queues, site health, usage, payer, next wake, the last ten answers and the latest learning result. Changes take a stable `request` ID. The same ID can be sent again to recover the result during the 90-day receipt window.

| Route under `/v1/chief` | What it does |
|---|---|
| `GET /settings`, `PUT /settings` | Read or update settings. The API uses camelCase and the config file uses snake_case. |
| `POST /ask` | Queue an optional question in `question`. |
| `POST /suggestion` | Use `id` and `action` of `approve` or `decline`. Optionally supply edited `text` or a decline `reason`. |
| `POST /note` | Use `id` and `action` of `keep`, `edit` or `remove`. Use `keep` to write the note to the brain. |
| `GET /brain`, `POST /brain` | List entries with an optional `scope` query. Use `add`, `edit` or `remove` to change one entry. |
| `GET /history/scan` | List local interactive history folders and message counts. |
| `POST /history/estimate`, `POST /history/learn` | Estimate with `folders` and an optional dollar `cap`, then queue with the returned `estimateId`. |
| `PUT /key`, `DELETE /key` | Set or remove the Claude key. |

## Oriv Layer

On the machine that runs the Board, it runs `oriv-layer status --json` and `oriv-layer report --json`, and changes nothing. A job belongs to a project when it runs in the project's folder or one of its Git worktrees. Set `oriv_layer` in `config.json` if the program is somewhere unusual.

## Safety

- The Board listens on `127.0.0.1` only.
- A device joins with a one-time code: 8 characters, 10 minutes, 5 tries. It then holds its own key. The Board keeps only a fingerprint of it.
- Requests from web pages are refused.
- Chats run with the access you gave T3 Code. Agents are told to ask before they deploy, publish, merge, delete or spend. That is also an instruction, not a lock.
- `~/.oriv-board/t3.json` holds the T3 Code approval. Only your user can read it.

## The iCloud link

1. The device saves a `Request` record in your private iCloud database. The path, the body and the key are encrypted fields.
2. A Mac on the same Apple account sees it, usually within 2 to 10 seconds, passes it to the Board and saves a `Reply`.
3. Both records are deleted once they are used. A request older than 45 seconds is dropped, so nothing happens long after you asked. A request the device stops waiting for is deleted with any reply.

While it waits, the device looks for the reply after half a second, then less and less often, at most every 4 seconds. When iCloud asks it to slow down, it waits as long as iCloud asks. Over iCloud an open chat is read every 5 seconds while the agent writes and every 15 seconds otherwise.

The Mac in the middle adds no access: the Board checks the device's own key every time.

## Starting a project

"New project" creates it in T3 Code and writes `docs/project-setup.md` with the goal, stack, design and agreements. `AGENTS.md`, `CLAUDE.md` and `GEMINI.md` point to it, so every agent finds it. On another machine, the first message asks the agent to write these files.
