export class AsyncQueue<T> implements AsyncIterable<T> {
  private values: T[] = []
  private waiters: Array<(result: IteratorResult<T>) => void> = []
  private ended = false

  push(value: T) { const waiter = this.waiters.shift(); if (waiter) waiter({ value, done: false }); else if (!this.ended) this.values.push(value) }
  end() { this.ended = true; for (const waiter of this.waiters.splice(0)) waiter({ value: undefined, done: true }) }
  [Symbol.asyncIterator](): AsyncIterator<T> { return { next: () => { const value = this.values.shift(); if (value !== undefined) return Promise.resolve({ value, done: false }); if (this.ended) return Promise.resolve({ value: undefined, done: true }); return new Promise((resolve) => this.waiters.push(resolve)) } } }
}
