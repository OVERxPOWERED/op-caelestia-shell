import QtQuick

QtObject {
    property string currentName
    property bool hasCurrent
    property bool hovered

    signal detachRequested(mode: string)
}
