import { expect, test } from 'claude-code/testing'

const TYPED = {
  origin: { kind: 'composer' },
  presentation: { isFullscreen: false, columns: 100 },
} as const

const printed = (stdout: string) => ({
  value: { exitCode: 0, stdout, stderr: '', isStdoutTruncated: false, isStderrTruncated: false },
})

test('/spawn forks this very session and reports what the script printed', async ($, on) => {
  let ran: { argv: readonly string[]; id?: string } | undefined
  on('session.id', () => ({ value: 'abc-123' }))
  on('process.run', (_, e) => {
    ran = { argv: e.argv, id: e.init?.env?.CLAUDE_CODE_SESSION_ID }
    return printed('spawn-mac: opening\n')
  })

  const { text } = await $.command.run({ command: 'spawn', args: '', ...TYPED })

  expect(text).toBe('opening')
  expect(ran?.id).toBe('abc-123')
  expect(ran?.argv[1]?.endsWith('/scripts/spawn.sh')).toBe(true)
})

test('/spawns refuses an option it does not know', async ($, on) => {
  let runs = 0
  on('process.run', () => {
    runs += 1
    return printed('')
  })

  const { text } = await $.command.run({ command: 'spawns', args: '--nope', ...TYPED })

  expect(text?.includes('unknown option')).toBe(true)
  expect(runs).toBe(0)
})
