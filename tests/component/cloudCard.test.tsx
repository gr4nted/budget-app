// @vitest-environment jsdom
import { finishSetup, openApp, screen, useCleanApp } from './harness' // first: it installs the fake IndexedDB
import { waitFor } from '@testing-library/react'
import { beforeEach, describe, expect, it } from 'vitest'
import { useAuthStore } from '../../src/cloud/authStore'
import { useSyncStore } from '../../src/sync/wire'
import { FakeAuth } from '../support/fakeAuth'

useCleanApp()

let auth: FakeAuth
beforeEach(async () => {
  auth = new FakeAuth()
  useAuthStore.setState({ configured: true, status: 'loading', user: null, recovering: false, error: null, notice: null })
  await useAuthStore.getState().init(auth)
})

async function openSettings() {
  const user = await openApp()
  await finishSetup(user)
  await screen.findByText('You can still spend today')
  window.location.hash = '#/settings'
  await screen.findByRole('heading', { level: 1, name: 'Settings' })
  return user
}

describe('cloud card in Settings', () => {
  it('explains that signing in is optional', async () => {
    await openSettings()
    expect(await screen.findByText(/Optional\. Sign in to use Pocket on more than one device/)).toBeInTheDocument()
  })

  it('creates an account, shows who is signed in, and signs out', async () => {
    const user = await openSettings()
    await user.click(await screen.findByRole('button', { name: 'Create an account' }))
    await user.type(screen.getByLabelText('Email'), 'sam@example.com')
    await user.type(screen.getByLabelText(/^Password/), 'correct horse')
    await user.click(screen.getByRole('button', { name: 'Create account' }))
    expect(await screen.findByText('sam@example.com')).toBeInTheDocument()
    await user.click(screen.getByRole('button', { name: 'Sign out' }))
    expect(await screen.findByRole('button', { name: 'Sign in' })).toBeInTheDocument()
  })

  it('shows a plain message for a wrong password', async () => {
    auth.accounts.set('sam@example.com', 'right-password')
    const user = await openSettings()
    await user.type(await screen.findByLabelText('Email'), 'sam@example.com')
    await user.type(screen.getByLabelText(/^Password/), 'wrong-password')
    await user.click(screen.getByRole('button', { name: 'Sign in' }))
    expect(await screen.findByRole('alert')).toHaveTextContent(/do not match/)
  })

  it('asks for a new password after a reset link', async () => {
    auth.accounts.set('sam@example.com', 'old-password')
    const user = await openSettings()
    auth.openResetLink('sam@example.com')
    expect(await screen.findByText('You opened a password reset link.')).toBeInTheDocument()
    await user.type(await screen.findByLabelText(/^New password/), 'brand-new-password')
    await user.click(screen.getByRole('button', { name: 'Save new password' }))
    await waitFor(() => expect(auth.accounts.get('sam@example.com')).toBe('brand-new-password'))
    expect(await screen.findByText(/Signed in as/)).toBeInTheDocument()
  })

  it('says it is not set up when there is no cloud address', async () => {
    useAuthStore.setState({ configured: false })
    await openSettings()
    expect(await screen.findByText(/Not set up\. Pocket works fully on this device/)).toBeInTheDocument()
  })
})

describe('sync status in the cloud card', () => {
  async function signedInSettings() {
    auth.user = { id: 'u1', email: 'sam@example.com' }
    useAuthStore.setState({ user: auth.user, status: 'signed-in' })
    return openSettings()
  }

  it('says when everything is up to date and offers Sync now', async () => {
    useSyncStore.setState({ status: 'idle', pending: 0, lastSyncedAt: '2026-12-21T04:00:00.000Z', skipped: 0, error: null })
    await signedInSettings()
    expect(await screen.findByText(/Up to date\. Last synced at/)).toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'Sync now' })).toBeEnabled()
  })

  it('says how many changes are waiting while offline', async () => {
    useSyncStore.setState({ status: 'offline', pending: 3, error: null })
    await signedInSettings()
    expect(await screen.findByText(/Offline\. Changes are saved here/)).toBeInTheDocument()
    expect(screen.getByText('3 changes are waiting to upload.')).toBeInTheDocument()
  })

  it('asks before replacing a budget, and explains nothing was changed', async () => {
    let chose = false
    useSyncStore.setState({ status: 'choose', error: null, useCloudCopy: async () => { chose = true } })
    const user = await signedInSettings()
    expect(await screen.findByText('This account already has a budget')).toBeInTheDocument()
    expect(screen.getByText(/Nothing has been changed or uploaded/)).toBeInTheDocument()
    await user.click(screen.getByRole('button', { name: 'Use the cloud copy on this device' }))
    expect(chose).toBe(true)
  })
})
