import { useState, type FormEvent } from 'react'
import { Lightbulb } from 'lucide-react'
import { passTwoTruths, revealTwoTruths, submitTwoTruths, voteTwoTruths } from '../../services/supabase/games'
import { readField, readList, readText, type GameProps } from './gameProps'
import { t } from '../../i18n'

const maxLength = 140

/** Formulaire du joueur désigné : trois affirmations, et laquelle est fausse. */
function StatementsForm({ isDisabled, onSubmit }: { isDisabled: boolean, onSubmit: (statements: string[], lie: number) => void }) {
  const [statements, setStatements] = useState(['', '', ''])
  const [lie, setLie] = useState<number | null>(null)
  const isComplete = statements.every((text) => text.trim()) && lie !== null

  function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    if (isComplete) onSubmit(statements.map((text) => text.trim()), lie)
  }

  return (
    <form className="two-truths-form" onSubmit={handleSubmit}>
      <p className="role-note">{t('Écris deux vérités et un mensonge sur toi, puis coche le mensonge.')}</p>
      {statements.map((text, index) => (
        <div key={index} className={lie === index ? 'two-truths-field is-lie' : 'two-truths-field'}>
          <label htmlFor={`statement-${index}`}>{t('Affirmation {count}', { count: index + 1 })}</label>
          <input
            id={`statement-${index}`}
            value={text}
            maxLength={maxLength}
            autoComplete="off"
            placeholder={index === 0 ? t('Par exemple : j’ai déjà dormi dans un train') : ''}
            onChange={(event) => setStatements(statements.map((item, position) => position === index ? event.target.value : item))}
          />
          <label className="setting-check">
            <input type="radio" name="lie" checked={lie === index} onChange={() => setLie(index)} />
            {t('C’est le mensonge')}
          </label>
        </div>
      ))}
      <button className="start-button" type="submit" disabled={isDisabled || !isComplete}>{t('Envoyer mes affirmations')}</button>
    </form>
  )
}

export function TwoTruthsGame({ round, members, currentMember, currentPlayer, isCurrentPlayer, isHost, isOnline, myAnswer, isAction, onAction }: GameProps) {
  const data = round.round_data
  const phase = readText(data, 'phase') ?? 'writing'
  const theme = readText(data, 'theme')
  const presenter = currentPlayer?.nickname ?? t('Le joueur désigné')
  const statementsField = readField(data, 'statements')
  const statements = Array.isArray(statementsField) ? statementsField.filter((item) => typeof item === 'string') : []
  const voted = readList(data, 'voted')
  const voters = members.filter((member) => member.id !== round.current_player_id)
  const myChoice = readField(myAnswer?.answer_data, 'choice')

  if (phase === 'writing') {
    return (
      <div className="two-truths">
        {theme && <p className="two-truths-theme"><Lightbulb size={16} aria-hidden="true" /> {t('Idée de thème : {theme} (facultatif)', { theme })}</p>}
        {isCurrentPlayer
          ? (
            <>
              <StatementsForm isDisabled={isAction} onSubmit={(list, lie) => onAction(() => submitTwoTruths(round.id, list, lie))} />
              <button className="leave-button" type="button" disabled={isAction} onClick={() => onAction(() => passTwoTruths(round.id))}>{t('Passer mon tour')}</button>
            </>
          )
          : <p className="role-note" role="status">{t('{name} écrit deux vérités et un mensonge…', { name: presenter })}</p>}
      </div>
    )
  }

  return (
    <div className="two-truths">
      <p className="role-note">
        {isCurrentPlayer
          ? isOnline ? t('Les autres cherchent ton mensonge. Garde ton sérieux !') : t('Lis tes affirmations à voix haute, sans te trahir.')
          : t('Laquelle de ces affirmations de {name} est fausse ?', { name: presenter })}
      </p>
      <ol className="two-truths-list">
        {statements.map((text, index) => {
          const isSelected = myChoice === index
          return (
            <li key={index}>
              {isCurrentPlayer || currentMember === null
                ? <span className="two-truths-statement">{text}</span>
                : (
                  <button type="button" className={isSelected ? 'two-truths-statement is-selected' : 'two-truths-statement'} aria-pressed={isSelected} disabled={isAction} onClick={() => onAction(() => voteTwoTruths(round.id, index))}>
                    {text}
                  </button>
                )}
            </li>
          )
        })}
      </ol>
      {!isCurrentPlayer && myChoice !== undefined && <p className="role-note" role="status">{t('Vote enregistré. Tu peux encore changer d’avis.')}</p>}
      <p className="role-note">{t('{count} / {total} ont voté', { count: voted.filter((id) => voters.some((member) => member.id === id)).length, total: voters.length })}</p>
      {isHost && <button className="start-button" type="button" disabled={isAction} onClick={() => onAction(() => revealTwoTruths(round.id))}>{t('Révéler le mensonge')}</button>}
    </div>
  )
}
