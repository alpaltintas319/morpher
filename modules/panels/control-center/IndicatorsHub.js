.pragma library
// every live indicator: one refresh reaches all of them, and only the first
// answers the core.indicators command (one handler per target)
var items = []
function lead() { items.forEach(function (item, i) { item.lead = i === 0 }) }
function add(item) { if (items.indexOf(item) === -1) items.push(item); lead() }
function remove(item) { var i = items.indexOf(item); if (i !== -1) items.splice(i, 1); lead() }
function refreshAll() { items.slice().forEach(function (item) { item.refresh() }) }
