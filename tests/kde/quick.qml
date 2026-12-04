import QtQuick
import QtQuick.Controls
import QtQuick.Window

Window {
    id: scene
    title: "Vinix Quick"
    visible: true
    width: 320
    height: 260
    property bool clicked: false
    property bool phase: false
    property int afterClickTicks: 0
    color: clicked ? "#20b050" : "#c83040"

    Rectangle {
        x: 10
        y: 10
        width: 40
        height: 40
        color: scene.phase ? "#2040f0" : "#f0c020"
    }
    Label {
        anchors.centerIn: parent
        text: scene.clicked ? "X11 click received" : "Vinix Qt Quick"
        color: "white"
        font.family: "DejaVu Sans"
        font.pixelSize: 22
    }
    Timer {
        interval: 250
        running: true
        repeat: true
        onTriggered: {
            scene.phase = !scene.phase
            if (scene.clicked && scene.afterClickTicks < 4) {
                scene.afterClickTicks += 1
                console.log("VINIX QML POST-CLICK TIMER", scene.afterClickTicks, scene.phase, Date.now())
            }
        }
    }
    MouseArea {
        anchors.fill: parent
        onClicked: function(mouse) {
            scene.clicked = !scene.clicked
            scene.afterClickTicks = 0
            console.log("VINIX QML CLICK", scene.clicked, scene.color, mouse.x, mouse.y, width, height)
        }
    }
}
