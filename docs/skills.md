# Skills for Claude Code

Skills are short instructions that teach Claude Code how to use Easy CHD
well: the order of the steps, what to tell you while it waits, and the
safety rules (for example, it never turns on **Delete originals** unless you
asked). They work together with the MCP connection: first
[connect Claude Code](agents.md#connect-claude-code), then install the
skills.

- [The skills](#the-skills)
- [Install or update them](#install-or-update-them)
- [Use them](#use-them)
- [How installing works](#how-installing-works)
- [Adding or changing a skill](#adding-or-changing-a-skill)

## The skills

| Skill | Use it to | Example |
|---|---|---|
| `/easy-chd-convert` | Open a folder or a game, convert it, follow the run and sum it up | *"Convert the games in D:\PS2 with Easy CHD"* |
| `/easy-chd-monitor` | See how a run is going; pause, resume or cancel it | *"How is the conversion going?"* |
| `/easy-chd-history` | Report on past runs: games converted, space saved, failures and why | *"How much space has Easy CHD saved me?"* |
| `/easy-chd-troubleshoot` | Find out why Claude Code cannot reach Easy CHD, or why a game won't convert | *"Claude can't connect to Easy CHD"* |

Each skill only lets Claude use Easy CHD's own tools without asking:

| Skill | Purpose | Tools it may use without asking |
|---|---|---|
| `easy-chd-convert` | Open, convert, follow, sum up | status, games, open, options, start, wait, results |
| `easy-chd-monitor` | Progress, pause, resume, cancel (asks first) | status, wait, results, pause, resume |
| `easy-chd-history` | Report on past runs | history, results, status |
| `easy-chd-troubleshoot` | Connection and chdman problems | status, games |

`cancel` is never allowed without asking: Claude Code asks you first.

## Install or update them

1. In Easy CHD, click the robot icon (**Agents (MCP)**).
2. Under **Skills for Claude Code**, click **Install skills**.

They are copied to Claude Code's skills folder: `~/.claude/skills/`
(`%USERPROFILE%\.claude\skills\` on Windows, or `$CLAUDE_CONFIG_DIR/skills/`
when that variable is set). Claude Code uses them in new sessions, and
usually in open ones too.

When a new version of Easy CHD comes with newer skills, the button says
**Update skills**. A skill with the same name that you wrote yourself is
never replaced.

## Use them

Type the command (for example `/easy-chd-convert ~/Games/PS2`), or just ask
in your own words: Claude Code picks the right skill on its own. Easy CHD
must be open and [connected](agents.md#connect-claude-code).

## How installing works

`SkillInstaller` copies each `SKILL.md` to
`<skills folder>/<name>/SKILL.md`, where the skills folder is
`claudeSkillsFolder()` (in `platform_utils.dart`):
`$CLAUDE_CONFIG_DIR/skills`, else `~/.claude/skills`
(`%USERPROFILE%\.claude\skills` on Windows).

- Every installed file contains `Installed by Easy CHD` (in an HTML
  comment). A `SKILL.md` without it belongs to the user and is **never
  replaced**: the dialog lists it as "left alone".
- The state of each skill is `missing`, `outdated` (installed by an older
  Easy CHD), `upToDate` or `notOurs`; the button says **Install skills**,
  **Update skills** or **Skills installed** (disabled).
- Files are written to `SKILL.md.easychd-part` and then renamed, so Claude
  Code never reads half a file. Only `SKILL.md` files are written; nothing
  else in the folder is touched.

## Adding or changing a skill

1. Create `assets/skills/<name>/SKILL.md` (lowercase, hyphens, starting with
   `easy-chd-`). Start it with the frontmatter (`name` equal to the folder,
   a `description` that says *when* to use it, `allowed-tools` listing only
   `mcp__easy-chd__…` tools) and put the marker comment right after it:

   ```markdown
   <!-- Installed by Easy CHD ("Agents (MCP)" → "Install skills"). Installing again replaces this file. -->
   ```

2. Add the name to `bundledSkillNames` in `skill_installer.dart` and the
   folder to the `assets:` list in `pubspec.yaml`.
3. Run `flutter test`: `skill_installer_test.dart` checks that the folders,
   the list and `pubspec.yaml` agree and that every `SKILL.md` is well
   formed; `agent_server_test.dart` checks that every
   `mcp__easy-chd__…` tool a skill names really exists.

Changing the text of a skill is enough to make the dialog offer **Update
skills** to everyone who installed the old one.
