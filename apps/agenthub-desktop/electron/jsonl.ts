export class JsonlParser {
  private buffer = ''

  push(chunk: string): unknown[] {
    this.buffer += chunk
    const lines = this.buffer.split(/\r?\n/)
    this.buffer = lines.pop() ?? ''
    return lines.filter((line) => line.trim()).map((line) => {
      try { return JSON.parse(line) as unknown } catch (error) {
        throw new Error(`Invalid JSONL message: ${error instanceof Error ? error.message : String(error)}`)
      }
    })
  }

  end(): unknown[] {
    if (!this.buffer.trim()) return []
    const line = this.buffer
    this.buffer = ''
    try { return [JSON.parse(line) as unknown] } catch (error) {
      throw new Error(`Invalid JSONL message: ${error instanceof Error ? error.message : String(error)}`)
    }
  }
}
