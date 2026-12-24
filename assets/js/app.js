// If you want to use Phoenix channels, run `mix help phx.gen.channel`
// to get started and then uncomment the line below.
// import "./user_socket.js"

// You can include dependencies in two ways.
//
// The simplest option is to put them in assets/vendor and
// import them using relative paths:
//
//     import "../vendor/some-package.js"
//
// Alternatively, you can `npm install some-package --prefix assets` and import
// them using a path starting with the package name:
//
//     import "some-package"
//
// If you have dependencies that try to import CSS, esbuild will generate a separate `app.css` file.
// To load it, simply add a second `<link>` to your `root.html.heex` file.

// Include phoenix_html to handle method=PUT/DELETE in forms and buttons.
import "phoenix_html"
// Establish Phoenix Socket and LiveView configuration.
import {Socket} from "phoenix"
import {LiveSocket} from "phoenix_live_view"
import {hooks as colocatedHooks} from "phoenix-colocated/quiz_project"
import topbar from "../vendor/topbar"
import Sortable from "../vendor/sortable"
import {alarm} from "./alarm"
import {timer} from "./timer"

// Exposto em `window` porque os hooks de drag-and-drop (`.SortableZone`, ver
// `PrioritiesLive.Components.drop_zone/1`) são hooks colocados — vivem como
// `<script>` dentro dos próprios arquivos `.ex` e são empacotados pelo
// esbuild a partir de um diretório de build separado (`_build/.../phoenix-colocated`),
// então não têm como importar `assets/vendor/sortable.js` por caminho
// relativo. `window.Sortable` é o único jeito de compartilhar essa
// dependência com eles sem duplicar o vendor por hook.
window.Sortable = Sortable

// Pelo mesmo motivo: os hooks de cronômetro (`.PlanRun`, `.ClockRun`) tocam os
// alertas por `window.QuizAlarm` e dividem o formato/bip/tela acesa em `window.QuizTimer`.
window.QuizAlarm = alarm
window.QuizTimer = timer

const colorScheme = window.matchMedia("(prefers-color-scheme: dark)")
const availableSkins = ["sobrio", "aurora", "classico", "neutro"]
const defaultSkin = "sobrio"

const systemTheme = () => colorScheme.matches ? "dark" : "light"

const setTheme = theme => {
  if (theme === "light" || theme === "dark") {
    localStorage.setItem("phx:theme", theme)
    document.documentElement.setAttribute("data-theme", theme)
    document.documentElement.setAttribute("data-theme-source", "user")
  } else {
    localStorage.removeItem("phx:theme")
    document.documentElement.setAttribute("data-theme", systemTheme())
    document.documentElement.setAttribute("data-theme-source", "system")
  }
}

const syncSkinSelects = skin => {
  document.querySelectorAll("[data-skin-select]").forEach(select => select.value = skin)
}

const setSkin = requestedSkin => {
  const skin = availableSkins.includes(requestedSkin) ? requestedSkin : defaultSkin

  localStorage.setItem("phx:skin", skin)
  document.documentElement.setAttribute("data-skin", skin)
  syncSkinSelects(skin)
}

setTheme(localStorage.getItem("phx:theme") || "system")
setSkin(localStorage.getItem("phx:skin") || defaultSkin)

window.addEventListener("phx:set-theme", event => setTheme(event.target.dataset.phxTheme))

// Ao trocar de página numa LiveView paginada, volta ao topo do conteúdo.
window.addEventListener("phx:scroll-to-top", () =>
  window.scrollTo({top: 0, behavior: "smooth"})
)

colorScheme.addEventListener("change", () => {
  if (document.documentElement.getAttribute("data-theme-source") === "system") {
    document.documentElement.setAttribute("data-theme", systemTheme())
  }
})

document.addEventListener("change", event => {
  if (event.target.matches?.("[data-skin-select]")) setSkin(event.target.value)
})

window.addEventListener("storage", event => {
  if (event.key === "phx:theme") setTheme(event.newValue || "system")
  if (event.key === "phx:skin") setSkin(event.newValue || defaultSkin)
})

const csrfToken = document.querySelector("meta[name='csrf-token']").getAttribute("content")
const liveSocket = new LiveSocket("/live", Socket, {
  longPollFallbackMs: 2500,
  params: {_csrf_token: csrfToken},
  hooks: {...colocatedHooks},
})

// Show progress bar on live navigation and form submits
topbar.config({barColors: {0: "#29d"}, shadowColor: "rgba(0, 0, 0, .3)"})
window.addEventListener("phx:page-loading-start", _info => topbar.show(300))
window.addEventListener("phx:page-loading-stop", _info => {
  topbar.hide()
  syncSkinSelects(document.documentElement.getAttribute("data-skin") || defaultSkin)
})

// connect if there are any LiveViews on the page
liveSocket.connect()

// Navegadores suspendem/throttlam timers em abas em background, então o
// heartbeat do socket pode parar de ser enviado e o servidor derruba a
// conexão por inatividade. Ao voltar para a aba, força a reconexão em vez
// de esperar o ciclo padrão do socket retomar.
document.addEventListener("visibilitychange", () => {
  if (document.visibilityState === "visible" && !liveSocket.isConnected()) {
    liveSocket.connect()
  }
})

// expose liveSocket on window for web console debug logs and latency simulation:
// >> liveSocket.enableDebug()
// >> liveSocket.enableLatencySim(1000)  // enabled for duration of browser session
// >> liveSocket.disableLatencySim()
window.liveSocket = liveSocket

// The lines below enable quality of life phoenix_live_reload
// development features:
//
//     1. stream server logs to the browser console
//     2. click on elements to jump to their definitions in your code editor
//
if (process.env.NODE_ENV === "development") {
  window.addEventListener("phx:live_reload:attached", ({detail: reloader}) => {
    // Enable server log streaming to client.
    // Disable with reloader.disableServerLogs()
    reloader.enableServerLogs()

    // Open configured PLUG_EDITOR at file:line of the clicked element's HEEx component
    //
    //   * click with "c" key pressed to open at caller location
    //   * click with "d" key pressed to open at function component definition location
    let keyDown
    window.addEventListener("keydown", e => keyDown = e.key)
    window.addEventListener("keyup", _e => keyDown = null)
    window.addEventListener("click", e => {
      if(keyDown === "c"){
        e.preventDefault()
        e.stopImmediatePropagation()
        reloader.openEditorAtCaller(e.target)
      } else if(keyDown === "d"){
        e.preventDefault()
        e.stopImmediatePropagation()
        reloader.openEditorAtDef(e.target)
      }
    }, true)

    window.liveReloader = reloader
  })
}

// Só em produção: em dev o service worker cachearia assets que o
// live_reload sobrescreve a cada save, mascarando mudanças.
if (process.env.NODE_ENV !== "development" && "serviceWorker" in navigator) {
  window.addEventListener("load", () => navigator.serviceWorker.register("/sw.js"))
}
