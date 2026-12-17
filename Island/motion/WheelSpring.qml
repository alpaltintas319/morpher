import QtQuick 6.11

// Every wheel turns with this:  Behavior on pos { WheelSpring {} }
SpringAnimation { spring: 7; damping: 0.62; mass: 1; epsilon: 0.002 }
