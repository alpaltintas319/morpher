pragma Singleton
import QtQuick 6.11
import Quickshell
import Quickshell.Io

// Every Command (an IpcHandler) registers here, so the shell's socket can
// run it directly; morpher-shell falls back to qs ipc when a call is SKIPped.
Singleton {
  id: root

  property var handlers: []
  readonly property var builtins: names(bare)

  IpcHandler { id: bare; enabled: false }

  function names(object) {
    const out = []
    for (const key in object) if (typeof object[key] === "function") out.push(key)
    return out
  }

  function register(handler) { if (handlers.indexOf(handler) === -1) handlers.push(handler) }
  function unregister(handler) {
    const i = handlers.indexOf(handler)
    if (i !== -1) handlers.splice(i, 1)
  }

  // { ran, output }: ran = false when no such target/method or wrong arg count
  function call(target, method, args) {
    const handler = handlers.find(h => h && h.enabled && h.target === target)
    if (!handler) return { ran: false }
    const declared = names(handler).filter(n => builtins.indexOf(n) === -1 && !/Changed$/.test(n))
    if (declared.indexOf(method) === -1 || handler[method].length !== args.length) return { ran: false }
    try {
      const result = handler[method].apply(handler, args)
      return { ran: true, output: result === undefined || result === null ? "" : String(result) }
    } catch (error) {
      console.warn("ipc " + target + " " + method + " failed: " + error)
      return { ran: true, output: "" }
    }
  }
}
