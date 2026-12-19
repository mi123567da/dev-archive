import { render, screen } from '@testing-library/react'
import { describe, expect, it } from 'vitest'
import App from './App'

describe('unified desktop shell', () => {
  it('renders an AI switcher and a collapsible conversation list in one window', () => {
    render(<App />)

    expect(screen.getByTestId('unified-app-window')).toBeInTheDocument()
    expect(screen.getByTestId('ai-switcher')).toBeInTheDocument()
    expect(screen.getByTestId('conversation-list')).toBeInTheDocument()
  })
})
