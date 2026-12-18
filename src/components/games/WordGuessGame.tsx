import { useEffect, useState } from 'react'
import { getRoundSecret } from '../../services/supabase/games'
import { AnswerForm } from './AnswerForm'
import { readText, type GameProps } from './gameProps'

function SecretWord({ roundId }: { roundId: string }) {
  const [word, setWord] = useState<string | null>(null)
  const [hasError, setHasError] = useState(false)

  useEffect(() => {
    let active = true
    getRoundSecret(roundId)
      .then((secret) => {
        if (!active) return
        const secretWord = readText(secret, 'word')
        setWord(secretWord)
        setHasError(!secretWord)
      })
      .catch(() => {
        if (active) setHasError(true)
      })
    return () => {
      active = false
    }
  }, [roundId])

  return (
    <div className="presenter-secret">
      <span>Mot secret</span>
      <strong>{word ?? (hasError ? 'Mot indisponible' : 'Chargement…')}</strong>
    </div>
  )
}

export function WordGuessGame(props: GameProps) {
  if (props.isCurrentPlayer) {
    return (
      <>
        <SecretWord key={props.round.id} roundId={props.round.id} />
        <p className="role-note">Fais deviner ce mot à voix haute, sans le prononcer ni le traduire.</p>
      </>
    )
  }

  return (
    <>
      <p className="role-note">{props.currentPlayer?.nickname ?? 'Le présentateur'} te fait deviner un mot.</p>
      <AnswerForm {...props} label="Ta proposition" placeholder="Écris le mot" />
    </>
  )
}
