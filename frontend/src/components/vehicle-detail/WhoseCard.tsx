/**
 * "Whose is it?": the family member this vehicle belongs to. It shows up with
 * them on the family map, and their map look can use its photo or make.
 */
import { useEffect, useState, type ReactElement } from 'react'
import { UserRound } from 'lucide-react'
import api from '../../services/api'

interface Person { user_id: number; name: string }

export default function WhoseCard({ vin }: { vin: string }): ReactElement | null {
  const [people, setPeople] = useState<Person[]>([])
  const [owner, setOwner] = useState<number | null>(null)
  const [saved, setSaved] = useState(false)
  const [ready, setReady] = useState(false)

  useEffect(() => {
    let live = true
    const load = async () => {
      let list: Person[] = []
      let who: number | null = null
      try { list = (await api.get<{ people: Person[] }>('/profile/people'))?.data?.people ?? [] } catch { /* no family */ }
      try { who = (await api.get<{ user_id: number | null }>(`/vehicles/${vin}/person`))?.data?.user_id ?? null } catch { /* not set */ }
      if (!live) return
      setPeople(list)
      setOwner(who)
      setReady(true)
    }
    void load()
    return () => { live = false }
  }, [vin])

  if (!ready || people.length === 0) return null

  async function choose(value: string) {
    const next = value === '' ? null : Number(value)
    setOwner(next)
    await api.put(`/vehicles/${vin}/person`, { user_id: next })
    setSaved(true)
    window.setTimeout(() => setSaved(false), 1500)
  }

  return (
    <div className="mt-3 flex flex-wrap items-center gap-3 rounded-[22px] bg-surface px-4 py-3 shadow-card">
      <UserRound size={18} className="text-(--accent-fg)" aria-hidden />
      <label htmlFor="whose" className="text-sm font-semibold text-text-mute">Whose is it?</label>
      <select
        id="whose"
        value={owner ?? ''}
        onChange={(e) => void choose(e.target.value)}
        className="rounded-full border border-border bg-surface-2 px-3 py-1.5 text-sm font-semibold"
      >
        <option value="">No one</option>
        {people.map((p) => <option key={p.user_id} value={p.user_id}>{p.name}</option>)}
      </select>
      {saved ? <span className="text-sm text-(--accent-fg)">Saved</span> : null}
      <span className="text-xs text-text-mute">It shows up with them on the family map.</span>
    </div>
  )
}
