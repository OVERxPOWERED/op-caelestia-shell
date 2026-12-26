pragma Singleton

import QtQuick
import Quickshell
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.services
import qs.modules.nexus

Singleton {
    id: root

    property var currentWindow: null
    property int pendingPageIdx: -1
    // A SearchIndex entry to open, e.g. from the launcher
    property var pendingEntry: null

    function create(parent: Item, props: var): void {
        if (root.currentWindow) {
            if (root.pendingEntry) {
                const open = Hypr.toplevels.values.find(t => t.title === root.currentWindow.title);
                openPending(root.currentWindow.nexusItem.nState);
                if (open)
                    Hypr.dispatch(Hypr.usingLua ? `hl.dsp.focus({ window = "address:0x${open.address}" })` : `focuswindow address:0x${open.address}`);
                return;
            }
            if (root.pendingPageIdx >= 0) {
                root.currentWindow.nexusItem.nState.currentPageIdx = root.pendingPageIdx;
                root.pendingPageIdx = -1;
                return;
            }
            root.currentWindow.destroy();
            root.currentWindow = null;
            return;
        }
        root.currentWindow = nexusComp.createObject(parent ?? dummy, props);
    }

    function openPending(state: NexusState): void {
        const e = root.pendingEntry;
        root.pendingEntry = null;
        state.openSearchResult(e.page, e.sub, e.label, e.kind === "row");
    }

    QtObject {
        id: dummy
    }

    Component {
        id: nexusComp

        FloatingWindow {
            id: win

            readonly property alias nexusItem: nexus

            color: Colours.tPalette.m3surface
            surfaceFormat.opaque: false

            Component.onDestruction: {
                if (root.currentWindow === win)
                    root.currentWindow = null;
            }

            onVisibleChanged: {
                if (!visible)
                    destroy();
            }

            implicitWidth: nexus.implicitWidth
            implicitHeight: nexus.implicitHeight

            minimumSize.width: contentItem.Tokens.sizes.nexus.minWidth
            minimumSize.height: contentItem.Tokens.sizes.nexus.minHeight

            contentItem.Config.screen: screen.name
            contentItem.Tokens.screen: screen.name

            title: Tr.tr("Nexus — %1").arg(PageRegistry.pages[nexus.nState.currentPageIdx].label)

            // The size follows the screen, but the compositor only reads the implicit size when the
            // window is created. When the screen changes (e.g. a new display scale), resize and
            // re-centre the window ourselves.
            Connections {
                function onImplicitWidthChanged(): void {
                    resizeTimer.restart();
                }

                function onImplicitHeightChanged(): void {
                    resizeTimer.restart();
                }

                target: nexus
            }

            Timer {
                id: resizeTimer

                interval: 150
                onTriggered: {
                    // Hyprland has to be told which window; match this one by its title
                    const toplevel = Hypr.toplevels.values.find(t => t.title === win.title);
                    if (!toplevel)
                        return;
                    const addr = toplevel.address.startsWith("0x") ? toplevel.address : `0x${toplevel.address}`;
                    const w = Math.round(nexus.implicitWidth);
                    const h = Math.round(nexus.implicitHeight);
                    if (Hypr.usingLua) {
                        Hypr.dispatch(`hl.dsp.window.resize({ x = ${w}, y = ${h}, exact = true, window = "address:${addr}" })`);
                        Hypr.dispatch(`hl.dsp.window.center({ window = "address:${addr}" })`);
                    } else {
                        Hypr.dispatch(`resizewindowpixel exact ${w} ${h},address:${addr}`);
                        Hypr.dispatch(`centerwindow`);
                    }
                }
            }

            Nexus {
                id: nexus

                anchors.fill: parent
                nState.screen: win.screen
                nState.isWindow: true
                onClose: win.destroy()

                Component.onCompleted: {
                    if (root.pendingPageIdx >= 0) {
                        nState.currentPageIdx = root.pendingPageIdx;
                        root.pendingPageIdx = -1;
                    }
                    if (root.pendingEntry)
                        root.openPending(nState);
                }
            }

            Behavior on color {
                CAnim {}
            }
        }
    }
}
