import QtQuick
import qs.Commons as Commons

Image {
  id: root

  property string path: ""
  property int version: 0
  property string versionPrefix: ""
  property bool cached: true
  property bool constrainDecode: true
  property size decodeSize: Qt.size(0, 0)
  readonly property bool ready: status === Image.Ready

  fillMode: Image.PreserveAspectCrop
  asynchronous: true
  cache: cached
  source: path ? Commons.Util.fileUrl(path) : ""
  sourceSize: (constrainDecode && decodeSize.width > 0 && decodeSize.height > 0) ? decodeSize : Qt.size(0, 0)
}
