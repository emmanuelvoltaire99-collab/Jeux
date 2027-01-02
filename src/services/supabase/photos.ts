import { getSupabaseClient } from './client'

const bucket = 'round-photos'
const maxFileSize = 20 * 1024 * 1024
/** Plus grand côté de chaque étape. Les premières sont trop petites pour trahir l'original. */
const stageSizes = [10, 24, 56, 1280]

export const finalStage = stageSizes.length - 1

/** Ré-encode l'image à chaque taille, ce qui retire aussi les métadonnées (position GPS…). */
async function renderStages(file: Blob): Promise<Blob[]> {
  if (file.size > maxFileSize) throw new Error('Cette image est trop lourde (20 Mo maximum).')
  const bitmap = await createImageBitmap(file).catch(() => {
    throw new Error('Ce fichier n’est pas une image lisible.')
  })
  const stages = await Promise.all(stageSizes.map((size) => {
    const scale = Math.min(1, size / Math.max(bitmap.width, bitmap.height))
    const canvas = document.createElement('canvas')
    canvas.width = Math.max(1, Math.round(bitmap.width * scale))
    canvas.height = Math.max(1, Math.round(bitmap.height * scale))
    const drawing = canvas.getContext('2d')
    if (!drawing) throw new Error('Ton navigateur ne peut pas préparer l’image.')
    drawing.fillStyle = '#fff'
    drawing.fillRect(0, 0, canvas.width, canvas.height)
    drawing.imageSmoothingQuality = 'high'
    drawing.drawImage(bitmap, 0, 0, canvas.width, canvas.height)
    return new Promise<Blob>((resolve, reject) => {
      canvas.toBlob((blob) => blob ? resolve(blob) : reject(new Error('L’image n’a pas pu être préparée.')), 'image/jpeg', 0.85)
    })
  }))
  bitmap.close()
  return stages
}

/** Transforme un emoji de la bibliothèque en image, envoyée ensuite comme une photo. */
export function renderEmoji(emoji: string): Promise<Blob> {
  const canvas = document.createElement('canvas')
  canvas.width = 800
  canvas.height = 800
  const drawing = canvas.getContext('2d')
  if (!drawing) return Promise.reject(new Error('Ton navigateur ne peut pas préparer l’image.'))
  drawing.fillStyle = '#F8F6F2'
  drawing.fillRect(0, 0, 800, 800)
  drawing.font = '520px sans-serif'
  drawing.textAlign = 'center'
  drawing.textBaseline = 'middle'
  // Un rébus de plusieurs emojis est réduit pour tenir dans l'image.
  const size = Math.min(520, Math.floor((520 * 720) / drawing.measureText(emoji).width))
  drawing.font = `${size}px sans-serif`
  drawing.fillText(emoji, 400, 430)
  return new Promise((resolve, reject) => {
    canvas.toBlob((blob) => blob ? resolve(blob) : reject(new Error('L’image n’a pas pu être préparée.')), 'image/png')
  })
}

function photoPath(roomId: string, roundId: string, stage: number): string {
  return `${roomId}/${roundId}/${stage}.jpg`
}

export async function sendPhoto(roomId: string, roundId: string, image: Blob, answer: string): Promise<void> {
  const stages = await renderStages(image)
  const supabase = await getSupabaseClient()
  await Promise.all(stages.map(async (blob, stage) => {
    const { error } = await supabase.storage.from(bucket)
      .upload(photoPath(roomId, roundId, stage), blob, { contentType: 'image/jpeg', upsert: true })
    if (error) throw error
  }))
  const { error } = await supabase.rpc('submit_photo', { p_round_id: roundId, p_answer: answer })
  if (error) throw error
}

export async function downloadPhoto(roomId: string, roundId: string, stage: number): Promise<Blob> {
  const { data, error } = await (await getSupabaseClient()).storage.from(bucket).download(photoPath(roomId, roundId, stage))
  if (error) throw error
  return data
}

export async function deletePhotos(roomId: string, roundIds: string[]): Promise<void> {
  const paths = roundIds.flatMap((roundId) => stageSizes.map((_, stage) => photoPath(roomId, roundId, stage)))
  const { error } = await (await getSupabaseClient()).storage.from(bucket).remove(paths)
  if (error) throw error
}
