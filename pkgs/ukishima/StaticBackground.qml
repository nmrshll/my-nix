import QtQuick
import Quickshell
import Quickshell.Wayland

Variants {
    model: Quickshell.env("UKISHIMA_BACKGROUND") ? Quickshell.screens : []

    delegate: PanelWindow {
        required property var modelData
        screen: modelData
        anchors { left: true; right: true; top: true; bottom: true }
        WlrLayershell.layer: WlrLayer.Background
        WlrLayershell.namespace: "ukishima-background"
        exclusionMode: ExclusionMode.Ignore
        mask: Region {}
        color: "#15162e"

        Image {
            anchors.fill: parent
            source: "file://" + Quickshell.env("UKISHIMA_BACKGROUND")
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            smooth: true
        }
    }
}
