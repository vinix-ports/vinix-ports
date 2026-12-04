import QtQuick
import QtQuick.Controls
import QtTest

ApplicationWindow {
    width: 400
    height: 240
    visible: true

    Button { id: button; text: "Desktop button" }
    TextField { id: field; y: 80; text: "Vinix" }
    CheckBox { id: checkBox; y: 160; text: "Desktop checkbox" }

    TestCase {
        name: "DesktopControls"
        when: windowShown
        function test_button() {
            verify(button.implicitWidth > 0)
            verify(button.implicitHeight > 0)
            mouseClick(button)
            verify(!button.down)
        }
        function test_textField() {
            field.forceActiveFocus()
            keyClick(Qt.Key_End)
            keyClick(Qt.Key_Exclam)
            compare(field.text, "Vinix!")
        }
        function test_checkBox() {
            compare(checkBox.checked, false)
            mouseClick(checkBox)
            compare(checkBox.checked, true)
        }
    }
}
