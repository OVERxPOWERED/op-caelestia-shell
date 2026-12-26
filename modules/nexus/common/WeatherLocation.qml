pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services

/** Rows to choose where the weather is for. They go below another row of the same group. */
ColumnLayout {
    id: root

    // Replies to an older query are ignored
    property int request
    property bool failed
    property string answered
    property list<var> places

    readonly property string query: field.text.trim()
    readonly property string note: {
        if (query.length < 2)
            return "";
        if (failed)
            return Tr.tr("The search did not work. Check the internet connection");
        if (answered === query && places.length === 0)
            return Tr.tr("No place with this name");
        return places.length === 0 ? Tr.tr("Searching…") : "";
    }

    function search(): void {
        const id = ++request;
        const text = query;
        Weather.searchPlaces(text, found => {
            // The page may be gone by now
            if (!root || id !== root.request)
                return;
            root.failed = found === null;
            root.answered = text;
            root.places = found ?? [];
        });
    }

    function pick(place: var): void {
        Weather.setLocation(place.name, place.latitude, place.longitude);
        field.clear();
        field.focus = false;
    }

    Layout.fillWidth: true
    spacing: Tokens.spacing.extraSmall / 2

    onQueryChanged: {
        request++;
        failed = false;
        if (query.length < 2) {
            places = [];
            answered = "";
            delay.stop();
        } else {
            delay.restart();
        }
    }

    Timer {
        id: delay

        interval: 350
        onTriggered: root.search()
    }

    RowButton {
        icon: "my_location"
        text: Tr.tr("Automatic location")
        subtext: Tr.tr("A guess from your internet address, which can be another town")
        trailingIcon: GlobalConfig.services.weatherLocation ? "" : "check"
        onClicked: Weather.useAutomaticLocation()
    }

    ConnectedRect {
        Layout.fillWidth: true
        last: root.places.length === 0 && !root.note
        implicitHeight: field.implicitHeight + Tokens.padding.medium * 2

        SearchBar {
            id: field

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: Tokens.padding.large

            topPadding: Tokens.padding.medium
            bottomPadding: Tokens.padding.medium
            placeholderText: Tr.tr("Search for a town or city")
            bg.color: Colours.tPalette.m3surfaceContainerLowest

            Keys.onReturnPressed: {
                if (root.answered === root.query && root.places.length > 0)
                    root.pick(root.places[0]);
            }
            Keys.onEscapePressed: event => {
                if (text.length > 0)
                    clear();
                else
                    event.accepted = false;
            }
        }
    }

    ConnectedRect {
        Layout.fillWidth: true
        visible: root.note
        last: true
        implicitHeight: noteText.implicitHeight + Tokens.padding.large * 2

        StyledText {
            id: noteText

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.margins: Tokens.padding.largeIncreased

            text: root.note
            color: root.failed ? Colours.palette.m3error : Colours.palette.m3outline
            font: Tokens.font.label.small
            elide: Text.ElideRight
        }
    }

    Repeater {
        model: root.note ? [] : root.places

        RowButton {
            required property var modelData
            required property int index

            last: index === root.places.length - 1
            icon: "location_on"
            text: modelData.name
            subtext: modelData.area
            onClicked: root.pick(modelData)
        }
    }
}
