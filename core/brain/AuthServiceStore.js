// Keeps the lock and polkit modules alive outside the host's object tree.
//
// Not `.pragma library` on purpose: every QML file that imports this gets its
// own copy of these variables, so only Host.qml's copy ever holds the modules
// that see passwords. Another file importing it finds an empty store.

var held = ({})

function has(id) {
  return held[id] !== undefined
}

function ids() {
  return Object.keys(held)
}

function put(id, module) {
  var old = held[id]
  held[id] = module
  if (old && old !== module) old.destroy()
}

function setManifest(id, manifest) {
  var module = held[id]
  if (module && "manifest" in module) module.manifest = manifest
}

function drop(id) {
  var module = held[id]
  delete held[id]
  if (module) module.destroy()
}
