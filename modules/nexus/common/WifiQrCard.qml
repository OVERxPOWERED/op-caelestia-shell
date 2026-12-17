pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Caelestia
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

// Renders a scannable Wi-Fi QR code (ZXing WIFI: format) onto a crisp Canvas
// using qrencode with the payload passed via environment variable (never argv).
ConnectedRect {
    id: root

    property string ssid: ""
    property string password: ""
    property string securityType: "WPA" // "WPA" | "WEP" | "nopass"
    property bool hidden: false
    property bool loading: false
    property bool active: true
    property int qrSize: 200

    property var matrixRows: []
    property bool encoding: false
    property string encodeError: ""
    readonly property bool hasQrencode: !!CUtils.findExecutable("qrencode")
    readonly property string payload: {
        if (!root.ssid)
            return "";
        const esc = s => (s || "").replace(/([\\;,:"])/g, "\\$1");
        const t = root.securityType || "WPA";
        const parts = [`T:${t}`, `S:${esc(root.ssid)}`];
        if (t !== "nopass")
            parts.push(`P:${esc(root.password)}`);
        if (root.hidden)
            parts.push("H:true");
        return `WIFI:${parts.join(";")};;`;
    }

    function regenerate(): void {
        if (!root.active || root.loading || !root.payload) {
            root.matrixRows = [];
            qrCanvas.requestPaint();
            return;
        }
        if (!root.hasQrencode) {
            root.encodeError = Tr.tr("Install 'qrencode' to generate Wi-Fi QR codes");
            root.matrixRows = [];
            qrCanvas.requestPaint();
            return;
        }
        root.encodeError = "";
        root.encoding = true;
        qrProc.running = false;
        qrProc.environment = {
            WIFI_QR_PAYLOAD: root.payload,
            LC_ALL: "C"
        };
        qrProc.running = true;
    }

    onPayloadChanged: regenerate()
    onActiveChanged: regenerate()
    onLoadingChanged: regenerate()

    Layout.fillWidth: true
    first: true
    last: true
    implicitHeight: cardLayout.implicitHeight + Tokens.padding.large * 2

    Component.onCompleted: regenerate()

    Process {
        id: qrProc

        command: ["sh", "-c", "printf '%s' \"$WIFI_QR_PAYLOAD\" | qrencode -t ASCII -m 0 -l M"]

        stdout: StdioCollector {
            id: qrOut

            onStreamFinished: {
                const lines = text.split("\n").filter(l => l.length > 0);
                if (lines.length === 0)
                    return;
                const rows = [];
                for (const line of lines) {
                    const row = [];
                    for (let i = 0; i + 1 < line.length; i += 2)
                        row.push(line[i] === "#");
                    if (row.length > 0)
                        rows.push(row);
                }
                root.matrixRows = rows;
                root.encoding = false;
                qrCanvas.requestPaint();
            }
        }

        stderr: StdioCollector {
            id: qrErr
        }

        onExited: code => { // qmllint disable signal-handler-parameters
            if (code !== 0) {
                Qt.callLater(() => {
                    root.encoding = false;
                    root.encodeError = qrErr.text.trim() || Tr.tr("Failed to generate QR code");
                    root.matrixRows = [];
                    qrCanvas.requestPaint();
                });
            }
        }
    }

    ColumnLayout {
        id: cardLayout

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.margins: Tokens.padding.largeIncreased
        spacing: Tokens.spacing.medium

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.medium

            MaterialIcon {
                text: "qr_code_2"
                color: Colours.palette.m3primary
                fontStyle: Tokens.font.icon.medium
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                StyledText {
                    Layout.fillWidth: true
                    text: Tr.tr("Scan to connect")
                    font: Tokens.font.body.medium
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    text: root.securityType === "nopass"
                        ? Tr.tr("%1 • Open").arg(root.ssid)
                        : Tr.tr("%1 • %2").arg(root.ssid).arg(root.securityType)
                    color: Colours.palette.m3outline
                    font: Tokens.font.label.small
                    elide: Text.ElideRight
                }
            }
        }

        // High-contrast white quiet-zone container so phone cameras scan reliably in dark mode
        Rectangle {
            Layout.alignment: Qt.AlignHCenter
            implicitWidth: root.qrSize + Tokens.padding.large * 2
            implicitHeight: root.qrSize + Tokens.padding.large * 2
            radius: Tokens.rounding.large
            color: "#ffffff"
            visible: root.matrixRows.length > 0 && !root.loading && !root.encoding && root.encodeError.length === 0

            Canvas {
                id: qrCanvas

                anchors.centerIn: parent
                width: root.qrSize
                height: root.qrSize

                onVisibleChanged: {
                    if (visible && root.matrixRows.length > 0)
                        requestPaint();
                }

                onPaint: {
                    const ctx = getContext("2d");
                    ctx.clearRect(0, 0, width, height);
                    const rows = root.matrixRows;
                    if (!rows || rows.length === 0)
                        return;

                    const n = rows.length;
                    const cell = Math.floor(Math.min(width, height) / n);
                    const total = cell * n;
                    const offsetX = Math.floor((width - total) / 2);
                    const offsetY = Math.floor((height - total) / 2);

                    ctx.fillStyle = "#ffffff";
                    ctx.fillRect(0, 0, width, height);
                    ctx.fillStyle = "#000000";

                    for (let r = 0; r < n; r++) {
                        const row = rows[r];
                        for (let c = 0; c < row.length; c++) {
                            if (row[c])
                                ctx.fillRect(offsetX + c * cell, offsetY + r * cell, cell, cell);
                        }
                    }
                }
            }
        }

        Item {
            Layout.alignment: Qt.AlignHCenter
            visible: root.loading || root.encoding
            implicitWidth: qrLoader.implicitWidth
            implicitHeight: 64

            LoadingIndicator {
                id: qrLoader

                anchors.centerIn: parent
                implicitSize: 28
            }
        }

        StyledText {
            Layout.fillWidth: true
            visible: root.encodeError.length > 0
            text: root.encodeError
            color: Colours.palette.m3error
            font: Tokens.font.body.small
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
        }

        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            visible: root.matrixRows.length > 0 && !root.loading && !root.encoding
            spacing: Tokens.spacing.small

            IconTextButton {
                visible: root.securityType !== "nopass" && root.password.length > 0
                type: TextButton.Tonal
                isRound: true
                icon: "key"
                text: Tr.tr("Copy password")
                onClicked: {
                    Quickshell.execDetached(["wl-copy", "--", root.password]);
                    Toaster.toast(Tr.tr("Password copied"), root.ssid, "content_copy", Toast.Success);
                }
            }

            IconTextButton {
                type: TextButton.Tonal
                isRound: true
                icon: "content_copy"
                text: Tr.tr("Copy QR text")
                onClicked: {
                    Quickshell.execDetached(["wl-copy", "--", root.payload]);
                    Toaster.toast(Tr.tr("Wi-Fi QR text copied"), root.ssid, "qr_code_2", Toast.Success);
                }
            }
        }
    }
}
