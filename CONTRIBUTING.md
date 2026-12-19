# Contributing

Suggestions and fixes are welcome.

- **Bugs and ideas:** open an [issue](https://github.com/josephhagancreative/claude-spawn-mac/issues). For a bug, include
  your OS and terminal, `claude --version`, and what `/spawn` printed. Remove any session
  title or path you would rather not share.
- **Pull requests:** keep each one to a single change and say how you tested it. For anything
  large, open an issue first.

Check a change without opening a window:

```bash
bash -n scripts/spawn.sh
CLAUDE_SPAWN_DRY_RUN=1 ./scripts/spawn.sh
claude plugin validate .
claude plugin test .
```

`scripts/spawn.sh` has to run on the bash 3.2 that macOS ships. [CLAUDE.md](CLAUDE.md)
explains how the scripts are put together and how releases are made.

Contributions are released under the [MIT license](LICENSE).
