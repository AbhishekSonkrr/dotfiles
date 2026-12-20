import QtTest
import QtQml
import Dotfiles.CustomNotchLogic 1.0 as LockLogic

TestCase {
    name: "CustomNotchLogic"

    LockLogic.LockNotchState {
        id: state
    }

    property var dataLogic: LockLogic.CustomNotchDataLogic
    property var appEntry: QtObject {
        property string marker: "original"
    }

    function init() {
        state.hovered = false;
        state.hasPassword = false;
        state.authenticating = false;
        state.errorText = "";
    }

    function test_collapsedByDefault() {
        verify(!state.expanded);
    }

    function test_expandsForEachReason() {
        state.hovered = true;
        verify(state.expanded);

        state.hovered = false;
        state.hasPassword = true;
        verify(state.expanded);

        state.hasPassword = false;
        state.authenticating = true;
        verify(state.expanded);

        state.authenticating = false;
        state.errorText = "Wrong password";
        verify(state.expanded);
    }

    function test_remainsExpandedUntilAllReasonsClear() {
        state.hovered = true;
        state.errorText = "Wrong password";
        state.hovered = false;
        verify(state.expanded);

        state.errorText = "";
        verify(!state.expanded);
    }

    function test_clipboardPinnedFirstAndLimited() {
        const items = [];
        for (let i = 0; i < 41; ++i) {
            items.push({ text: "item " + i, pinned: i === 40 });
        }

        const result = dataLogic.sortAndCapClipboard(items);
        compare(result.length, 40);
        compare(result[0].text, "item 40");
        compare(result[1].text, "item 0");
    }

    function test_clipboardOperationsPreservePinnedItems() {
        const original = [
            { text: "keep", timeStr: "1:00", pinned: true },
            { text: "remove", timeStr: "1:01", pinned: false }
        ];
        const recorded = dataLogic.recordClipboard(original, "keep", "2:00");
        compare(recorded.length, 2);
        compare(recorded[0].text, "keep");
        verify(recorded[0].pinned);
        compare(recorded[0].timeStr, "2:00");

        const toggled = dataLogic.togglePinnedClipboard(recorded, "remove");
        compare(toggled.length, 2);
        const remaining = dataLogic.removeClipboardItem(toggled, "remove");
        compare(remaining.length, 1);
        compare(remaining[0].text, "keep");
        compare(dataLogic.clearUnpinnedClipboard(original).length, 1);
    }

    function test_appFilteringKeepsPrefixMatchesFirst() {
        const records = [
            { entry: "Beta Tool", name: "Beta Tool", genericName: "editor" },
            { entry: "Alpha Beta", name: "Alpha Beta", comment: "beta app" },
            { entry: "Hidden Beta", name: "Hidden Beta", noDisplay: true },
            { entry: "Beta Notes", name: "Beta Notes", keywords: "writing" },
            { entry: "Gamma", name: "Gamma", id: "beta-gamma" }
        ];

        const all = dataLogic.filterApps(records, "");
        compare(all.length, 4);
        compare(all[0], "Alpha Beta");

        const filtered = dataLogic.filterApps(records, " beta ");
        compare(filtered.length, 4);
        compare(filtered[0], "Beta Notes");
        compare(filtered[1], "Beta Tool");
        verify(filtered.indexOf("Alpha Beta") > 1);
        verify(filtered.indexOf("Gamma") > 1);
    }

    function test_appFilteringReturnsOriginalEntryObject() {
        const filtered = dataLogic.filterApps([
            { entry: appEntry, name: "Original App" }
        ], "");

        compare(filtered.length, 1);
        compare(filtered[0].marker, "original");
    }

    function test_calendarIndexGroupsValidDates() {
        const first = { date: "2026-12-20", title: "first" };
        const second = { date: "2026-12-20", title: "second" };
        const index = dataLogic.indexCalendarEvents([
            first, { title: "no date" }, null, second
        ]);

        compare(Object.keys(index).length, 1);
        compare(index["2026-12-20"].length, 2);
        compare(index["2026-12-20"][0].title, "first");
        compare(index["2026-12-20"][1].title, "second");
    }

    function test_calendarGridIncludesAdjacentDaysAndLeapDay() {
        const cells = dataLogic.calendarGridCells(2024, 1, "2024-02-29");

        compare(cells.length, 42);
        compare(cells[0].key, "2024-01-28");
        verify(!cells[0].inMonth);
        compare(cells[4].key, "2024-02-01");
        verify(cells[4].inMonth);
        compare(cells[32].key, "2024-02-29");
        verify(cells[32].isToday);
        compare(cells[41].key, "2024-03-09");
        verify(!cells[41].inMonth);
    }

    function test_calendarFormattingAndInvalidDate() {
        compare(dataLogic.calendarDateKey(2024, 1, 29), "2024-02-29");
        verify(dataLogic.calendarMonthLabel(2024, 1).length > 0);
        compare(dataLogic.selectedDayLabel("not-a-date", ""), "not-a-date");
    }

    function test_eventTimeParsingAndOvernightEnd() {
        compare(dataLogic.parseMinutes("9:05"), 545);
        compare(dataLogic.parseMinutes("9:5"), -1);
        compare(dataLogic.parseMinutes(905), -1);
        compare(dataLogic.eventEndMinutes({
            startTime: "23:30",
            endTime: "00:15"
        }, false, 0), 1455);
        compare(dataLogic.eventEndMinutes({
            startTime: "23:30",
            endTime: "00:15"
        }, true, 0), 1440);
    }

    function test_eventEndUsesFallbackAndMinimumDuration() {
        compare(dataLogic.eventEndMinutes({ startTime: "1:00" }, false, 0), 105);
        compare(dataLogic.eventEndMinutes({ startTime: "1:00" }, false, 60), 120);
        compare(dataLogic.eventEndMinutes({ startTime: "bad" }, false, 0), -1);
    }

    function test_displayFormattingAndWifiGlyphs() {
        compare(dataLogic.formatSeconds(61.9), "1:01");
        compare(dataLogic.formatSeconds(-1), "0:00");
        compare(dataLogic.wifiGlyph(false, true, 90), "wifi_off");
        compare(dataLogic.wifiGlyph(true, false, 90), "wifi_find");
        compare(dataLogic.wifiGlyph(true, true, 71), "wifi");
        compare(dataLogic.wifiGlyph(true, true, 70), "wifi_2_bar");
        compare(dataLogic.wifiGlyph(true, true, 35), "wifi_1_bar");
        compare(dataLogic.formatMinuteTime(65), "01:05");
        compare(dataLogic.formatMinuteTime(-5), "00:00");
        compare(dataLogic.formatDuration(125), "2h 5m");
        compare(dataLogic.formatDuration(-5), "0m");
    }

    function test_eventCategoryColor() {
        compare(dataLogic.eventCategoryColor("Coding", true), "#93C5FD");
        compare(dataLogic.eventCategoryColor("meeting", false), "#F472B6");
        compare(dataLogic.eventCategoryColor("unsorted event", false), "#74C69D");
    }
}
