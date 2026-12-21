// Sons de alerta dos cronômetros. Os arquivos ficam em `priv/static/audio/<id>.mp3`
// (ids em `QuizProject.Plans.Sounds`). Usa Web Audio: decodifica cada arquivo uma
// vez e toca sem atraso. Só um som por vez: o novo interrompe o anterior (os
// arquivos terminam em silêncio, então o corte não se ouve).

const BASE_URL = "/audio"
const EXTENSION = "mp3"

let context = null
let current = null
const buffers = new Map()
const loading = new Map()

function getContext() {
  if (!context) {
    const Ctor = window.AudioContext || window.webkitAudioContext
    if (!Ctor) return null
    context = new Ctor()
  }
  return context
}

async function fetchAndDecode(ctx, id) {
  try {
    const response = await fetch(`${BASE_URL}/${encodeURIComponent(id)}.${EXTENSION}`)
    if (!response.ok) throw new Error(`HTTP ${response.status}`)
    return await ctx.decodeAudioData(await response.arrayBuffer())
  } catch (error) {
    console.warn(`alarm: não foi possível carregar "${id}"`, error)
    return null
  }
}

async function load(id) {
  if (buffers.has(id)) return buffers.get(id)
  if (loading.has(id)) return loading.get(id)

  const ctx = getContext()
  if (!ctx) return null

  const promise = fetchAndDecode(ctx, id)
    .then(buffer => {
      if (buffer) buffers.set(id, buffer)
      return buffer
    })
    .finally(() => loading.delete(id))

  loading.set(id, promise)
  return promise
}

// Navegadores só liberam áudio depois de um gesto do usuário.
let gestured = false

function unlock() {
  gestured = true
  const ctx = getContext()
  if (ctx && ctx.state === "suspended") ctx.resume()
}

function preload(ids) {
  ids.filter(Boolean).forEach(id => load(id))
}

function stop() {
  if (!current) return
  try {
    current.stop()
  } catch (_error) {
    // já terminou
  }
  current = null
}

async function play(id) {
  if (!id) return
  const buffer = await load(id)
  const ctx = getContext()
  if (!buffer || !ctx || ctx.state !== "running") return

  stop()
  const source = ctx.createBufferSource()
  source.buffer = buffer
  source.connect(ctx.destination)
  source.onended = () => {
    if (current === source) current = null
  }
  source.start()
  current = source
}

;["pointerdown", "keydown", "touchend"].forEach(type =>
  window.addEventListener(type, unlock, {passive: true})
)

// Ainda sem gesto na página: o navegador pode manter o áudio bloqueado.
function blocked() {
  return !gestured
}

export const alarm = {play, preload, stop, unlock, blocked}
