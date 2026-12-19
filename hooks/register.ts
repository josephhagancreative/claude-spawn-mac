import type { Register } from 'claude-code'

// Registered here rather than as files in commands/, which Claude Code would list as
// /spawn-mac:spawn. It also runs the scripts directly, with no model turn in between.
// Claude Code puts the plugin's name before a command's output, as the scripts do.
const output = (ran: { exitCode: number; stdout: string; stderr: string }) =>
  (ran.exitCode === 0 ? ran.stdout : ran.stderr || ran.stdout).trim().replace(/^spawn-mac: /, '')

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    await $.command.register({
      name: 'spawn',
      description: 'Branch this session into a second terminal, running alongside this one',
    })
    await $.command.register({
      name: 'spawns',
      description: 'List the sessions spawned from this project',
      argumentHint: '[--all]',
    })

    return next(e)
  })

  on('command.run', { command: 'spawn' }, async $ => {
    const ran = await $.process.run(
      ['bash', `${$.plugin.root}/scripts/spawn.sh`],
      // Pins the copy to this conversation. Long enough to answer a macOS prompt.
      { env: { CLAUDE_CODE_SESSION_ID: await $.session.id() }, timeoutMs: 120_000 },
    )

    return { text: output(ran) }
  })

  on('command.run', { command: 'spawns' }, async ($, e) => {
    const args = e.args.split(/\s+/).filter(Boolean)
    const unknown = args.find(arg => arg !== '--all' && arg !== '--json')
    if (unknown !== undefined) {
      return { text: `unknown option ${unknown}. Usage: /spawns [--all] [--json]` }
    }

    const ran = await $.process.run([
      'python3',
      `${$.plugin.root}/scripts/spawns.py`,
      ...args,
    ])

    return { text: output(ran) }
  })
}
