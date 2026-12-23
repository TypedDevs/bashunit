/** The same task for many calls: those that come while it runs share one more run after it. */
export function onceMore(task: () => Promise<void>): () => Promise<void> {
  let running: Promise<void> | undefined
  let isWanted = false

  const work = async (): Promise<void> => {
    try {
      while (isWanted) {
        isWanted = false
        await task()
      }
    } finally {
      running = undefined
    }
  }

  return () => {
    isWanted = true
    running ??= work()
    return running
  }
}
