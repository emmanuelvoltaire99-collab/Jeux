// Joue les mélodies par synthèse (Web Audio) : aucun fichier audio n'est distribué.
const semitones: Record<string, number> = { C: 0, 'C#': 1, D: 2, 'D#': 3, E: 4, F: 5, 'F#': 6, G: 7, 'G#': 8, A: 9, 'A#': 10, B: 11 }

let context: AudioContext | undefined

export function isSoundReady(): boolean {
  return context?.state === 'running'
}

/** À appeler depuis un clic : les navigateurs mobiles bloquent le son sinon. */
export async function enableSound(): Promise<void> {
  context ??= new AudioContext()
  await context.resume()
  if (context.state !== 'running') throw new Error('Le son est bloqué par le navigateur.')
}

type Note = { frequency: number | null, start: number, duration: number }

function parseMelody(melody: string, tempo: number): Note[] {
  let start = 0
  return melody.split(' ').map((token) => {
    const [name, beats] = token.split(':')
    const duration = Number(beats) * 60 / tempo
    const match = /^([A-G]#?)(\d)$/.exec(name)
    if (!Number.isFinite(duration) || (name !== 'R' && !match)) throw new Error('Extrait illisible.')
    const midi = match ? semitones[match[1]] + (Number(match[2]) + 1) * 12 : null
    const note = { frequency: midi === null ? null : 440 * 2 ** ((midi - 69) / 12), start, duration }
    start += duration
    return note
  })
}

/** Lance la mélodie dans `delay` secondes ; négatif si elle a déjà commencé. Renvoie l'arrêt. */
export function playMelody(melody: string, tempo: number, delay: number): () => void {
  const notes = parseMelody(melody, tempo)
  if (!context) throw new Error('Le son n’est pas activé.')
  const output = context.createGain()
  output.gain.value = 0.35
  output.connect(context.destination)
  const origin = context.currentTime + delay

  for (const { frequency, start, duration } of notes) {
    const at = origin + start
    if (frequency === null || at < context.currentTime) continue
    const oscillator = context.createOscillator()
    const envelope = context.createGain()
    oscillator.type = 'triangle'
    oscillator.frequency.value = frequency
    envelope.gain.setValueAtTime(0.0001, at)
    envelope.gain.exponentialRampToValueAtTime(1, at + 0.02)
    envelope.gain.exponentialRampToValueAtTime(0.0001, at + duration * 0.95)
    oscillator.connect(envelope).connect(output)
    oscillator.start(at)
    oscillator.stop(at + duration)
  }
  return () => output.disconnect()
}
