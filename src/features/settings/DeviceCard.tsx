import { useState } from 'react'
import { Card } from '../../components/shared/ui'
import {
  isIos,
  isStandalone,
  requestPersistence,
  useOfflineSupport,
  useOnlineStatus,
  useStorageStatus,
} from '../../pwa/deviceStatus'
import { promptInstall, usePwaStore } from '../../pwa/pwaStore'
import { formatBytes } from '../../utils/bytes'

const buttonClass = 'rounded-full border border-ink/20 bg-white px-5 py-3 font-medium'

function Row({ label, value, note }: { label: string; value: string; note?: string }) {
  return (
    <div className="py-3">
      <div className="flex justify-between gap-4">
        <dt className="text-ink/70">{label}</dt>
        <dd className="text-right font-medium">{value}</dd>
      </div>
      {note && <p className="mt-1 text-sm text-ink/60">{note}</p>}
    </div>
  )
}

/**
 * Four different things people mix up, kept apart: the app opens offline, records are saved on this
 * device, the browser will not clear them, and nothing is backed up anywhere else yet.
 */
export function DeviceCard() {
  const online = useOnlineStatus()
  const offline = useOfflineSupport()
  const { status, refresh } = useStorageStatus()
  const installEvent = usePwaStore((s) => s.installEvent)
  const justInstalled = usePwaStore((s) => s.installed)
  const [refused, setRefused] = useState(false)
  const standalone = isStandalone() || justInstalled

  const protect = async () => {
    const granted = await requestPersistence()
    setRefused(!granted)
    refresh()
  }

  return (
    <Card className="space-y-3">
      <h2 className="font-bold">This device</h2>

      <dl className="divide-y divide-ink/10">
        <Row label="Connection" value={online ? 'Online' : 'Offline'} />
        <Row
          label="App works offline"
          value={offline === 'ready' ? 'Yes' : offline === 'not-yet' ? 'Not yet' : 'Not available'}
          note={
            offline === 'not-yet'
              ? 'Open the app once with a connection and it will save itself for offline use.'
              : offline === 'unsupported'
                ? 'This browser cannot keep the app offline, or you are running the development version.'
                : undefined
          }
        />
        <Row label="Your records" value="Saved on this device" note="They are stored in this browser and nowhere else." />
        <Row label="Cloud backup" value="Not set up" note="Export a backup to keep a copy somewhere safe." />
        {status?.persisted !== null && status !== null && (
          <Row
            label="Protected from clean-up"
            value={status.persisted ? 'Yes' : 'No'}
            note={
              status.persisted
                ? undefined
                : refused
                  ? 'The browser declined for now. Installing the app to your home screen usually helps.'
                  : 'If this device runs low on space, the browser may clear data it is not protecting.'
            }
          />
        )}
        {status?.usage != null && status.quota != null && (
          <Row label="Space used" value={`${formatBytes(status.usage)} of ${formatBytes(status.quota)}`} />
        )}
      </dl>

      <div className="flex flex-wrap gap-2">
        {status?.persisted === false && (
          <button type="button" className={buttonClass} onClick={() => void protect()}>
            Protect my data
          </button>
        )}
        {installEvent && (
          <button type="button" className={buttonClass} onClick={() => void promptInstall()}>
            Install app
          </button>
        )}
      </div>

      {standalone ? (
        <p className="text-sm text-ink/60">You are using the installed app.</p>
      ) : isIos() ? (
        <p className="text-sm text-ink/60">To install on an iPhone or iPad: tap Share, then Add to Home Screen.</p>
      ) : !installEvent ? (
        <p className="text-sm text-ink/60">To install, use your browser menu and choose Install app or Add to Home Screen.</p>
      ) : null}
    </Card>
  )
}
