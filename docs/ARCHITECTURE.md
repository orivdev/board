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

Summaries and tasks are the only part that uses an AI. The agent you choose reads the last messages of up to six sessions and answers with one line, a status, a goal and tasks. A working project gets a new one at most every 30 minutes, and others 10 minutes after they change. Nothing is written when nothing was said. `summary_limit` in `config.json` caps a day at 80.

Your own changes to a task win over what an agent reads later, and a task you remove does not come back for two weeks. Finished tasks stay for a week. `day.json` holds the times agents worked.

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
3. Both records are deleted once they are used. A request older than 45 seconds is dropped, so nothing happens long after you asked.

The Mac in the middle adds no access: the Board checks the device's own key every time.

## Starting a project

"New project" creates it in T3 Code and writes `docs/project-setup.md` with the goal, stack, design and agreements. `AGENTS.md`, `CLAUDE.md` and `GEMINI.md` point to it, so every agent finds it. On another machine, the first message asks the agent to write these files.
