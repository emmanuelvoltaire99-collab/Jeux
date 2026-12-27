/**
 * Petit stockage local (IndexedDB) : dernier état visible de la salle pour l'afficher sans réseau,
 * et actions en attente d'envoi. Chaque clé commence par l'identifiant du joueur : un autre compte
 * sur le même appareil ne lit pas ces données. Rien de secret n'y est écrit (ni rôle, ni clé de
 * manche) : seulement ce que le serveur a déjà montré à ce joueur.
 * Sans IndexedDB (navigation privée, ancien navigateur), tout fonctionne, sans mémoire locale.
 */
type StoreName = 'state' | 'actions'

let opening: Promise<IDBDatabase | null> | undefined

function open(): Promise<IDBDatabase | null> {
  opening ??= new Promise((resolve) => {
    try {
      const request = indexedDB.open('pyjama-party', 1)
      request.onupgradeneeded = () => {
        request.result.createObjectStore('state')
        request.result.createObjectStore('actions')
      }
      request.onsuccess = () => resolve(request.result)
      request.onerror = () => resolve(null)
      request.onblocked = () => resolve(null)
    } catch {
      resolve(null)
    }
  })
  return opening
}

async function run<T>(store: StoreName, mode: IDBTransactionMode, action: (objects: IDBObjectStore) => IDBRequest<T>): Promise<T | undefined> {
  const db = await open()
  if (!db) return undefined
  return new Promise((resolve) => {
    try {
      const request = action(db.transaction(store, mode).objectStore(store))
      request.onsuccess = () => resolve(request.result)
      request.onerror = () => resolve(undefined)
    } catch {
      resolve(undefined)
    }
  })
}

export function readLocal<T>(store: StoreName, key: string): Promise<T | undefined> {
  return run<T>(store, 'readonly', (objects) => objects.get(key) as IDBRequest<T>)
}

export async function writeLocal(store: StoreName, key: string, value: unknown): Promise<void> {
  await run(store, 'readwrite', (objects) => objects.put(value, key))
}

export async function deleteLocal(store: StoreName, key: string): Promise<void> {
  await run(store, 'readwrite', (objects) => objects.delete(key))
}

/** Toutes les valeurs dont la clé commence par `prefix`. */
export async function listLocal<T>(store: StoreName, prefix: string): Promise<T[]> {
  const range = IDBKeyRange.bound(prefix, prefix + '\uffff')
  return (await run<T[]>(store, 'readonly', (objects) => objects.getAll(range) as IDBRequest<T[]>)) ?? []
}
