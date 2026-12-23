import { spawn } from 'node:child_process'

/** How long the output can still come after the end of bashunit. */
const MILLISECONDS_FOR_OUTPUT = 500

export interface Finished {
  /** Null when a signal ended the process. */
  exitCode: number | null
  stderr: string
}

export interface RunningBashunit {
  finished: Promise<Finished>
  /** Ends bashunit and the tests that it runs. What still runs after this time ends by force. */
  stop: (seconds: number) => void
}

/** Starts bashunit and passes on what it prints. */
export function startBashunit(
  executable: string,
  args: string[],
  folder: string,
  onOutput: (text: string) => void
): RunningBashunit {
  // Nobody can type into a test here, so one that reads its input finds the end of it.
  const child = spawn(executable, args, { cwd: folder, detached: true, stdio: ['ignore', 'pipe', 'pipe'] })
  let hasEnded = false
  let endOfTime = Infinity
  let timer: NodeJS.Timeout | undefined

  const finished = new Promise<Finished>((resolve, reject) => {
    let stderr = ''
    child.stdout.setEncoding('utf8').on('data', onOutput)
    child.stderr.setEncoding('utf8').on('data', (text: string) => {
      stderr += text
      onOutput(text)
    })
    child.on('error', reject)
    child.on('exit', () => {
      hasEnded = true
      clearTimeout(timer)
      // A server that a test leaves behind keeps the output open, so "close" would not come.
      timer = setTimeout(() => {
        child.stdout.destroy()
        child.stderr.destroy()
      }, MILLISECONDS_FOR_OUTPUT)
    })
    child.on('close', (exitCode) => {
      clearTimeout(timer)
      resolve({ exitCode, stderr })
    })
  })

  const signal = (name: NodeJS.Signals): void => {
    if (child.pid === undefined) return
    try {
      // The minus addresses the whole group.
      process.kill(-child.pid, name)
    } catch {
      // It has ended in the meantime.
    }
  }

  const stop = (seconds: number): void => {
    // The number of a process that has ended can belong to another one.
    if (hasEnded) return
    // bashunit runs the teardown of the file first, and a second signal would interrupt it.
    if (endOfTime === Infinity) signal('SIGTERM')
    endOfTime = Math.min(endOfTime, Date.now() + seconds * 1000)
    clearTimeout(timer)
    timer = setTimeout(() => signal('SIGKILL'), endOfTime - Date.now())
  }

  return { finished, stop }
}
