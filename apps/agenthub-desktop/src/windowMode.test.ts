import { describe, expect, it } from 'vitest'
import { getWindowMode } from './windowMode'

describe('window mode', () => {
  it('selects independent roster and chat views from the query string', () => {
    expect(getWindowMode('?window=roster')).toBe('roster')
    expect(getWindowMode('?window=chat')).toBe('chat')
    expect(getWindowMode('')).toBe('combined')
  })
})
