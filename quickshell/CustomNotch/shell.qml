//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic

import Quickshell

ShellRoot {
    NotchState {
        id: notchState
    }

    NotchWindow {
        state: notchState
    }

    LockScreen {
        state: notchState
    }

    WallpaperModule {}
    PowerNotchModule {}
    CalendarNotchModule {}
    WallpaperSwitcherModule {}
    AppSwitcherModule {}
    MusicSparksModule {}
    ShortcutsNotchModule {}
}
