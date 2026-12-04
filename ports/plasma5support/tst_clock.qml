import QtQuick
import QtTest
import org.kde.plasma.plasma5support 2.0 as Support

Item {
    width: 200
    height: 100

    Support.DataSource {
        id: clock
        engine: "time"
        connectedSources: ["UTC"]
        interval: 100
    }
    TestCase {
        name: "ActualPlasmaClock"
        when: windowShown
        function test_utcClockData() {
            tryVerify(function() { return clock.data["UTC"] !== undefined; }, 5000)
            compare(clock.data["UTC"]["Timezone"], "UTC")
            verify(clock.data["UTC"]["DateTime"] !== undefined)
        }
    }
}
