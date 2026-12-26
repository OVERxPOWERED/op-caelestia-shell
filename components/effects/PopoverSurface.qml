import QtQuick
import qs.components
import qs.services

/**
 * Background for anything that floats over other shell content (menus, tooltips, pickers).
 * Panels are glass because the compositor blurs what is behind them. Content inside a panel
 * gets no such blur, so a see-through popover would show the text below it: this is solid.
 */
StyledRect {
    id: root

    // For cards that morph out of a button: the button's own colour while closed
    property bool open: true
    property color closedColor: Colours.palette.m3surfaceContainerHigh

    color: open ? Colours.palette.m3surfaceContainerHigh : closedColor

    GlassRim {
        z: 4
        radius: root.radius
        deepBevel: true
        visible: root.open
    }
}
