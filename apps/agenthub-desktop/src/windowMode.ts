export type WindowMode = 'roster' | 'chat' | 'combined'

export function getWindowMode(search: string): WindowMode {
  const mode = new URLSearchParams(search).get('window')
  return mode === 'roster' || mode === 'chat' ? mode : 'combined'
}
