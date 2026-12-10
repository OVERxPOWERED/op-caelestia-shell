import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.effects
import qs.services
import qs.utils
import "center"

Item {
    id: root

    required property var lock
    property Item blurSource: null
    property real revealProgress: 0
    property bool editorMode: false
    property string selectedWidgetId: ""

    signal editorWidgetSelected(string widgetId)
    signal editorDragStarted(string widgetId)
    signal editorResizeStarted(string widgetId)
    signal editorGestureEnded(string widgetId)
    signal editorWidgetMoved(string widgetId, real px, real py, real w, real h)
    signal editorWidgetResized(string widgetId, real newScale)
    signal editorWidgetHideRequested(string widgetId)

    function slotGeometry(widgetId: string): var {
        const map = {
            hero: heroSlot,
            center: centerSlot,
            weather: weatherSlot,
            resources: resourcesSlot,
            media: mediaSlot,
            fetch: fetchSlot,
            notifs: notifsSlot
        };
        const slot = map[widgetId];
        if (!slot)
            return null;
        return { x: slot.x, y: slot.y, w: slot.width, h: slot.height };
    }

    readonly property string designStyle: Config.lock.designStyle || "hud"
    readonly property bool isEditorial: designStyle === "editorial"
    readonly property bool isHud: designStyle === "hud"
    readonly property bool isHero: designStyle === "hero"

    readonly property int edgePad: Math.max(Tokens.padding.extraLarge * 2, Math.round(Math.min(width, height) * 0.045))
    readonly property int cardWidth: Math.round(Math.min(380, Math.max(280, width * 0.21)))
    readonly property bool fetchBehindCenter: Config.lock.showFetch && Config.lock.showGif && Config.lock.fetchPlacement === "center"
    readonly property bool fetchIndependent: Config.lock.showFetch && !fetchBehindCenter
    property bool layoutReady: false

    function clampScale(s: real, minS: real, maxS: real): real {
        if (!isFinite(s) || s <= 0)
            return 1.0;
        return Math.max(minS, Math.min(maxS, s));
    }

    function customX(nx: real, w: real): real {
        return edgePad + Math.max(0, Math.min(1, nx)) * Math.max(0, width - edgePad * 2 - w);
    }

    function customY(ny: real, h: real): real {
        return edgePad + Math.max(0, Math.min(1, ny)) * Math.max(0, height - edgePad * 2 - h);
    }

    readonly property real heroScale: clampScale(Config.lock.heroLayout.scale, 0.75, 1.35)
    readonly property real centerLayoutScale: clampScale(Config.lock.centerLayout.scale, 0.75, 1.35)
    readonly property real weatherScale: clampScale(Config.lock.weatherLayout.scale, 0.75, 1.45)
    readonly property real resourcesScale: clampScale(Config.lock.resourcesLayout.scale, 0.75, 1.45)
    readonly property real mediaScale: clampScale(Config.lock.mediaLayout.scale, 0.75, 1.45)
    readonly property real fetchScale: clampScale(Config.lock.fetchLayout.scale, 0.75, 1.45)
    readonly property real notifsScale: clampScale(Config.lock.notifsLayout.scale, 0.75, 1.45)

    function baseX(pos: string, w: real): real {
        if (pos.endsWith("-left") || pos === "left")
            return edgePad;
        if (pos.endsWith("-right") || pos === "right")
            return width - w - edgePad;
        return (width - w) / 2;
    }

    function baseY(pos: string, h: real): real {
        if (pos.startsWith("top-"))
            return edgePad;
        if (pos.startsWith("bottom-"))
            return height - h - edgePad;
        return (height - h) / 2;
    }

    readonly property var slotPositions: {
        const w = root.width;
        const h = root.height;
        const pad = root.edgePad;
        const gap = Tokens.spacing.medium;
        const maxStackH = Math.max(120, h - pad * 2);

        const entries = [
            { id: "hero", pos: "top-left", visible: heroSlot.visible, w: heroSlot.width, h: heroSlot.height, layout: Config.lock.heroLayout },
            { id: "center", pos: centerSlot.position || "center", visible: centerSlot.visible, w: centerSlot.width, h: centerSlot.height, layout: Config.lock.centerLayout },
            { id: "weather", pos: weatherSlot.position || "top-left", visible: weatherSlot.visible, w: weatherSlot.width, h: weatherSlot.height, layout: Config.lock.weatherLayout },
            { id: "resources", pos: resourcesSlot.position || "top-right", visible: resourcesSlot.visible, w: resourcesSlot.width, h: resourcesSlot.height, layout: Config.lock.resourcesLayout },
            { id: "media", pos: mediaSlot.position || "bottom-left", visible: mediaSlot.visible, w: mediaSlot.width, h: mediaSlot.height, layout: Config.lock.mediaLayout },
            { id: "fetch", pos: fetchSlot.position || "center-left", visible: fetchSlot.visible, w: fetchSlot.width, h: fetchSlot.height, layout: Config.lock.fetchLayout },
            { id: "notifs", pos: notifsSlot.position || "bottom-right", visible: notifsSlot.visible, w: notifsSlot.width, h: notifsSlot.height, layout: Config.lock.notifsLayout }
        ];

        const out = {};
        const groups = {};
        for (const entry of entries) {
            if (!entry.visible)
                continue;
            if (entry.layout && entry.layout.x >= 0 && entry.layout.y >= 0) {
                out[entry.id] = {
                    x: root.customX(entry.layout.x, entry.w),
                    y: root.customY(entry.layout.y, entry.h)
                };
                continue;
            }
            if (!groups[entry.pos])
                groups[entry.pos] = [];
            groups[entry.pos].push(entry);
        }

        for (const pos of Object.keys(groups)) {
            const list = groups[pos];
            const cols = [];
            let cur = { items: [], totalH: 0, maxW: 0 };

            for (const item of list) {
                const addH = cur.items.length > 0 ? item.h + gap : item.h;
                if (cur.items.length > 0 && cur.totalH + addH > maxStackH) {
                    cols.push(cur);
                    cur = { items: [], totalH: 0, maxW: 0 };
                }
                cur.totalH += (cur.items.length > 0 ? gap : 0) + item.h;
                cur.maxW = Math.max(cur.maxW, item.w);
                cur.items.push(item);
            }
            if (cur.items.length > 0)
                cols.push(cur);

            const isLeft = pos.endsWith("-left") || pos === "left";
            const isRight = pos.endsWith("-right") || pos === "right";
            const isTop = pos.startsWith("top-");
            const isBottom = pos.startsWith("bottom-");

            let cursorX = pad;
            if (isRight) {
                cursorX = w - pad;
            } else if (!isLeft) {
                let allColsW = 0;
                for (let c = 0; c < cols.length; c++)
                    allColsW += cols[c].maxW + (c > 0 ? gap : 0);
                cursorX = (w - allColsW) / 2;
            }

            for (let c = 0; c < cols.length; c++) {
                const col = cols[c];
                let colStartY = pad;
                if (isBottom)
                    colStartY = Math.max(pad, h - pad - col.totalH);
                else if (!isTop)
                    colStartY = Math.max(pad, (h - col.totalH) / 2);

                let yPos = colStartY;
                for (const item of col.items) {
                    let xPos;
                    if (isLeft)
                        xPos = cursorX;
                    else if (isRight)
                        xPos = cursorX - item.w;
                    else
                        xPos = cursorX + (col.maxW - item.w) / 2;

                    out[item.id] = { x: xPos, y: yPos };
                    yPos += item.h + gap;
                }

                if (isRight)
                    cursorX -= (col.maxW + gap);
                else
                    cursorX += (col.maxW + gap);
            }
        }
        return out;
    }

    // Subtle inward offset when revealProgress = 0 so cards gently drift into place
    function enterOffsetX(itemX: real, itemW: real): real {
        return ((width / 2) - (itemX + itemW / 2)) * (1 - revealProgress) * 0.07;
    }

    function enterOffsetY(itemY: real, itemH: real): real {
        return ((height / 2) - (itemY + itemH / 2)) * (1 - revealProgress) * 0.07;
    }

    onWidthChanged: if (width > 0 && height > 0 && !layoutReady) layoutReady = true
    onHeightChanged: if (width > 0 && height > 0 && !layoutReady) layoutReady = true

    // Soft vignette for contrast in borderless / hero layouts
    Rectangle {
        anchors.fill: parent
        visible: root.isEditorial || root.isHero
        opacity: root.revealProgress * 0.35
        gradient: Gradient {
            GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.55) }
            GradientStop { position: 0.5; color: Qt.rgba(0, 0, 0, 0.15) }
            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.55) }
        }
    }

    // Hero top-left clock + date + inline weather
    LockSlot {
        id: heroSlot

        slotId: "hero"
        slotLabel: qsTr("Hero header")
        widgetScale: root.heroScale
        minScale: 0.75
        maxScale: 1.35
        canHide: false
        position: "top-left"
        visible: root.isHero && (Config.lock.showClock || Config.lock.showWeather)
        width: heroHeader.width
        height: heroHeader.height

        ColumnLayout {
            id: heroHeader

            spacing: Tokens.spacing.small

            Clock {
                visible: Config.lock.showClock
                centerScale: Math.min(1, (root.lock.screen?.height ?? 1440) / 1440) * 1.05 * root.heroScale
                centerWidth: Math.round(Tokens.sizes.lock.centerWidth * centerScale)
            }

            StyledText {
                visible: Config.lock.showClock
                text: Time.format("dddd • d MMMM").toUpperCase()
                color: Colours.palette.m3onSurface
                font: Tokens.font.title.builders.medium.scale(root.heroScale).weight(Font.DemiBold).build()
            }

            RowLayout {
                visible: Config.lock.showWeather
                Layout.topMargin: Tokens.spacing.small
                spacing: Tokens.spacing.small

                MaterialIcon {
                    text: Weather.icon
                    color: Colours.palette.m3secondary
                    fontStyle: Tokens.font.icon.builders.large.scale(root.heroScale).build()
                }

                StyledText {
                    text: `${Weather.temp}  •  ${Weather.description}`
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.title.builders.small.scale(root.heroScale).build()
                }
            }
        }
    }

    LockSlot {
        id: weatherSlot

        slotId: "weather"
        slotLabel: qsTr("Weather")
        widgetScale: root.weatherScale
        position: Config.lock.weatherPosition
        visible: !root.isHero && Config.lock.showWeather
        width: weatherCard.width
        height: weatherCard.height

        WeatherInfo {
            id: weatherCard

            width: Math.round(root.cardWidth * root.weatherScale)
            rootHeight: root.height
            blurSource: root.blurSource
            absX: weatherSlot.x
            absY: weatherSlot.y
            compact: root.isEditorial || root.isHud
            borderless: root.isEditorial
        }
    }

    LockSlot {
        id: fetchSlot

        slotId: "fetch"
        slotLabel: Config.lock.showGif ? qsTr("GIF") : qsTr("Fetch")
        widgetScale: root.fetchScale
        position: Config.lock.fetchPosition
        visible: root.fetchIndependent
        width: fetchCard.width
        height: fetchCard.height

        Fetch {
            id: fetchCard

            width: Math.round(root.cardWidth * root.fetchScale)
            height: Config.lock.showGif
                ? Math.round(Math.min(280, Math.max(180, root.height * 0.24)) * root.fetchScale)
                : implicitHeight
            rootHeight: root.height
            blurSource: root.blurSource
            absX: fetchSlot.x
            absY: fetchSlot.y
            borderless: root.isEditorial
        }
    }

    LockSlot {
        id: mediaSlot

        slotId: "media"
        slotLabel: qsTr("Media")
        widgetScale: root.mediaScale
        position: Config.lock.mediaPosition
        visible: Config.lock.showMedia
        width: mediaCard.width
        height: mediaCard.height

        Media {
            id: mediaCard

            width: Math.round(root.cardWidth * root.mediaScale)
            lock: root.lock
            blurSource: root.blurSource
            absX: mediaSlot.x
            absY: mediaSlot.y
            borderless: root.isEditorial
            compactLayout: root.isEditorial || root.isHud || root.isHero
        }
    }

    LockSlot {
        id: centerSlot

        slotId: "center"
        slotLabel: qsTr("Center")
        widgetScale: root.centerLayoutScale
        minScale: 0.75
        maxScale: 1.35
        canHide: false
        position: Config.lock.centerPosition
        baseScale: 0.96
        width: centerGifCard.visible ? centerGifCard.width : centerCard.width
        height: centerGifCard.visible ? centerGifCard.height : centerCard.height

        StyledClippingRect {
            id: centerGifCard

            visible: root.fetchBehindCenter
            anchors.centerIn: parent
            width: centerCard.width + Tokens.padding.extraLarge * 2
            height: Math.min(root.height - root.edgePad * 2, centerCard.height + Tokens.padding.extraLarge * 4)
            radius: Tokens.rounding.extraLarge
            color: Colours.tPalette.m3surfaceContainer
            antialiasing: true

            AnimatedImage {
                anchors.fill: parent
                source: centerGifCard.visible ? Paths.absolutePath(Config.paths.lockGif) : ""
                playing: centerGifCard.visible && root.visible
                speed: 1
                asynchronous: true
                fillMode: AnimatedImage.PreserveAspectCrop
            }

            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.46) }
                    GradientStop { position: 0.45; color: Qt.rgba(0, 0, 0, 0.18) }
                    GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.56) }
                }
            }

            GlassRim {
                z: 10
                radius: centerGifCard.radius
            }
        }

        Center {
            id: centerCard

            anchors.centerIn: parent
            lock: root.lock
            blurSource: centerGifCard.visible ? centerGifCard : root.blurSource
            absX: centerGifCard.visible ? x : (centerSlot.x + x)
            absY: centerGifCard.visible ? y : (centerSlot.y + y)
            layoutScale: root.centerLayoutScale
            interactive: !root.editorMode
            hideClockOverride: root.isHero
        }
    }

    LockSlot {
        id: resourcesSlot

        slotId: "resources"
        slotLabel: qsTr("Resources")
        widgetScale: root.resourcesScale
        position: Config.lock.resourcesPosition
        visible: Config.lock.showResources
        width: resourcesCard.width
        height: resourcesCard.height

        Resources {
            id: resourcesCard

            width: Math.round(root.cardWidth * root.resourcesScale)
            blurSource: root.blurSource
            absX: resourcesSlot.x
            absY: resourcesSlot.y
            borderless: root.isEditorial
        }
    }

    LockSlot {
        id: notifsSlot

        slotId: "notifs"
        slotLabel: qsTr("Notifications")
        widgetScale: root.notifsScale
        position: Config.lock.notifsPosition
        visible: Config.lock.showNotifs
        width: notifsCard.width
        height: notifsCard.height

        StyledRect {
            id: notifsCard

            readonly property int baseH: root.isHud
                ? Math.round(Math.min(340, Math.max(220, root.height * 0.28)))
                : Math.round(Math.min(400, Math.max(240, root.height * 0.32)))

            width: Math.round(root.cardWidth * root.notifsScale)
            height: Math.min(Math.max(160, root.height - root.edgePad * 2), Math.round(baseH * root.notifsScale))
            radius: Tokens.rounding.extraLarge
            color: "transparent"
            antialiasing: true

            GlassBackdrop {
                visible: !root.isEditorial && root.blurSource !== null
                blurSource: root.blurSource
                absX: notifsSlot.x
                absY: notifsSlot.y
                radius: parent.radius
            }

            GlassRim {
                z: 10
                visible: !root.isEditorial
                radius: parent.radius
            }

            NotifDock {
                lock: root.lock
            }
        }
    }

    component LockSlot: Item {
        id: slot

        required property string slotId
        required property string position
        property string slotLabel: ""
        property real widgetScale: 1.0
        property real minScale: 0.75
        property real maxScale: 1.45
        property bool canHide: true
        property real baseScale: 0.96
        readonly property bool isSelected: root.editorMode && root.selectedWidgetId === slotId

        property bool dragging: false
        property bool resizing: false

        x: root.slotPositions[slotId]?.x ?? root.baseX(position, width)
        y: root.slotPositions[slotId]?.y ?? root.baseY(position, height)
        z: (dragging || resizing || isSelected) ? 50 : 1
        opacity: root.revealProgress
        scale: baseScale + (1 - baseScale) * root.revealProgress

        transform: Translate {
            x: root.enterOffsetX(slot.x, slot.width)
            y: root.enterOffsetY(slot.y, slot.height)
        }

        Behavior on x {
            enabled: root.layoutReady && !slot.dragging && !slot.resizing

            Anim {}
        }

        Behavior on y {
            enabled: root.layoutReady && !slot.dragging && !slot.resizing

            Anim {}
        }

        // Visual editor overlay chrome (drag, resize with bounds, hide button)
        Loader {
            active: root.editorMode
            anchors.fill: parent
            z: 90

            sourceComponent: Item {
                id: editorOverlay

                anchors.fill: parent

                HoverHandler {
                    id: hoverArea
                }

                Rectangle {
                    anchors.fill: parent
                    anchors.margins: -3
                    radius: Tokens.rounding.extraLarge
                    color: (slot.dragging || slot.resizing)
                        ? Qt.alpha(Colours.palette.m3primary, 0.10)
                        : (slot.isSelected ? Qt.alpha(Colours.palette.m3primary, 0.06) : "transparent")
                    border.width: slot.isSelected ? 2 : (hoverArea.hovered ? 1.5 : 1)
                    border.color: slot.isSelected
                        ? Colours.palette.m3primary
                        : (hoverArea.hovered ? Qt.alpha(Colours.palette.m3primary, 0.75) : Qt.alpha(Colours.palette.m3outlineVariant, 0.4))
                }

                // Drag surface across the widget
                MouseArea {
                    id: dragArea

                    property real pressGlobalX: 0
                    property real pressGlobalY: 0
                    property real startSlotX: 0
                    property real startSlotY: 0

                    anchors.fill: parent
                    cursorShape: slot.dragging ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    acceptedButtons: Qt.LeftButton

                    onPressed: mouse => {
                        root.editorWidgetSelected(slot.slotId);
                        root.editorDragStarted(slot.slotId);
                        const pt = mapToItem(root, mouse.x, mouse.y);
                        pressGlobalX = pt.x;
                        pressGlobalY = pt.y;
                        startSlotX = slot.x;
                        startSlotY = slot.y;
                        slot.dragging = true;
                    }

                    onPositionChanged: mouse => {
                        if (!pressed)
                            return;
                        const pt = mapToItem(root, mouse.x, mouse.y);
                        const nx = startSlotX + (pt.x - pressGlobalX);
                        const ny = startSlotY + (pt.y - pressGlobalY);
                        root.editorWidgetMoved(slot.slotId, nx, ny, slot.width, slot.height);
                    }

                    onReleased: {
                        slot.dragging = false;
                        root.editorGestureEnded(slot.slotId);
                    }
                    onCanceled: {
                        slot.dragging = false;
                        root.editorGestureEnded(slot.slotId);
                    }
                }

                // Top-left widget label + size badge
                StyledRect {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.margins: -10
                    implicitWidth: badgeRow.implicitWidth + Tokens.padding.small * 2
                    implicitHeight: badgeRow.implicitHeight + 6
                    radius: Tokens.rounding.full
                    color: slot.isSelected ? Colours.palette.m3primary : Colours.palette.m3surfaceContainerHighest
                    visible: slot.isSelected || hoverArea.hovered || slot.dragging || slot.resizing

                    RowLayout {
                        id: badgeRow

                        anchors.centerIn: parent
                        spacing: 6

                        StyledText {
                            text: slot.slotLabel
                            color: slot.isSelected ? Colours.palette.m3onPrimary : Colours.palette.m3onSurface
                            font: Tokens.font.label.small
                        }

                        StyledText {
                            text: `${Math.round(slot.widgetScale * 100)}%`
                            color: slot.isSelected ? Qt.alpha(Colours.palette.m3onPrimary, 0.85) : Colours.palette.m3primary
                            font: Tokens.font.mono.builders.small.build()
                        }
                    }
                }

                // Top-right quick hide button (for toggleable cards)
                StyledRect {
                    z: 5
                    visible: slot.canHide && (slot.isSelected || hoverArea.hovered)
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.margins: -10
                    implicitWidth: 26
                    implicitHeight: 26
                    radius: Tokens.rounding.full
                    color: Colours.palette.m3errorContainer

                    StateLayer {
                        radius: parent.radius
                        color: Colours.palette.m3onErrorContainer
                        onClicked: root.editorWidgetHideRequested(slot.slotId)
                    }

                    MaterialIcon {
                        anchors.centerIn: parent
                        text: "visibility_off"
                        color: Colours.palette.m3onErrorContainer
                        fontStyle: Tokens.font.icon.small
                    }
                }

                // Bottom-right resize handle with min/max clamp
                StyledRect {
                    z: 5
                    visible: slot.isSelected || hoverArea.hovered || slot.resizing
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: -10
                    implicitWidth: 28
                    implicitHeight: 28
                    radius: Tokens.rounding.full
                    color: slot.resizing ? Colours.palette.m3tertiary : Colours.palette.m3primaryContainer
                    border.width: 2
                    border.color: Colours.palette.m3surface

                    MaterialIcon {
                        anchors.centerIn: parent
                        text: "open_in_full"
                        rotation: 90
                        color: slot.resizing ? Colours.palette.m3onTertiary : Colours.palette.m3onPrimaryContainer
                        fontStyle: Tokens.font.icon.small
                    }

                    MouseArea {
                        property real pressGlobalX: 0
                        property real pressGlobalY: 0
                        property real startW: 0
                        property real startScale: 1.0

                        anchors.fill: parent
                        cursorShape: Qt.SizeFDiagCursor

                        onPressed: mouse => {
                            root.editorWidgetSelected(slot.slotId);
                            root.editorResizeStarted(slot.slotId);
                            const pt = mapToItem(root, mouse.x, mouse.y);
                            pressGlobalX = pt.x;
                            pressGlobalY = pt.y;
                            startW = slot.width;
                            startScale = slot.widgetScale;
                            slot.resizing = true;
                        }

                        onPositionChanged: mouse => {
                            if (!pressed)
                                return;
                            const pt = mapToItem(root, mouse.x, mouse.y);
                            const delta = Math.abs(pt.x - pressGlobalX) > Math.abs(pt.y - pressGlobalY)
                                ? (pt.x - pressGlobalX)
                                : (pt.y - pressGlobalY);
                            const rawScale = startScale * Math.max(0.2, (startW + delta) / Math.max(1, startW));
                            const clamped = Math.max(slot.minScale, Math.min(slot.maxScale, rawScale));
                            root.editorWidgetResized(slot.slotId, Math.round(clamped * 100) / 100);
                        }

                        onReleased: {
                            slot.resizing = false;
                            root.editorGestureEnded(slot.slotId);
                        }
                        onCanceled: {
                            slot.resizing = false;
                            root.editorGestureEnded(slot.slotId);
                        }
                    }
                }
            }
        }
    }
}
