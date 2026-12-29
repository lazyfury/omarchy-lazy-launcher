import QtQuick
import qs.Commons

// One footer hint: a small key cap followed by its action label.
Item {
    id: root

    property string keys: ""
    property string label: ""
    property color foreground: Commons.Color.foreground
    property string fontFamily: Style.font.menuFamily

    implicitWidth: inner.implicitWidth
    implicitHeight: Style.space(20)

    Row {
        id: inner
        height: root.height
        spacing: Style.space(5)

        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: keyText.implicitWidth + Style.space(10)
            height: Math.min(root.height, Style.space(18))
            radius: Style.cornerRadius > 0 ? Math.min(Style.cornerRadius, Style.space(5)) : 0
            color: Util.alpha(root.foreground, 0.08)
            border.width: 1
            border.color: Util.alpha(root.foreground, 0.16)

            Text {
                id: keyText
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: root.keys
                color: Util.alpha(root.foreground, 0.86)
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
            }
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: root.label
            color: Util.alpha(root.foreground, 0.56)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
        }
    }
}
