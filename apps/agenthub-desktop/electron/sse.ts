export type SseMessage = { event: string; data: string }

export class SseParser {
  private buffer = ''
  private event = 'message'
  private data: string[] = []

  push(chunk: string): SseMessage[] {
    this.buffer += chunk
    const result: SseMessage[] = []
    let match: RegExpExecArray | null
    const linePattern = /^(.*?)(\r\n|\n|\r)/
    while ((match = linePattern.exec(this.buffer))) {
      this.buffer = this.buffer.slice(match[0].length)
      this.consumeLine(match[1], result)
    }
    return result
  }

  end(): SseMessage[] {
    const result: SseMessage[] = []
    if (this.buffer) this.consumeLine(this.buffer, result)
    this.buffer = ''
    this.dispatch(result)
    return result
  }

  private consumeLine(line: string, result: SseMessage[]) {
    if (!line) return this.dispatch(result)
    if (line.startsWith(':')) return
    const separator = line.indexOf(':')
    const field = separator < 0 ? line : line.slice(0, separator)
    let value = separator < 0 ? '' : line.slice(separator + 1)
    if (value.startsWith(' ')) value = value.slice(1)
    if (field === 'event') this.event = value
    if (field === 'data') this.data.push(value)
  }

  private dispatch(result: SseMessage[]) {
    if (this.data.length) result.push({ event: this.event, data: this.data.join('\n') })
    this.event = 'message'
    this.data = []
  }
}
