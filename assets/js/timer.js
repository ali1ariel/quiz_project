// Peças de tempo comuns às telas de execução (plano e cronômetro simples): formato
// do relógio, bip dos 3 últimos segundos e tela sempre acesa. A âncora de tempo
// (`snapshot-at` + `elapsed-ms` do servidor) e o alerta de fim ficam em cada hook,
// que sabe qual é o seu "fim" (a etapa, no plano; o countdown, no cronômetro).

const pad = (n) => String(n).padStart(2, "0")

// `1:05:00` ou `05:00`.
function clock(secs) {
  const h = Math.floor(secs / 3600)
  const m = Math.floor((secs % 3600) / 60)
  return h > 0 ? `${h}:${pad(m)}:${pad(secs % 60)}` : `${pad(m)}:${pad(secs % 60)}`
}

// `1:05:00` ou `5:00` (total, sem zero à esquerda nos minutos).
function short(secs) {
  const h = Math.floor(secs / 3600)
  const m = Math.floor((secs % 3600) / 60)
  return h > 0 ? `${h}:${pad(m)}:${pad(secs % 60)}` : `${m}:${pad(secs % 60)}`
}

// Um bip por segundo nos 3 últimos: ao entrar em 3s, 2s e 1s restantes.
function beeper() {
  let last = null
  return {
    reset() {
      last = null
    },
    tick(remainingMs, soundId, enabled = true) {
      if (!enabled || remainingMs <= 0 || remainingMs > 3000) return
      const second = Math.ceil(remainingMs / 1000)
      if (second === last) return
      last = second
      window.QuizAlarm?.play(soundId)
    },
  }
}

// Aba que volta de longe do fim (>2s) não toca um alerta atrasado.
function alertAtEnd(overshootMs, soundId) {
  if (overshootMs <= 2000) window.QuizAlarm?.play(soundId)
}

// Mantém a tela acesa enquanto `want` for verdadeiro (quando o navegador permite).
function wakeLock() {
  let lock = null
  const release = () => {
    lock?.release().catch(() => {})
    lock = null
  }
  return {
    async sync(want) {
      if (!want) return release()
      if (lock || !("wakeLock" in navigator)) return
      try {
        lock = await navigator.wakeLock.request("screen")
        lock.addEventListener("release", () => (lock = null))
      } catch (_error) {
        lock = null
      }
    },
    release,
  }
}

export const timer = {clock, short, beeper, alertAtEnd, wakeLock}
