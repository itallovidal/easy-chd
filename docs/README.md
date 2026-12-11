# Easy CHD documentation

For what Easy CHD does, how to install it and how to use it, start with the
[main README](../README.md). These pages are for people who work on the code
or connect AI agents to it:

| Page | Read it to |
|---|---|
| [architecture.md](architecture.md) | Understand how the app is built: the layers, the controller, what happens during a run, the files on disk, how tests replace the outside world |
| [agents.md](agents.md) | Connect AI agents: the MCP server, every tool and its answers, the safety rules, and the skills for Claude Code (installing, adding one) |
| [development.md](development.md) | Work on the code: setup, running, tests, and the project's rules |

Each source file also starts with a comment that says what it is for, and
the classes and methods have `///` comments, which editors show on hover.
