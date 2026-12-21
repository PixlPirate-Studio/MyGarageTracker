/**
 * My driver profile (GarageTracker): your photo, and how you appear on the
 * live map. Each person picks their own.
 */
import { useEffect, useMemo, useRef, useState, type ReactElement } from 'react'
import { toast } from 'sonner'
import { Camera, Check, Loader2, Pencil, Trash2, X } from 'lucide-react'
import { PageHeader, Card, Button } from '../components/ui'
import { useAuth } from '../contexts/AuthContext'
import { profileService, type DriverProfile as Profile } from '../services/profileService'
import { vehicleService } from '../services/vehicleService'
import { withBase } from '../utils/basePath'
import MarkerBadge from '../components/maps/MarkerBadge'
import MyPhoneCard from '../components/profile/MyPhoneCard'
import PhoneAppCard from '../components/profile/PhoneAppCard'
import {
  ICON_KEYS,
  ICON_LABELS,
  iconUrl,
  MARKER_COLORS,
  MARKER_STYLES,
  initials,
  resolveLook,
  type MarkerIcon,
  type MarkerStyle,
} from '../components/maps/markerAppearance'

interface SampleVehicle {
  make: string | null
  type: string | null
  photoUrl: string | null
}

export default function DriverProfile(): ReactElement {
  const { authMode, isAuthenticated } = useAuth()
  const [profile, setProfile] = useState<Profile | null>(null)
  const [loading, setLoading] = useState(true)
  const [uploading, setUploading] = useState(false)
  const [saving, setSaving] = useState(false)
  const [style, setStyle] = useState<MarkerStyle>('icon')
  const [icon, setIcon] = useState<MarkerIcon>('auto')
  const [color, setColor] = useState<string | null>(null)
  const [sample, setSample] = useState<SampleVehicle>({ make: null, type: null, photoUrl: null })
  const fileRef = useRef<HTMLInputElement | null>(null)
  const iconFileRef = useRef<HTMLInputElement | null>(null)
  const [uploadingIcon, setUploadingIcon] = useState(false)

  const uploadIcon = async (file: File | undefined): Promise<void> => {
    if (!file) return
    setUploadingIcon(true)
    try {
      const updated = await profileService.uploadMarkerImage(file)
      setProfile(updated)
      setStyle('custom')
      toast.success('Map icon saved')
    } catch {
      toast.error('Could not use that picture')
    } finally {
      setUploadingIcon(false)
      if (iconFileRef.current) iconFileRef.current.value = ''
    }
  }

  const removeIcon = async (): Promise<void> => {
    try {
      const updated = await profileService.removeMarkerImage()
      setProfile(updated)
      setStyle(updated.marker_style)
    } catch {
      toast.error('Could not remove the map icon')
    }
  }
  const [editingName, setEditingName] = useState(false)
  const [nameDraft, setNameDraft] = useState('')
  const [savingName, setSavingName] = useState(false)

  const signedIn = authMode !== 'none' && isAuthenticated

  useEffect(() => {
    if (!signedIn) {
      setLoading(false)
      return
    }
    profileService
      .getMine()
      .then((p) => {
        setProfile(p)
        setStyle(p.marker_style === 'make' ? 'icon' : p.marker_style)
        setIcon(p.marker_icon)
        setColor(p.marker_color)
      })
      .catch(() => toast.error('Could not load your profile'))
      .finally(() => setLoading(false))
    vehicleService
      .list()
      .then((data) => {
        const v = data.vehicles[0]
        if (!v) return
        const file = v.main_photo ? v.main_photo.split('/').pop() : null
        setSample({
          make: v.make ?? null,
          type: v.vehicle_type ?? null,
          photoUrl: file ? `/api/vehicles/${v.vin}/photos/${file}` : null,
        })
      })
      .catch(() => undefined)
  }, [signedIn])

  const dirty =
    profile !== null &&
    (style !== profile.marker_style || icon !== profile.marker_icon || color !== profile.marker_color)

  const look = useMemo(
    () =>
      resolveLook({
        driver: profile
          ? {
              user_id: profile.user_id,
              name: profile.name,
              avatar_url: profile.avatar_url,
              marker_image_url: profile.marker_image_url,
              marker_style: style,
              marker_icon: icon,
              marker_color: color,
              seen_at: null,
            }
          : null,
        vehicleType: sample.type,
        vehicleMake: sample.make,
        vehiclePhotoUrl: sample.photoUrl,
        fallbackColor: MARKER_COLORS[0],
      }),
    [profile, style, icon, color, sample],
  )

  const upload = async (file: File | undefined): Promise<void> => {
    if (!file) return
    setUploading(true)
    try {
      const updated = await profileService.uploadAvatar(file)
      setProfile(updated)
      toast.success('Photo saved')
    } catch {
      toast.error('Could not save that photo')
    } finally {
      setUploading(false)
      if (fileRef.current) fileRef.current.value = ''
    }
  }

  const remove = async (): Promise<void> => {
    try {
      setProfile(await profileService.removeAvatar())
    } catch {
      toast.error('Could not remove the photo')
    }
  }

  const saveName = async (): Promise<void> => {
    setSavingName(true)
    try {
      setProfile(await profileService.setDisplayName(nameDraft))
      setEditingName(false)
      toast.success('Name saved')
    } catch {
      toast.error('Could not save your name')
    } finally {
      setSavingName(false)
    }
  }

  const save = async (): Promise<void> => {
    setSaving(true)
    try {
      const updated = await profileService.updateMarker(style, icon, color)
      setProfile(updated)
      toast.success('Map marker saved')
    } catch {
      toast.error('Could not save your map marker')
    } finally {
      setSaving(false)
    }
  }

  if (!signedIn) {
    return (
      <div className="container mx-auto px-4 py-8">
        <PageHeader title="My Driver Profile" />
        <Card>
          <p className="p-6 text-sm text-garage-text-muted">
            Driver profiles need sign-in, so the app knows who you are. Turn it on in Settings, System,
            Authentication Mode, then come back here.
          </p>
        </Card>
      </div>
    )
  }

  if (loading || !profile) {
    return (
      <div className="flex justify-center py-16">
        <Loader2 className="h-6 w-6 animate-spin text-(--accent-fg)" />
      </div>
    )
  }

  const usesColor = style === 'avatar' || style === 'icon' || (style === 'photo' && !profile.avatar_url)

  return (
    <div className="container mx-auto px-4 py-8">
      <PageHeader title="My Driver Profile" />
      <div className="mx-auto grid max-w-3xl gap-6">
        <Card>
          <div className="flex flex-col items-center gap-5 p-6 sm:flex-row sm:items-center">
            <div className="flex h-28 w-28 flex-none items-center justify-center overflow-hidden rounded-full border-4 border-garage-border bg-garage-bg text-3xl font-bold text-garage-text">
              {profile.avatar_url ? (
                <img src={withBase(profile.avatar_url)} alt="Your driver photo" className="h-full w-full object-cover" />
              ) : (
                initials(profile.name)
              )}
            </div>
            <div className="flex-1 space-y-3 text-center sm:text-left">
              <div>
                {editingName ? (
                  <form
                    className="flex flex-wrap items-center justify-center gap-2 sm:justify-start"
                    onSubmit={(e) => {
                      e.preventDefault()
                      void saveName()
                    }}
                  >
                    <label htmlFor="display-name" className="sr-only">
                      Display name
                    </label>
                    <input
                      id="display-name"
                      value={nameDraft}
                      maxLength={60}
                      autoFocus
                      placeholder={profile.account_name}
                      onChange={(e) => setNameDraft(e.target.value)}
                      className="min-h-11 flex-1 rounded-lg border border-garage-border bg-garage-bg px-3 text-garage-text focus:outline-none focus:ring-2 focus:ring-primary"
                    />
                    <Button type="submit" variant="primary" icon={Check} loading={savingName}>
                      Save
                    </Button>
                    <Button type="button" variant="secondary" icon={X} onClick={() => setEditingName(false)}>
                      Cancel
                    </Button>
                  </form>
                ) : (
                  <div className="flex items-center justify-center gap-2 sm:justify-start">
                    <h2 className="text-lg font-semibold text-garage-text">{profile.name}</h2>
                    <button
                      type="button"
                      aria-label="Change your display name"
                      title="Change your display name"
                      onClick={() => {
                        setNameDraft(profile.display_name ?? '')
                        setEditingName(true)
                      }}
                      className="flex h-9 w-9 items-center justify-center rounded-lg text-garage-text-muted hover:bg-garage-bg hover:text-garage-text"
                    >
                      <Pencil aria-hidden="true" className="h-4 w-4" />
                    </button>
                  </div>
                )}
                <p className="text-sm text-garage-text-muted">
                  {editingName
                    ? 'This is the name others see on the map, tiles and alerts. Your login stays the same. Leave it blank to use your account name.'
                    : "Your photo shows on the vehicle you're driving and, if you choose, on the map."}
                </p>
              </div>
              <div className="flex flex-wrap justify-center gap-2 sm:justify-start">
                <input
                  ref={fileRef}
                  type="file"
                  accept="image/*"
                  className="hidden"
                  aria-label="Choose a driver photo"
                  onChange={(e) => void upload(e.target.files?.[0])}
                />
                <Button variant="primary" icon={Camera} loading={uploading} onClick={() => fileRef.current?.click()}>
                  {profile.avatar_url ? 'Change photo' : 'Add photo'}
                </Button>
                {profile.avatar_url && (
                  <Button variant="secondary" icon={Trash2} onClick={() => void remove()}>
                    Remove
                  </Button>
                )}
              </div>
            </div>
          </div>
        </Card>

        <Card>
          <div className="space-y-5 p-6">
            <div>
              <h2 className="text-lg font-semibold text-garage-text">How you appear on the map</h2>
              <p className="text-sm text-garage-text-muted">
                Shown on the live map for whichever vehicle you're driving.
              </p>
            </div>

            <div className="flex h-28 items-center justify-center gap-2 rounded-lg border border-garage-border bg-garage-bg">
              <MarkerBadge look={look} size={52} label="Preview of your map marker" />
              <span className="rounded-lg bg-garage-surface px-2 py-1 text-xs font-semibold text-garage-text shadow">
                {profile.name} · 42 mph
              </span>
            </div>

            <fieldset className="space-y-2">
              <legend className="mb-2 text-sm font-medium text-garage-text">Show me as</legend>
              {MARKER_STYLES.map((option) => (
                <label
                  key={option.id}
                  className={`flex min-h-11 cursor-pointer items-center gap-3 rounded-lg border p-3 ${
                    style === option.id ? 'border-primary bg-primary/5' : 'border-garage-border'
                  }`}
                >
                  <input
                    type="radio"
                    name="marker-style"
                    value={option.id}
                    checked={style === option.id}
                    onChange={() => setStyle(option.id)}
                    className="accent-(--accent-solid)"
                  />
                  <span className="flex-1">
                    <span className="block text-sm font-medium text-garage-text">{option.title}</span>
                    <span className="block text-xs text-garage-text-muted">{option.hint}</span>
                  </span>
                </label>
              ))}
            </fieldset>

            {style === 'photo' && !profile.avatar_url && (
              <p className="text-xs text-garage-text-muted">Add a photo above. Until then your initials show.</p>
            )}
            {style === 'custom' && (
              <div className="space-y-2 rounded-lg border border-garage-border bg-garage-bg p-3">
                <p className="text-xs text-garage-text-muted">
                  Any picture: a cartoon of you, your gamer icon, a logo you made. Transparent PNGs keep their
                  shape. Everyone who can see you on the map sees it.
                </p>
                <input
                  ref={iconFileRef}
                  type="file"
                  accept="image/*"
                  className="hidden"
                  onChange={(e) => void uploadIcon(e.target.files?.[0])}
                />
                <div className="flex flex-wrap gap-2">
                  <Button variant="primary" icon={Camera} loading={uploadingIcon} onClick={() => iconFileRef.current?.click()}>
                    {profile.marker_image_url ? 'Change map icon' : 'Upload map icon'}
                  </Button>
                  {profile.marker_image_url && (
                    <Button variant="secondary" icon={Trash2} onClick={() => void removeIcon()}>
                      Remove
                    </Button>
                  )}
                </div>
                {!profile.marker_image_url && (
                  <p className="text-xs text-garage-text-muted">Until you upload one, your photo or initials show.</p>
                )}
              </div>
            )}
            {style === 'vehicle_photo' && (
              <p className="text-xs text-garage-text-muted">
                Uses the main photo of the vehicle you're driving, or its icon if it has none.
              </p>
            )}

            {style === 'icon' && (
              <div>
                <p className="mb-2 text-sm font-medium text-garage-text">Icon</p>
                <div className="flex flex-wrap gap-2">
                  <button
                    type="button"
                    onClick={() => setIcon('auto')}
                    aria-pressed={icon === 'auto'}
                    className={`h-11 rounded-lg border px-3 text-sm ${
                      icon === 'auto' ? 'border-primary text-garage-text' : 'border-garage-border text-garage-text-muted'
                    }`}
                  >
                    Match vehicle
                  </button>
                  {ICON_KEYS.map((key) => (
                    <button
                      key={key}
                      type="button"
                      onClick={() => setIcon(key)}
                      aria-pressed={icon === key}
                      aria-label={ICON_LABELS[key]}
                      title={ICON_LABELS[key]}
                      className={`flex h-11 w-12 items-center justify-center rounded-lg border ${
                        icon === key ? 'border-primary text-garage-text' : 'border-garage-border text-garage-text-muted'
                      }`}
                    >
                      <span
                        aria-hidden="true"
                        className="h-6 w-6"
                        style={{
                          backgroundColor: 'currentColor',
                          WebkitMaskImage: `url(${iconUrl(key)})`,
                          maskImage: `url(${iconUrl(key)})`,
                          WebkitMaskSize: 'contain',
                          maskSize: 'contain',
                          WebkitMaskRepeat: 'no-repeat',
                          maskRepeat: 'no-repeat',
                          WebkitMaskPosition: 'center',
                          maskPosition: 'center',
                        }}
                      />
                    </button>
                  ))}
                </div>
              </div>
            )}

            {usesColor && (
              <div>
                <p className="mb-2 text-sm font-medium text-garage-text">Colour</p>
                <div className="flex flex-wrap items-center gap-3">
                  <button
                    type="button"
                    onClick={() => setColor(null)}
                    aria-pressed={color === null}
                    className={`h-9 rounded-full border-2 px-3 text-xs ${
                      color === null ? 'border-garage-text text-garage-text' : 'border-garage-border text-garage-text-muted'
                    }`}
                  >
                    Automatic
                  </button>
                  {MARKER_COLORS.map((hex) => (
                    <button
                      key={hex}
                      type="button"
                      onClick={() => setColor(hex)}
                      aria-pressed={color === hex}
                      aria-label={`Colour ${hex}`}
                      className={`flex h-9 w-9 items-center justify-center rounded-full border-2 ${
                        color === hex ? 'border-garage-text' : 'border-transparent'
                      }`}
                      style={{ background: hex }}
                    >
                      {color === hex && <Check aria-hidden="true" className="h-4 w-4 text-white" />}
                    </button>
                  ))}
                </div>
              </div>
            )}

            <div className="flex justify-end">
              <Button variant="primary" icon={Check} loading={saving} disabled={!dirty} onClick={() => void save()}>
                Save
              </Button>
            </div>
          </div>
        </Card>

        <PhoneAppCard />

        <MyPhoneCard
          sharing={profile.share_location}
          onSharingChange={(share) => setProfile((p) => (p ? { ...p, share_location: share } : p))}
        />
      </div>
    </div>
  )
}
