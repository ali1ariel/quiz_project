// Sons de alerta dos cronômetros. Os arquivos ficam em `priv/static/audio/<id>.mp3`
// (ids em `QuizProject.Plans.Sounds`). Usa Web Audio: decodifica cada arquivo uma
// vez e toca sem atraso. Só um som por vez: o novo interrompe o anterior (os
// arquivos terminam em silêncio, então o corte não se ouve).
//
// `play` serve para o que acontece agora (bip, prévia de som). O alerta de fim
// usa `schedule`, que entrega o som ao relógio do próprio AudioContext: esse
// relógio não sofre o throttling que o navegador aplica a `setTimeout` e
// `setInterval` em aba oculta, então o alerta toca na hora mesmo com a aba em
// segundo plano — sem depender de nenhum tick chegar no instante certo.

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

// Agenda `id` para daqui a `delayMs` no relógio do AudioContext e devolve a
// função que cancela o agendamento. Cancelar é o que impede um alerta atrasado
// de tocar: quem agendou reavalia o prazo (ver `armAlert` nos hooks) e, se o
// fim já passou, derruba o som em vez de deixar soar fora de hora.
//
// Exceção ao "um som por vez": o agendado não entra no `current`, então um bip
// dos últimos segundos não o cancela — o bip de 1s acaba antes do alerta.
function schedule(id, delayMs) {
  const ctx = getContext()
  if (!id || !ctx) return () => {}

  // Alvo fixado antes do `await`: o tempo de decodificar não desloca o alerta.
  const at = ctx.currentTime + Math.max(0, delayMs) / 1000
  let source = null
  let cancelled = false

  load(id).then(buffer => {
    if (cancelled || !buffer || ctx.state === "closed") return
    source = ctx.createBufferSource()
    source.buffer = buffer
    source.connect(ctx.destination)
    source.start(Math.max(at, ctx.currentTime))
  })

  return () => {
    cancelled = true
    // Cancelar só faz sentido antes de começar. Depois que o alerta saiu, o
    // servidor vira a etapa logo em seguida e o reagendamento cancelaria o som
    // no meio — aqui ele fica tocando até o fim.
    if (!source || ctx.currentTime >= at) return
    try {
      source.stop()
    } catch (_error) {
      // já terminou
    }
    source = null
  }
}

let keeper = null
const awake = new Set()

// Mantém o contexto acordado enquanto um cronômetro roda. Contexto suspenso tem
// o `currentTime` parado, e alerta agendado num relógio parado não toca na hora.
// A fonte em loop é um sinal mínimo (0.0001) em vez de silêncio absoluto: o
// navegador suspende um contexto que não produz saída nenhuma, mesmo com uma
// fonte ativa. O nível é inaudível, mas pode acender o indicador de áudio da aba.
//
// `owner` é o id do elemento do hook: a tela de execução e a pílula da barra
// podem estar montadas ao mesmo tempo (planos diferentes), e uma pausar não
// pode derrubar o contexto de que a outra ainda depende.
function keepAwake(owner, on) {
  const ctx = getContext()
  if (!ctx) return

  if (on) awake.add(owner)
  else awake.delete(owner)

  if (awake.size === 0) {
    if (keeper) {
      try {
        keeper.stop()
      } catch (_error) {
        // já parou
      }
      keeper = null
    }
    return
  }

  if (ctx.state === "suspended") ctx.resume()
  if (keeper) return

  const buffer = ctx.createBuffer(1, 2, ctx.sampleRate)
  const data = buffer.getChannelData(0)
  data[0] = 0.0001
  data[1] = -0.0001

  const source = ctx.createBufferSource()
  source.buffer = buffer
  source.loop = true
  source.connect(ctx.destination)
  source.start()
  keeper = source
}

;["pointerdown", "keydown", "touchend"].forEach(type =>
  window.addEventListener(type, unlock, {passive: true})
)

// Ainda sem gesto na página: o navegador pode manter o áudio bloqueado.
function blocked() {
  return !gestured
}

export const alarm = {play, schedule, keepAwake, preload, stop, unlock, blocked}
