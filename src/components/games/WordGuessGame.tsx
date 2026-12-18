import { useEffect, useState } from 'react'
import { getRoundSecret, runRoundAction } from '../../services/supabase/games'
import { AnswerForm } from './AnswerForm'
import { readList, readNumber, readText, type GameProps } from './gameProps'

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
  const { round, members, currentMember, currentPlayer, isCurrentPlayer, isAction, onAction } = props
  const passesLeft = readNumber(round.round_data, 'passes_left')
  const solvedBy = readList(round.round_data, 'solved_by')
  const solvers = members.filter((member) => solvedBy.includes(member.id)).map((member) => member.nickname)
  const hasSolved = currentMember !== null && solvedBy.includes(currentMember.id)
  const isActive = round.status === 'active'

  return (
    <>
      {solvers.length > 0 && <p className="success-note" role="status">Trouvé par {solvers.join(', ')} !</p>}
      {isCurrentPlayer ? (
        <>
          <SecretWord key={`${round.id}-${passesLeft}`} roundId={round.id} />
          <p className="role-note">Fais deviner ce mot à voix haute, sans le prononcer ni le traduire.</p>
          {isActive && (
            <div className="choice-action-list">
              <button className="start-button" type="button" disabled={isAction} onClick={() => onAction(() => runRoundAction('confirm_word_found', round.id))}>Mot trouvé</button>
              <button className="leave-button" type="button" disabled={isAction || passesLeft < 1} onClick={() => onAction(() => runRoundAction('pass_word', round.id))}>Changer de mot ({passesLeft})</button>
            </div>
          )}
        </>
      ) : (
        <>
          <p className="role-note">{currentPlayer?.nickname ?? 'Le présentateur'} te fait deviner un mot.</p>
          {hasSolved
            ? <p className="success-note">Bravo, c’est le bon mot. Garde-le pour toi !</p>
            : <AnswerForm key={passesLeft} {...props} label="Ta proposition" placeholder="Écris le mot" />}
        </>
      )}
    </>
  )
}
