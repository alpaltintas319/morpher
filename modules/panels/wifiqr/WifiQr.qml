import QtQuick 6.11
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import "../../../Island"
import "../../../core/brain/util"

// The connected Wi-Fi as a QR code, inside the notch. Every open makes a new
// code with morpher-network-qr, which first prints
// "meta<TAB>iface<TAB>security<TAB>ssid", then a square matrix of 0/1. The
// payload may pin the interface and the title ({"iface", "ssid"}); with
// {"returnTo": "core.network"} closing reopens that panel. The password is
// read only when "Show password" is clicked, and forgotten on close.
HostedCard {
  id: root
  property var shell: null
  property var manifest: null

  property string iface: ""
  property string ssid: ""
  property bool secured: false
  property string returnTo: ""
  property var qrRows: []
  property int qrSize: 0
  property string error: ""
  property bool loading: false
  property bool stopping: false        // a killed run: drop whatever it still prints
  property bool generateAfterStop: false
  property string nextIface: ""
  property string password: ""
  property bool passwordShown: false
  property string passwordError: ""
  property bool passwordStopping: false
  readonly property bool hasCode: root.qrSize > 0 && !root.loading && root.error === ""

  cardItem: keys
  closeWhenReplaced: true
  cardWidth: qrCard.fullWidth
  cardHeight: content.implicitHeight + qrCard.pad * 2
  readonly property color textDim: Qt.rgba(1, 1, 1, 0.55)
  readonly property color errorColor: "#ff6b6b"

  function open(payloadJson) {
    let payload = {}
    try { payload = JSON.parse(payloadJson || "{}") || {} } catch (e) {}
    // a new open may share another network: never keep the old title
    root.ssid = payload.ssid !== undefined ? String(payload.ssid) : ""
    root.returnTo = payload.returnTo !== undefined ? String(payload.returnTo) : ""
    root.generate(String(payload.iface || ""))
    root.opened = true
    Qt.callLater(() => { if (root.opened) keys.forceActiveFocus() })
  }
  function focusKeys() { keys.forceActiveFocus() }

  function close() {
    root.opened = false
    root.generateAfterStop = false
    if (qr.running) {
      root.stopping = true
      qr.running = false
    }
    if (passwordReader.running) passwordReader.running = false
    root.qrSize = 0
    root.qrRows = []
    root.error = ""
    root.loading = false
    root.iface = ""
    root.ssid = ""
    root.secured = false
    root.password = ""
    root.passwordShown = false
    root.passwordError = ""
  }

  // hide() tears this panel down: read returnTo first, reopen detached
  function dismiss() {
    const back = root.returnTo
    root.returnTo = ""
    if (back !== "") Quickshell.execDetached(["bash", "-c", "sleep 0.3; morpher-shell shell summon " + back + " '{}'"])
    if (root.shell && typeof root.shell.hide === "function") root.shell.hide(root.manifest?.id || "morpher.wifiqr")
    else root.close()
  }

  function generate(wantedIface) {
    if (qr.running) {                  // the latest request wins
      root.generateAfterStop = true
      root.nextIface = wantedIface
      if (!root.stopping) {
        root.stopping = true
        qr.running = false
      }
      return
    }
    root.qrSize = 0
    root.qrRows = []
    root.error = ""
    root.loading = true
    root.stopping = false
    // maybe another network now: no password from before may survive
    root.iface = ""
    root.secured = false
    root.password = ""
    root.passwordShown = false
    root.passwordError = ""
    if (passwordReader.running) {
      root.passwordStopping = true
      passwordReader.running = false
    }
    qr.command = wantedIface ? ["morpher-network-qr", "--meta", wantedIface] : ["morpher-network-qr", "--meta"]
    qr.running = true
  }

  function readCode(text) {
    const lines = String(text || "").trim().split(/\r?\n/).filter(line => line !== "")
    if (lines.length > 0 && lines[0].indexOf("meta\t") === 0) {
      const fields = lines.shift().split("\t")
      if (fields[1]) root.iface = fields[1]
      if (fields.slice(3).join("\t") !== "") root.ssid = fields.slice(3).join("\t")
      root.secured = !!fields[2] && fields[2] !== "nopass"
    } else root.secured = false
    // a broken matrix shows nothing rather than a code that can't scan
    const size = lines.length > 0 ? lines[0].length : 0
    const square = size === lines.length && lines.every(line => line.length === size && /^[01]+$/.test(line))
    root.qrRows = square ? lines : []
    root.qrSize = square ? size : 0
    if (root.qrSize > 0) root.error = ""
  }

  function togglePassword() {
    if (root.passwordShown) { root.passwordShown = false; return }
    if (root.password !== "") { root.passwordShown = true; return }
    if (passwordReader.running || !root.iface) return
    root.passwordError = ""
    root.passwordStopping = false
    passwordReader.command = [Util.localPath(Qt.resolvedUrl("morpher-network-password")), root.iface]
    passwordReader.running = true
  }

  // the output of a killed run can still arrive after it: `stopping` stays
  // set until the next generate() so it is dropped
  Process {
    id: qr
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: if (!root.stopping) root.readCode(text) }
    stderr: StdioCollector { waitForEnd: true; onStreamFinished: if (!root.stopping) root.error = String(text || "").trim() }
    onExited: exitCode => {
      root.loading = false
      if (root.generateAfterStop) {
        root.generateAfterStop = false
        Qt.callLater(() => root.generate(root.nextIface))
        return
      }
      if (root.stopping) return
      if (exitCode !== 0 || root.qrSize === 0) {
        root.qrSize = 0
        root.qrRows = []
        if (root.error === "") root.error = "Could not generate the Wi-Fi QR code"
      }
    }
  }

  // nothing is kept when the card is gone or the lookup was cancelled
  Process {
    id: passwordReader
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: if (root.opened && !root.passwordStopping) root.password = String(text || "").trim()
    }
    onExited: exitCode => {
      if (root.passwordStopping || !root.opened) return
      if (exitCode === 0 && root.password !== "") root.passwordShown = true
      else root.passwordError = "Could not read the Wi-Fi password"
    }
  }

  Item {
    id: keys
    anchors.fill: parent
    focus: true
    Keys.onEscapePressed: root.dismiss()

    Item {
      id: qrCard
      readonly property int pad: 14
      readonly property real fullWidth: 340
      width: qrCard.fullWidth
      height: content.implicitHeight + qrCard.pad * 2
      anchors.horizontalCenter: parent.horizontalCenter
      clip: true
      MouseArea { anchors.fill: parent }   // clicks inside don't close

      ColumnLayout {
        id: content
        x: qrCard.pad
        y: qrCard.pad
        width: qrCard.fullWidth - qrCard.pad * 2
        spacing: IslandStyle.space(16)
        opacity: root.opened ? 1 : 0
        scale: root.opened ? 1 : IslandStyle.popFrom
        Behavior on opacity { IslandFade { shown: root.opened } }
        Behavior on scale { IslandPop {} }

        Text {
          Layout.maximumWidth: IslandStyle.space(320)
          Layout.alignment: Qt.AlignHCenter
          horizontalAlignment: Text.AlignHCenter
          elide: Text.ElideRight
          textFormat: Text.PlainText
          text: (root.ssid || "Wi-Fi").toUpperCase()
          color: root.textDim
          font { family: IslandStyle.font; pixelSize: IslandStyle.panelText.caption; bold: true; letterSpacing: 2 }
        }

        // one sharp rectangle per dark module; the quiet zone in the matrix
        // keeps the code clear of the rounded corners
        Rectangle {
          id: canvas
          readonly property int module: root.qrSize > 0 ? Math.max(4, Math.floor(IslandStyle.space(240) / root.qrSize)) : 0
          visible: root.hasCode
          Layout.alignment: Qt.AlignHCenter
          width: root.qrSize * canvas.module
          height: canvas.width
          radius: IslandStyle.windowRadius
          color: "white"
          Grid {
            anchors.fill: parent
            columns: root.qrSize
            Repeater {
              model: root.qrSize * root.qrSize
              Rectangle {
                required property int index
                width: canvas.module
                height: canvas.module
                color: root.qrRows[Math.floor(index / root.qrSize)].charAt(index % root.qrSize) === "1" ? "#111111" : "transparent"
              }
            }
          }
        }

        Text {
          visible: root.loading
          Layout.fillWidth: true
          horizontalAlignment: Text.AlignHCenter
          text: "Generating QR code…"
          color: root.textDim
          font { family: IslandStyle.font; pixelSize: IslandStyle.panelText.bodySmall }
        }
        Text {
          visible: root.error !== ""
          Layout.fillWidth: true
          Layout.maximumWidth: IslandStyle.space(320)
          horizontalAlignment: Text.AlignHCenter
          wrapMode: Text.Wrap
          textFormat: Text.PlainText
          text: root.error
          color: root.errorColor
          font { family: IslandStyle.font; pixelSize: IslandStyle.panelText.bodySmall }
        }
        Text {
          visible: root.hasCode
          Layout.fillWidth: true
          horizontalAlignment: Text.AlignHCenter
          text: "Scan to join this network"
          color: root.textDim
          font { family: IslandStyle.font; pixelSize: IslandStyle.panelText.bodySmall }
        }
        Text {
          visible: root.hasCode && root.secured
          Layout.fillWidth: true
          Layout.maximumWidth: IslandStyle.space(320)
          Layout.alignment: Qt.AlignHCenter
          horizontalAlignment: Text.AlignHCenter
          wrapMode: Text.WrapAnywhere
          textFormat: Text.PlainText
          text: root.passwordError !== "" ? root.passwordError : root.passwordShown ? root.password : "Show password"
          color: root.passwordError !== "" ? root.errorColor : "white"
          opacity: root.passwordShown || root.passwordError !== "" ? 1 : 0.6
          font { family: IslandStyle.font; pixelSize: IslandStyle.panelText.bodySmall }
          MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.togglePassword() }
        }
      }
    }
  }
}
