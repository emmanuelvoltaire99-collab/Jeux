import { Check, Hand, Hourglass } from 'lucide-react'
import type { Guide } from '../guide'
import { t, type Message } from '../i18n'

const steps: Message[] = ['Réunir', 'Choisir', 'Jouer', 'Révéler']

/** Où en est la partie, et ce que ce joueur doit faire maintenant. */
export function GuideBanner({ guide }: { guide: Guide }) {
  return (
    <div className={guide.isMyTurn ? 'guide is-my-turn' : 'guide'}>
      <ol className="guide-steps" aria-label={t('Étapes de la partie')}>
        {steps.map((step, index) => (
          <li
            key={step}
            className={index < guide.step ? 'is-done' : undefined}
            aria-current={index === guide.step ? 'step' : undefined}
          >
            <span aria-hidden="true">{index < guide.step ? <Check size={13} /> : index + 1}</span>
            {t(step)}
          </li>
        ))}
      </ol>
      <p className="guide-task" role="status">
        {guide.isMyTurn ? <Hand size={20} aria-hidden="true" /> : <Hourglass size={20} aria-hidden="true" />}
        <span><strong>{guide.isMyTurn ? t('À toi') : t('En attente')}</strong> {guide.text}</span>
      </p>
    </div>
  )
}
