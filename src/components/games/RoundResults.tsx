import { useEffect, useState } from 'react'
import type { RoomMemberRow } from '../../services/supabase/database.types'
import { getRoundResults, type PublicGameRoundRow, type RoundResultsData } from '../../services/supabase/games'
import { readField, readText } from './gameProps'

const choiceLabels: Record<string, string> = {
  done: 'L’a déjà fait',
  never: 'Ne l’a jamais fait',
  truth: 'Vérité',
  dare: 'Action',
  pass: 'A passé son tour',
}

type RoundResultsProps = {
  round: PublicGameRoundRow
  gameId: string
  currentPlayer: RoomMemberRow | null
}

export function RoundResults({ round, gameId, currentPlayer }: RoundResultsProps) {
  const [results, setResults] = useState<RoundResultsData | null>(null)
  const [hasError, setHasError] = useState(false)

  useEffect(() => {
    let active = true
    getRoundResults(round.id)
      .then((data) => {
        if (active) setResults(data)
      })
      .catch(() => {
        if (active) setHasError(true)
      })
    return () => {
      active = false
    }
  }, [round.id])

  if (hasError) return <p className="role-note" role="status">Les résultats n’ont pas pu être chargés.</p>
  if (!results) return <p className="role-note">Chargement des résultats…</p>

  const word = readText(results.round.secret_data, 'word')
  const wheelResult = readText(readField(round.round_data, 'result'), 'text')
  const voteCounts = new Map<string, { nickname: string, count: number }>()
  for (const vote of results.votes) {
    const entry = voteCounts.get(vote.target_member_id) ?? { nickname: vote.target_nickname, count: 0 }
    voteCounts.set(vote.target_member_id, { ...entry, count: entry.count + 1 })
  }
  const ranking = [...voteCounts.entries()].sort(([, a], [, b]) => b.count - a.count)
  const isEmpty = !wheelResult && results.answers.length === 0 && ranking.length === 0

  return (
    <div className="revealed-results" role="status">
      <span className="section-kicker">RÉSULTATS</span>
      {word && <p>Le mot était : <strong>{word}</strong></p>}
      {wheelResult && <p>{currentPlayer ? `${currentPlayer.nickname} : ` : ''}<strong>{wheelResult}</strong></p>}
      {isEmpty && <p>Aucune réponse pour cette manche.</p>}
      <ul>
        {results.answers.map((answer) => {
          const choice = readText(answer.answer_data, 'choice')
          const prompt = gameId === 'truth-or-dare' && choice ? readText(round.round_data, choice) : null
          const isTarget = gameId === 'best-friends-quiz' && answer.member_id === round.current_player_id
          return (
            <li key={answer.member_id}>
              <span>{answer.nickname}{isTarget ? ' (la vraie réponse)' : ''}</span>
              <strong>{answer.answer_text ?? (choice ? choiceLabels[choice] ?? choice : '—')}{prompt ? ` : ${prompt}` : ''}</strong>
            </li>
          )
        })}
        {ranking.map(([memberId, { nickname, count }]) => (
          <li key={memberId}><span>{nickname}</span><strong>{count} vote{count > 1 ? 's' : ''}</strong></li>
        ))}
      </ul>
    </div>
  )
}
