/**
 * The app's map marker (white pin, blue circle, car), the same mark as the
 * iPhone app's icon. Decorative: callers give the accessible name.
 */
export default function MarkerMark({ size = 36, className = '' }: { size?: number; className?: string }) {
  return (
    <svg aria-hidden="true" width={size} height={size} viewBox="0 0 100 100" className={className}>
      <defs>
        <linearGradient id="gt-pin" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor="#ffffff" />
          <stop offset="1" stopColor="#e2e8f3" />
        </linearGradient>
        <linearGradient id="gt-disc" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0" stopColor="#4c88e8" />
          <stop offset="1" stopColor="#2c5cc4" />
        </linearGradient>
      </defs>
      <path
        d="M50 98L21.57 58.42A35 35 0 1 1 78.43 58.42Z"
        fill="url(#gt-pin)"
      />
      <circle cx="50" cy="38" r="26" fill="url(#gt-disc)" />
      <g transform="translate(50 38) scale(0.84) translate(-50 -44)">
      <path
        d="M38.5 35.6 41.6 27c.6-1.7 2.2-2.8 4-2.8h8.8c1.8 0 3.4 1.1 4 2.8l3.1 8.6c2.9.3 5 2.7 5 5.6v8.2c0 1.3-.9 2.5-2.1 2.9v3.9c0 1.2-1 2.2-2.2 2.2h-2.3c-1.2 0-2.2-1-2.2-2.2v-3.6H40.3v3.6c0 1.2-1 2.2-2.2 2.2h-2.3c-1.2 0-2.2-1-2.2-2.2v-3.9c-1.2-.4-2.1-1.6-2.1-2.9v-8.2c0-2.9 2.1-5.3 5-5.6zM42.8 35.4h14.4l-2.3-6.6c-.1-.4-.5-.6-.9-.6h-8c-.4 0-.8.2-.9.6z"
        fill="#fff"
      />
      <circle cx="38.7" cy="44.6" r="2.9" fill="#ffc857" />
      <circle cx="61.3" cy="44.6" r="2.9" fill="#ffc857" />
      <rect x="45" y="43.2" width="10" height="2.8" rx="1.4" fill="#3b6fd6" />
      </g>
    </svg>
  )
}
