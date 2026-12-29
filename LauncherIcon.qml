import QtQuick
import qs.Commons
import qs.Ui

// A rounded icon tile shared by result rows and the detail pane. Shows the
// real application icon when one resolves and falls back to the item's glyph.
Item {
    id: root

    property string iconSource: ""
    property string glyph: ""
    property real size: Style.space(30)
    property color foreground: Commons.Color.foreground
    property color background: Util.alpha(Commons.Color.foreground, 0.06)
    property color glyphColor: Commons.Color.foreground
    property bool failed: false

    readonly property bool hasImage: iconSource !== "" && !failed
    readonly property real tileRadius: Style.cornerRadius > 0
        ? Math.min(Style.cornerRadius, Math.round(size * 0.26)) : 0

    width: size
    height: size

    onIconSourceChanged: failed = false

    CornerRectangle {
        anchors.fill: parent
        radius: root.tileRadius
        color: root.background
        border.width: 0
    }

    Image {
        anchors.fill: parent
        anchors.margins: Math.max(2, Math.round(root.size * 0.13))
        visible: root.hasImage
        source: root.iconSource
        sourceSize: Qt.size(Math.round(root.size * 2), Math.round(root.size * 2))
        fillMode: Image.PreserveAspectFit
        smooth: true
        asynchronous: false
        onStatusChanged: if (status === Image.Error) root.failed = true
    }

    Text {
        anchors.centerIn: parent
        visible: !root.hasImage
        textFormat: Text.PlainText
        text: root.glyph
        color: root.glyphColor
        font.family: Style.font.menuFamily
        font.pixelSize: Math.round(root.size * 0.54)
    }
}
