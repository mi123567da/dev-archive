import { beforeEach, describe, expect, it } from 'vitest'
import { useAppStore } from './useAppStore'

describe('AgentHub state', () => {
  beforeEach(() => {
    useAppStore.getState().resetDemo()
  })

  it('switches the active agent and clears unread messages', () => {
    useAppStore.getState().selectAgent('ufo')
    const state = useAppStore.getState()

    expect(state.activeAgentId).toBe('ufo')
    expect(state.agents.find((agent) => agent.id === 'ufo')?.unread).toBe(0)
  })

  it('does not populate simulated conversations or replies', () => {
    expect(useAppStore.getState().conversations).toEqual([])
    expect(useAppStore.getState().messages).toEqual({})
    expect(useAppStore.getState().agents.find((agent) => agent.id === 'ufo')?.statusText).toBe('尚未接入')
  })

  it('updates visual settings and restores defaults', () => {
    useAppStore.getState().updateSettings({ theme: 'light', fontSize: 18 })
    expect(useAppStore.getState().settings.theme).toBe('light')
    expect(useAppStore.getState().settings.fontSize).toBe(18)

    useAppStore.getState().resetSettings()
    expect(useAppStore.getState().settings.theme).toBe('light')
    expect(useAppStore.getState().settings.fontSize).toBe(15)
  })
})
