import { create } from 'zustand'

/** Chrome and Edge only. Safari and Firefox never send this event. */
export interface BeforeInstallPromptEvent extends Event {
  prompt(): Promise<void>
  userChoice: Promise<{ outcome: 'accepted' | 'dismissed' }>
}

interface PwaState {
  /** A new version has downloaded and is waiting for the person to reload. */
  updateReady: boolean
  applyUpdate: () => void
  /** The browser's install prompt, kept until the person taps Install. */
  installEvent: BeforeInstallPromptEvent | null
  installed: boolean
}

export const usePwaStore = create<PwaState>(() => ({
  updateReady: false,
  applyUpdate: () => {},
  installEvent: null,
  installed: false,
}))

export function announceUpdate(apply: () => void): void {
  usePwaStore.setState({ updateReady: true, applyUpdate: apply })
}

export function captureInstallPrompt(event: BeforeInstallPromptEvent): void {
  usePwaStore.setState({ installEvent: event })
}

export function markInstalled(): void {
  usePwaStore.setState({ installed: true, installEvent: null })
}

/** Shows the browser's install dialog. The event can only be used once. */
export async function promptInstall(): Promise<void> {
  const event = usePwaStore.getState().installEvent
  if (!event) return
  usePwaStore.setState({ installEvent: null })
  await event.prompt()
  const { outcome } = await event.userChoice
  if (outcome === 'accepted') markInstalled()
}
