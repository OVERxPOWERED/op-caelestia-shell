pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import M3Shapes
import Caelestia.Config
import qs.components
import qs.components.controls
import qs.components.effects
import qs.services
import ".."

StyledRect {
    id: root

    required property real centerScale
    required property int centerWidth
    required property var lock
    property Item blurSource: null
    property real absX: 0
    property real absY: 0
    property bool patternMode
    property bool interactive: true

    readonly property int patternSize: Math.max(180, Math.min(240, Math.round(centerWidth * 0.42)))
    readonly property string patternCode: GlobalConfig.lock.pattern ?? ""
    // Only with a pattern the user recorded: an empty or very short one would be trivially guessable
    readonly property bool patternAvailable: GlobalConfig.lock.enablePattern && patternCode.length >= 4

    onPatternAvailableChanged: {
        if (!patternAvailable)
            patternMode = false;
    }

    implicitWidth: {
        const w = centerWidth * 0.8;
        if (patternMode)
            return w;
        const patternToggleWidth = patternAvailable ? patternToggle.implicitWidth + inputRow.spacing : 0;
        return lock.pam.buffer ? w : Math.min(w, inputField.placeholderWidth + iconWrapper.implicitWidth + patternToggleWidth + enterButton.implicitWidth + inputRow.spacing * 2 + Tokens.padding.medium * 2);
    }
    implicitHeight: input.implicitHeight + Tokens.padding.extraSmall * 2

    color: Config.lock.useLegacyLayout ? Colours.tPalette.m3surfaceContainer : "transparent"
    radius: patternMode ? Tokens.rounding.extraLarge : Math.round((inputRow.implicitHeight + Tokens.padding.extraSmall * 2) / 2)
    antialiasing: true
    clip: true

    focus: interactive
    onActiveFocusChanged: {
        if (interactive && !activeFocus)
            forceActiveFocus();
    }

    Keys.onPressed: event => {
        if (!root.interactive || root.lock.unlocking)
            return;

        if (root.patternMode) {
            if (event.key === Qt.Key_Escape) {
                root.patternMode = false;
                event.accepted = true;
            }
            return;
        }

        if (event.key === Qt.Key_Enter || event.key === Qt.Key_Return)
            inputField.placeholder.animate = false;

        root.lock.pam.handleKey(event);
    }

    Behavior on radius {
        Anim {}
    }

    Behavior on implicitWidth {
        Anim {}
    }

    GlassBackdrop {
        visible: !Config.lock.useLegacyLayout && root.blurSource !== null
        blurSource: root.blurSource
        absX: root.absX
        absY: root.absY
        radius: root.radius
        tintOpacity: 0.22
    }

    GlassRim {
        z: 10
        radius: root.radius
        deepBevel: Config.lock.useLegacyLayout && root.patternMode
    }

    StateLayer {
        hoverEnabled: false
        cursorShape: root.patternMode ? Qt.ArrowCursor : Qt.IBeamCursor
        onClicked: parent.forceActiveFocus()
    }

    ColumnLayout {
        id: input

        anchors.centerIn: parent
        width: parent.width - Tokens.padding.extraSmall * 2
        spacing: patternContainer.visible ? Tokens.spacing.medium : 0

        Item {
            id: patternContainer

            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: root.patternMode ? Tokens.padding.small : 0
            Layout.preferredWidth: root.patternSize
            Layout.preferredHeight: root.patternMode && root.patternAvailable ? root.patternSize : 0
            visible: (root.patternMode && root.patternAvailable) || height > 1
            clip: true

            Behavior on Layout.preferredHeight {
                Anim {
                    type: Anim.ExpressiveDefaultSpatial
                }
            }

            PatternGrid {
                id: patternGrid

                anchors.centerIn: parent
                width: root.patternSize
                height: root.patternSize
                opacity: patternContainer.height / Math.max(1, root.patternSize)
                scale: 0.9 + 0.1 * opacity

                onPatternFinished: code => {
                    if (code === root.patternCode) {
                        root.lock.lock.unlock();
                        return;
                    }

                    patternGrid.triggerError();
                    root.lock.pam.rejectPattern();
                }
            }
        }

        RowLayout {
            id: inputRow

            Layout.fillWidth: true
            Layout.leftMargin: root.patternMode ? Tokens.padding.medium : 0
            Layout.rightMargin: root.patternMode ? Tokens.padding.medium : 0
            Layout.bottomMargin: root.patternMode ? Tokens.padding.small : 0
            spacing: Tokens.spacing.medium

            Item {
                id: iconWrapper

                Layout.fillHeight: true
                implicitWidth: height

                AnimLoader {
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: sourceComponent === iconComp ? 1 : 0
                    sourceComp: root.lock.pam.passwd.active || root.lock.pam.howdy.active ? loadingComp : iconComp
                }

                Component {
                    id: iconComp

                    MaterialIcon {
                        animate: true
                        text: {
                            if (inputField.showPassword)
                                return "visibility";
                            if (root.lock.pam.fprint.tries >= GlobalConfig.lock.maxFprintTries) {
                                if (root.lock.pam.howdy.canAttempt)
                                    return "face";
                                return "fingerprint_off";
                            }
                            if (root.lock.pam.fprint.active)
                                return "fingerprint";
                            if (root.lock.pam.howdy.canAttempt)
                                return "face";
                            return "lock";
                        }
                        color: !root.lock.pam.howdy.canAttempt && root.lock.pam.fprint.tries >= GlobalConfig.lock.maxFprintTries ? Colours.palette.m3error : Colours.palette.m3onSurfaceVariant
                        fontStyle: Tokens.font.icon.builders.medium.scale(root.centerScale).build()
                        fill: text === "face" || text === "visibility"

                        StateLayer {
                            anchors.fill: undefined
                            anchors.centerIn: parent
                            implicitWidth: {
                                const w = parent.implicitHeight + Tokens.padding.small * 2;
                                return w + (w % 2);
                            }
                            implicitHeight: implicitWidth
                            radius: Tokens.rounding.full

                            onClicked: {
                                parent.animate = false;
                                inputField.showPassword = !inputField.showPassword;
                                parent.animate = true;
                            }
                        }
                    }
                }

                Component {
                    id: loadingComp

                    LoadingIndicator {
                        implicitSize: iconWrapper.height - Tokens.padding.small * 2
                    }
                }
            }

            InputField {
                id: inputField

                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: !root.patternMode

                centerScale: root.centerScale
                pam: root.lock.pam
            }

            Item {
                Layout.fillWidth: true
                visible: root.patternMode
            }

            IconButton {
                id: patternToggle

                visible: root.patternAvailable
                type: IconButton.Text
                icon: root.patternMode ? "keyboard" : "grid_view"
                checked: root.patternMode
                isToggle: true
                isRound: true
                font: Tokens.font.icon.builders.medium.scale(root.centerScale).build()
                onClicked: {
                    root.patternMode = !root.patternMode;
                    if (!root.patternMode)
                        patternGrid.clearPattern();
                }
            }

            Item {
                id: enterButton

                visible: !root.patternMode
                implicitWidth: implicitHeight
                implicitHeight: {
                    const h = enterIcon.implicitHeight + Tokens.padding.extraSmall * 2;
                    return h % 2 === 0 ? h : h + 1;
                }

                MaterialShape {
                    anchors.fill: parent

                    color: root.lock.pam.buffer ? Colours.palette.m3primary : Colours.layer(Colours.palette.m3surfaceContainerHigh, 2)
                    shape: root.lock.pam.buffer ? MaterialShape.Arrow : MaterialShape.Circle
                    scale: !root.lock.pam.buffer ? 1 : mouse.pressed ? 0.6 : mouse.containsMouse ? 0.8 : 0.7
                    rotation: 90

                    Behavior on scale {
                        Anim {
                            type: Anim.FastSpatial
                        }
                    }

                    Behavior on color {
                        CAnim {}
                    }

                    MouseArea {
                        id: mouse

                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: root.lock.pam.buffer ? Qt.PointingHandCursor : Qt.ArrowCursor
                        onClicked: root.lock.pam.buffer && root.lock.pam.passwd.start()
                    }
                }

                MaterialIcon {
                    id: enterIcon

                    anchors.centerIn: parent
                    text: "arrow_forward"
                    color: Colours.palette.m3onSurfaceVariant
                    fontStyle: Tokens.font.icon.builders.medium.scale(root.centerScale * 1.2).build()
                    opacity: root.lock.pam.buffer ? 0 : 1

                    Behavior on opacity {
                        Anim {
                            type: Anim.DefaultEffects
                        }
                    }
                }
            }
        }
    }
}
