# Easy CHD documentation

One page per topic. For an overview of the app, start with the
[main README](../README.md).

## Using Easy CHD

| Page | What's in it |
|---|---|
| [Installation](installation.md) | Windows, Linux (AppImage or tar.gz), installing chdman, which version ISOs need |
| [Usage](usage.md) | Opening a folder or a game, the options, converting, the results, the history, where settings are kept |
| [How it works](how-it-works.md) | What happens to each game, step by step, and why it works this way |
| [Troubleshooting](troubleshooting.md) | chdman not found or too old, games that won't convert, AppImage, folder dialog, lost history |

## AI agents

| Page | What's in it |
|---|---|
| [Agents (MCP)](agents.md) | Connecting Claude Code, safety, port and token, connection problems, and every tool an agent can use |
| [Skills for Claude Code](skills.md) | The four skills, installing and using them, adding a new one |

## Working on the code

| Page | What's in it |
|---|---|
| [Building from source](building.md) | Requirements, a test game, everyday commands, platform folders, the app icon |
| [Development](development.md) | Running, tests, the project's rules, contributing |
| [Architecture](architecture.md) | The layers, where things are, what happens during a run, design decisions |
| [Releasing](releasing.md) | Publishing a version, CI, why Linux builds on Ubuntu 22.04 |

Each source file also starts with a comment that says what it is for, and
the classes and methods have `///` comments, which editors show on hover.
