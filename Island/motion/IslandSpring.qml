import QtQuick 6.11

// Every change of the island's size moves with this:
//   Behavior on width { IslandSpring {} }
// spring = stiffness, lower damping = more bounce.
SpringAnimation {
  spring: 4
  damping: 0.28
  epsilon: 0.25
}
