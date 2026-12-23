import { Check, Link2 } from 'lucide-react'
import { t } from '../i18n'

type InviteCodeProps = {
  joinCode: string | null
  onCopyCode: () => void
  onCopyLink: () => void
  /** Pendant la partie : rappelle que l'arrivant joue dès la manche suivante. */
  isRunning?: boolean
}

/** Code et lien d'invitation, visibles par l'hôte et les participants. */
export function InviteCode({ joinCode, onCopyCode, onCopyLink, isRunning = false }: InviteCodeProps) {
  if (!joinCode) return null
  return (
    <div className="room-code">
      <div>
        <span>{t('Code d’invitation')}</span>
        <strong>{joinCode}</strong>
        {isRunning && <small>{t('La partie est lancée : les nouveaux venus jouent dès la manche suivante.')}</small>}
      </div>
      <div className="room-code-actions">
        <button className="copy-button" type="button" onClick={onCopyCode}><Check size={16} /> {t('Copier le code')}</button>
        <button className="copy-button" type="button" onClick={onCopyLink}><Link2 size={16} /> {t('Copier le lien')}</button>
      </div>
    </div>
  )
}
