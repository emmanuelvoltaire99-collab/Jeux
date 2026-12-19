import { useId, useState, type FormEvent } from 'react'

type TextFormProps = {
  id?: string
  label: string
  placeholder: string
  button: string
  maxLength: number
  isDisabled: boolean
  onSubmit: (text: string) => void
}

/** Champ d'une ligne et son bouton d'envoi. */
export function TextForm({ id, label, placeholder, button, maxLength, isDisabled, onSubmit }: TextFormProps) {
  const [text, setText] = useState('')
  const generatedId = useId()
  const inputId = id ?? generatedId

  function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    if (text.trim()) onSubmit(text.trim())
  }

  return (
    <form className="answer-control" onSubmit={handleSubmit}>
      <label htmlFor={inputId}>{label}</label>
      <div>
        <input id={inputId} value={text} onChange={(event) => setText(event.target.value)} maxLength={maxLength} placeholder={placeholder} autoComplete="off" />
        <button className="start-button" type="submit" disabled={isDisabled || !text.trim()}>{button}</button>
      </div>
    </form>
  )
}
