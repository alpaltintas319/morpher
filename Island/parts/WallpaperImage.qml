import QtQuick 6.11
import "../../core/brain/util"

// One still wallpaper, cropped to fill. Nothing for a video path.
// A version above 0 is added to the URL, so the same file decodes afresh.
Item {
  id: still

  property string path: ""
  property int version: 0
  property bool cached: version === 0
  // when set, nothing loads until decodeSize is known, and it decodes at that size
  property bool constrainDecode: false
  property size decodeSize: Qt.size(0, 0)

  readonly property bool video: Util.isVideoPath(path)
  readonly property int status: picture.item ? picture.item.status : Image.Null
  readonly property bool ready: status === Image.Ready
  readonly property bool failed: status === Image.Error

  Loader {
    id: picture
    anchors.fill: parent
    active: still.path !== "" && !still.video
    sourceComponent: Image {
      readonly property bool sizeKnown: !still.constrainDecode || still.decodeSize.width > 0
      source: sizeKnown ? Util.fileUrl(still.path) + (still.version ? "?v=" + still.version : "") : ""
      sourceSize.width: still.constrainDecode ? still.decodeSize.width : still.version > 0 ? width : 0
      sourceSize.height: still.constrainDecode ? still.decodeSize.height : still.version > 0 ? height : 0
      fillMode: Image.PreserveAspectCrop
      asynchronous: true
      cache: still.cached
    }
  }
}
