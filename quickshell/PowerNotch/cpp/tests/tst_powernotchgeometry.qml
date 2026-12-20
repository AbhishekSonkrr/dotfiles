import QtTest
import Dotfiles.PowerNotchLogic 1.0 as PowerLogic

TestCase {
    name: "PowerNotchGeometry"

    function test_innerSliceGeometry() {
        const result = PowerLogic.PowerNotchGeometry.sliceGeometry(0, 0, 4);

        compare(result.rIn, 90);
        compare(result.rOut, 190);
        compare(result.rMid, 140);
        verify(result.a0 > Math.PI / 2);
        verify(result.a1 < Math.PI / 2 + Math.PI / 8);
    }

    function test_hubAndSliceHitTesting() {
        const slices = [{ id: "first" }, { id: "second" }];
        const hub = PowerLogic.PowerNotchGeometry.hitTest(500, 500, 500, 500, slices, [], false);
        compare(hub.id, "hub");
        compare(hub.ring, -1);

        const inner = PowerLogic.PowerNotchGeometry.hitTest(500, 600, 500, 500, slices, [], false);
        compare(inner.id, "first");
        compare(inner.ring, 0);
        compare(inner.item.id, "first");
    }

    function test_outerRingRequiresActiveCategory() {
        const outer = [{ id: "outer" }];
        const inactive = PowerLogic.PowerNotchGeometry.hitTest(500, 750, 500, 500, [], outer, false);
        compare(inactive.id, "");

        const active = PowerLogic.PowerNotchGeometry.hitTest(500, 750, 500, 500, [], outer, true);
        compare(active.id, "outer");
        compare(active.ring, 1);
    }
}
