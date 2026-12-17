import QtQuick 6.11

// Content fade: slow in, quick out.  Behavior on opacity { IslandFade { shown: root.shown } }
NumberAnimation {
  property bool shown: true
  duration: shown ? 260 : 100
  easing.type: Easing.OutCubic
}
