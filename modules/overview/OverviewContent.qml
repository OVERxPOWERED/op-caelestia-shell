pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Caelestia.Config
import qs.components
import qs.services
import "./components"

Item {
    id: root

    required property ShellScreen screen
    property real maxAvailableWidth: 1280
    property real maxAvailableHeight: 680

    readonly property HyprlandMonitor monitor: Hypr.monitorFor(screen)
    readonly property bool isSearching: OverviewState.searchQuery.trim().length > 0
    readonly property bool showingAllWindows: isSearching || OverviewState.activeTab === 2
    readonly property bool canExpand: OverviewState.openMode !== 1
    readonly property bool canCollapse: OverviewState.openMode !== 2
    readonly property bool isExpanded: showingAllWindows || (canExpand && (OverviewState.expanded || OverviewState.openMode === 2))
    readonly property bool isVerticalExpand: OverviewState.isVerticalExpand

    readonly property real targetWidth: {
        if (root.showingAllWindows)
            return Math.min(root.maxAvailableWidth, 1080);
        const contentW = root.isExpanded
            ? (root.isVerticalExpand ? rail.preferredVerticalExpandedWidth : Math.max(720, rail.preferredExpandedWidth))
            : rail.compactWidth;
        return Math.min(root.maxAvailableWidth, contentW);
    }

    readonly property real targetHeight: {
        const shelfH = specialShelf.visible ? (specialShelf.implicitHeight + Tokens.spacing.small) : 0;
        const bodyH = root.showingAllWindows
            ? Math.min(root.maxAvailableHeight - 80, 460)
            : (root.isExpanded
                ? (root.isVerticalExpand ? rail.preferredVerticalExpandedHeight : rail.preferredExpandedHeight)
                : rail.preferredVerticalHeight);
        return Math.min(root.maxAvailableHeight, header.implicitHeight + shelfH + bodyH + Tokens.spacing.small * 2);
    }

    signal closeRequested

    implicitWidth: targetWidth
    implicitHeight: targetHeight
    focus: true

    Keys.onPressed: event => {
        if (event.key === Qt.Key_Escape) {
            event.accepted = true;
            if (OverviewState.searchQuery.length > 0) {
                OverviewState.searchQuery = "";
            } else {
                root.closeRequested();
            }
            return;
        }

        if (event.key === Qt.Key_Tab) {
            event.accepted = true;
            if (!root.showingAllWindows) {
                if (!OverviewState.expanded && root.canExpand)
                    OverviewState.expanded = true;
                else if (OverviewState.expanded && root.canCollapse)
                    OverviewState.expanded = false;
            }
            return;
        }

        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            event.accepted = true;
            if (root.showingAllWindows) {
                const matches = OverviewState.getAllToplevels(OverviewState.searchQuery);
                if (matches.length > 0) {
                    const idx = Math.max(0, Math.min(matches.length - 1, OverviewState.selectedWindowIndex));
                    OverviewState.focusWindow(matches[idx], () => root.closeRequested());
                }
            } else {
                root.closeRequested();
            }
            return;
        }

        if (event.key === Qt.Key_Right && !OverviewState.expanded && !root.showingAllWindows && root.canExpand) {
            event.accepted = true;
            OverviewState.expanded = true;
            return;
        }

        if (event.key === Qt.Key_Left && OverviewState.expanded && !root.showingAllWindows && root.canCollapse) {
            event.accepted = true;
            OverviewState.expanded = false;
            return;
        }

        if (event.key === Qt.Key_Up && (!root.isExpanded || (root.isVerticalExpand && !root.showingAllWindows))) {
            event.accepted = true;
            const workspaces = OverviewState.getNormalWorkspaces(root.monitor);
            if (workspaces.length > 0) {
                const curIdx = workspaces.findIndex(w => w.id === Hypr.focusedWorkspace?.id);
                if (curIdx > 0)
                    OverviewState.focusWorkspace(workspaces[curIdx - 1].id);
            }
            return;
        }

        if (event.key === Qt.Key_Down && (!root.isExpanded || (root.isVerticalExpand && !root.showingAllWindows))) {
            event.accepted = true;
            const workspaces = OverviewState.getNormalWorkspaces(root.monitor);
            if (workspaces.length > 0) {
                const curIdx = workspaces.findIndex(w => w.id === Hypr.focusedWorkspace?.id);
                if (curIdx >= 0 && curIdx < workspaces.length - 1)
                    OverviewState.focusWorkspace(workspaces[curIdx + 1].id);
            }
            return;
        }

        if (event.key === Qt.Key_Left && root.showingAllWindows) {
            event.accepted = true;
            OverviewState.selectedWindowIndex = Math.max(0, OverviewState.selectedWindowIndex - 1);
            return;
        }

        if (event.key === Qt.Key_Right && root.showingAllWindows) {
            event.accepted = true;
            const count = OverviewState.getAllToplevels(OverviewState.searchQuery).length;
            if (count > 0)
                OverviewState.selectedWindowIndex = Math.min(count - 1, OverviewState.selectedWindowIndex + 1);
            return;
        }

        if (event.key === Qt.Key_Backspace && OverviewState.searchQuery.length > 0) {
            event.accepted = true;
            OverviewState.searchQuery = OverviewState.searchQuery.slice(0, -1);
            OverviewState.selectedWindowIndex = 0;
            return;
        }

        const cleanMods = Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier;
        if ((event.modifiers & cleanMods) === 0 && event.text && event.text.length > 0 && event.text >= " ") {
            event.accepted = true;
            OverviewState.searchQuery += event.text;
            OverviewState.selectedWindowIndex = 0;
            header.focusSearch();
        }
    }

    Behavior on implicitWidth {
        Anim {}
    }

    Behavior on implicitHeight {
        Anim {}
    }

    // Strict horizontal drag-to-expand / drag-to-collapse across the drawer (never triggers on vertical scroll)
    MouseArea {
        property point pressGlobalPos
        property bool handledDrag
        property bool lockedOut

        anchors.fill: parent
        z: 0
        acceptedButtons: Qt.LeftButton
        propagateComposedEvents: true

        onPressed: mouse => {
            pressGlobalPos = mapToItem(null, mouse.x, mouse.y);
            handledDrag = false;
            lockedOut = false;
            mouse.accepted = false;
        }

        onPositionChanged: mouse => {
            if (!pressed || OverviewState.isDragging || root.showingAllWindows || lockedOut || handledDrag)
                return;
            const g = mapToItem(null, mouse.x, mouse.y);
            const dx = g.x - pressGlobalPos.x;
            const dy = g.y - pressGlobalPos.y;
            if (Math.abs(dy) > 20 && Math.abs(dy) >= Math.abs(dx)) {
                lockedOut = true;
                return;
            }
            if (Math.abs(dx) > 40 && Math.abs(dx) > Math.abs(dy) * 1.8) {
                handledDrag = true;
                if (dx > 0 && !OverviewState.expanded && root.canExpand)
                    OverviewState.expanded = true;
                else if (dx < 0 && OverviewState.expanded && root.canCollapse)
                    OverviewState.expanded = false;
                else if (dx < 0 && !OverviewState.expanded)
                    root.closeRequested();
            }
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: Tokens.spacing.small

        Header {
            id: header

            Layout.fillWidth: true
            expanded: root.isExpanded
            onCloseRequested: root.closeRequested()
            onFocusStageRequested: root.forceActiveFocus()
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: root.showingAllWindows

            WorkspaceRail {
                id: rail

                anchors.fill: parent
                monitor: root.monitor
                expanded: root.isExpanded
                visible: !root.showingAllWindows
                opacity: visible ? 1.0 : 0.0
                onCloseRequested: root.closeRequested()

                Behavior on opacity { Anim {} }
            }

            Loader {
                id: allWindowsLoader

                anchors.fill: parent
                active: root.showingAllWindows
                visible: root.showingAllWindows
                opacity: visible ? 1.0 : 0.0

                Behavior on opacity { Anim {} }

                sourceComponent: AllWindowsGrid {
                    monitor: root.monitor
                    onCloseRequested: root.closeRequested()
                }
            }
        }

        SpecialShelf {
            id: specialShelf

            Layout.fillWidth: true
            monitor: root.monitor
            compact: !root.isExpanded
            onCloseRequested: root.closeRequested()
        }
    }
}
