import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Mpris

ShellRoot {
    id: root

    Theme { id: theme }
    Config { id: config }

    // ========================================================
    // 全局狀態與數據中樞
    // ========================================================
    property bool inspectMode: false
    property bool cornerHovered: false
    property int savedActiveTab: 0
    property bool savedCardLarge: true
    property bool savedCardFullscreen: false
    property int savedCustomCardWidth: 0
    property int savedCustomCardHeight: 0
    property bool coordsLoaded: false
    property bool savePending: false
    readonly property string localCoordsPath: Qt.resolvedUrl("coords.json").toString().replace(/^file:\/\//, "")

    property bool boostGlow: config.boostGlowDefault
    property bool chimeEnabled: config.chimeEnabledDefault
    property bool alarmEnabled: config.alarmEnabledDefault
    property int alarmHour: theme.defaultAlarmHour
    property int alarmMinute: theme.defaultAlarmMinute
    property string alarmSoundFile: ""
    readonly property bool alarmAudioPlaying: alarmAudioProc.running
    property bool alarmPickerRestoreInspect: false
    property real alarmPickerStartedAt: 0
    property bool alarmPickerGotFile: false
    property bool alarmPickerFallbackSent: false
    property bool alarmBrowserOpen: false
    property string alarmBrowserDir: ""
    property string alarmBrowserParent: ""
    property string alarmBrowserHome: ""
    property string alarmBrowserMusic: ""
    property string alarmBrowserDownloads: ""
    property bool alarmBrowserShowAll: false
    property bool alarmBrowserLoading: false
    property var alarmBrowserEntries: []

    function stepAlarmMinutes(delta) {
        var d = parseInt(delta, 10) || 0;
        var total = (((root.alarmHour * 60 + root.alarmMinute + d) % 1440) + 1440) % 1440;
        root.alarmHour = Math.floor(total / 60);
        root.alarmMinute = total % 60;
    }

    function setAlarmTimeHHMM(hh, mm) {
        var h = ((parseInt(hh, 10) || 0) % 24 + 24) % 24;
        var m = ((parseInt(mm, 10) || 0) % 60 + 60) % 60;
        root.alarmHour = h;
        root.alarmMinute = m;
    }

    onBoostGlowChanged: if (root.coordsLoaded) saveCoords()
    onChimeEnabledChanged: if (root.coordsLoaded) saveCoords()
    onAlarmEnabledChanged: if (root.coordsLoaded) saveCoords()
    onAlarmHourChanged: if (root.coordsLoaded) saveCoords()
    onAlarmMinuteChanged: if (root.coordsLoaded) saveCoords()
    onAlarmSoundFileChanged: if (root.coordsLoaded) saveCoords()
    onCaffeineActiveChanged: if (root.coordsLoaded) saveCoords()
    onSleepMinutesChanged: if (root.coordsLoaded) saveCoords()
    onCursorReturnEnabledChanged: if (root.coordsLoaded) saveCoords()
    onNetmonLevelChanged: if (root.coordsLoaded) saveCoords()
    onNetmonPinChanged: if (root.coordsLoaded) saveCoords()
    onPtmEnabledChanged: {
        appendCombatLog("PTM", "Push-to-Mute 開關 -> " + (ptmEnabled ? "ON" : "OFF") + " (鍵位=" + root.ptmKey + ")");
        if (ptmEnabled) {
            root.ptmLastError = "";
            launchPtm();
        } else {
            root.ptmRestartPending = false;
            ptmRestartTimer.stop();
            ptmRunner.running = false;
            root.ptmMuted = false;
            ptmKillProc.running = false;
            ptmKillProc.running = true;
        }
        if (root.coordsLoaded) saveCoords();
    }
    onPtmKeyChanged: {
        appendCombatLog("PTM", "Push-to-Mute 鍵位 -> " + root.ptmKey);
        if (root.ptmEnabled) {
            root.ptmLastError = "";
            launchPtm();
        }
        if (root.coordsLoaded) saveCoords();
    }
    onPtmToggleModeChanged: {
        appendCombatLog("PTM", "Push-to-Mute 模式 -> " + (root.ptmToggleMode ? "切換持續靜音" : "按住靜音"));
        if (root.ptmEnabled) {
            root.ptmLastError = "";
            launchPtm();
        }
        if (root.coordsLoaded) saveCoords();
    }
    onPtmComboShiftChanged: {
        appendCombatLog("PTM", "Push-to-Mute 組合鍵 Shift -> " + (root.ptmComboShift ? "ON" : "OFF"));
        if (root.ptmEnabled) {
            root.ptmLastError = "";
            launchPtm();
        }
        if (root.coordsLoaded) saveCoords();
    }
    onPtmComboCtrlChanged: {
        appendCombatLog("PTM", "Push-to-Mute 組合鍵 Ctrl -> " + (root.ptmComboCtrl ? "ON" : "OFF"));
        if (root.ptmEnabled) {
            root.ptmLastError = "";
            launchPtm();
        }
        if (root.coordsLoaded) saveCoords();
    }
    onPtmComboAltChanged: {
        appendCombatLog("PTM", "Push-to-Mute 組合鍵 Alt -> " + (root.ptmComboAlt ? "ON" : "OFF"));
        if (root.ptmEnabled) {
            root.ptmLastError = "";
            launchPtm();
        }
        if (root.coordsLoaded) saveCoords();
    }

    property bool caffeineActive: false
    property int sleepMinutes: 30
    property int sleepCountdown: 1800
    property bool isUserIdle: idleMon.isIdle
    property int inputCooldownSec: idleMon.isIdle ? 0 : 2
    property var activeAudioStreams: []
    property bool hasMediaBlocker: false
    property bool gameSleepGuardEnabled: true
    property bool hasGamepadBlocker: false
    property string gamepadBlockerText: ""
    property int gamepadConnectedCount: 0
    property bool hasGameProcessBlocker: false
    property string gameProcessBlockerText: ""
    property string gameProcessApi: ""
    property bool hasGpuBlocker: false
    property int gpuUsagePercent: 0
    property bool hasGameModeBlocker: false
    readonly property bool hasGamingBlocker: root.gameSleepGuardEnabled && (root.hasGamepadBlocker || root.hasGameProcessBlocker || root.hasGpuBlocker || root.hasGameModeBlocker)

    function resetGameGuardState() {
        root.hasGamepadBlocker = false;
        root.gamepadBlockerText = "";
        root.gamepadConnectedCount = 0;
        root.hasGameProcessBlocker = false;
        root.gameProcessBlockerText = "";
        root.gameProcessApi = "";
        root.hasGpuBlocker = false;
        root.gpuUsagePercent = 0;
        root.hasGameModeBlocker = false;
    }

    onGameSleepGuardEnabledChanged: {
        if (!root.gameSleepGuardEnabled) {
            root.resetGameGuardState();
            root.gameGuardUsingFallback = false;
        }
        appendCombatLog("SLEEP", "遊戲/手柄/顯卡防休眠 -> " + (root.gameSleepGuardEnabled ? "ON" : "OFF"));
        if (root.coordsLoaded) saveCoords();
    }

    property int systemVolume: 50
    property bool systemMuted: false
    property string defaultAudioSink: ""
    property string audioProbeStatus: "掃描中..."
    property bool volumeShiftOnly: true
    property var volumeSlots: [
        { "device": "@DEFAULT_SINK@", "label": "預設主輸出" },
        { "device": "", "label": "通道 2 (未指定)" },
        { "device": "", "label": "通道 3 (未指定)" }
    ]
    property var audioDevices: []
    property var volumeStates: [
        { "vol": 50, "muted": false, "online": true, "label": "預設主輸出", "isVirtual": false, "isDefault": true, "kind": "sink" },
        { "vol": 0, "muted": false, "online": false, "label": "通道 2 (未指定)", "isVirtual": false, "isDefault": false, "kind": "sink" },
        { "vol": 0, "muted": false, "online": false, "label": "通道 3 (未指定)", "isVirtual": false, "isDefault": false, "kind": "sink" }
    ]

    function normalizeVolumeSlots(arr) {
        var defs = [
            { "device": "@DEFAULT_SINK@", "label": "預設主輸出" },
            { "device": "", "label": "通道 2 (未指定)" },
            { "device": "", "label": "通道 3 (未指定)" }
        ];
        if (!Array.isArray(arr) || arr.length === 0) {
            return [
                { "device": defs[0].device, "label": defs[0].label },
                { "device": defs[1].device, "label": defs[1].label },
                { "device": defs[2].device, "label": defs[2].label }
            ];
        }
        var count = Math.max(1, Math.min(20, arr.length));
        var out = [];
        for (var i = 0; i < count; i++) {
            var item = arr[i];
            var fallbackDev = i === 0 ? "@DEFAULT_SINK@" : "";
            var dev = String((item && item.device !== undefined) ? item.device : fallbackDev).trim();
            var defaultLbl = dev === "@DEFAULT_SINK@" ? "預設主輸出" : ("通道 " + (i + 1) + " (未指定)");
            var lbl = String((item && item.label !== undefined) ? item.label : "").trim() || defaultLbl;
            out.push({ "device": dev, "label": lbl });
        }
        return out;
    }

    function findAudioDeviceById(devId) {
        if (!devId) return null;
        var list = root.audioDevices || [];
        if (devId === "@DEFAULT_SINK@") {
            for (var i = 0; i < list.length; i++) {
                if (list[i] && list[i].isDefault && list[i].kind === "sink") return list[i];
            }
            for (var j = 0; j < list.length; j++) {
                if (list[j] && list[j].name === root.defaultAudioSink && list[j].kind === "sink") return list[j];
            }
            return null;
        }
        for (var k = 0; k < list.length; k++) {
            if (list[k] && list[k].id === devId) return list[k];
        }
        return null;
    }

    function syncVolumeStates() {
        var slots = (root.volumeSlots && root.volumeSlots.length > 0)
            ? root.volumeSlots
            : [{ "device": "@DEFAULT_SINK@", "label": "預設主輸出" }];
        var count = Math.max(1, Math.min(20, slots.length));
        var next = [];
        for (var i = 0; i < count; i++) {
            var sl = slots[i] || { "device": "", "label": "通道 " + (i + 1) + " (未指定)" };
            var devId = String(sl.device || "");
            var matched = findAudioDeviceById(devId);
            if (devId === "@DEFAULT_SINK@") {
                next.push({
                    "vol": matched ? matched.vol : root.systemVolume,
                    "muted": matched ? !!matched.muted : root.systemMuted,
                    "online": true,
                    "label": matched ? ("預設 · " + matched.desc) : (sl.label || "預設主輸出"),
                    "isVirtual": matched ? !!matched.isVirtual : false,
                    "isDefault": true,
                    "kind": "sink",
                    "pwId": matched && matched.pwId ? matched.pwId : 0
                });
            } else if (devId === "") {
                next.push({
                    "vol": 0,
                    "muted": false,
                    "online": false,
                    "label": "未指定 (點擊選擇設備)",
                    "isVirtual": false,
                    "isDefault": false,
                    "kind": "sink",
                    "pwId": 0
                });
            } else if (matched) {
                next.push({
                    "vol": matched.vol,
                    "muted": !!matched.muted,
                    "online": true,
                    "label": matched.desc || sl.label || devId,
                    "isVirtual": !!matched.isVirtual,
                    "isDefault": !!matched.isDefault,
                    "kind": matched.kind || "sink",
                    "pwId": matched.pwId || 0
                });
            } else {
                var prev = (root.volumeStates && i < root.volumeStates.length) ? root.volumeStates[i] : null;
                next.push({
                    "vol": prev ? prev.vol : 50,
                    "muted": prev ? !!prev.muted : false,
                    "online": false,
                    "label": sl.label || devId,
                    "isVirtual": devId.indexOf("alsa_") !== 0 && devId.indexOf("bluez_") !== 0,
                    "isDefault": false,
                    "kind": devId.indexOf("source:") === 0 ? "source" : "sink",
                    "pwId": 0
                });
            }
        }
        root.volumeStates = next;
    }

    function setVolumeSlotDevice(slotIdx, devId, devLabel) {
        var slots = root.normalizeVolumeSlots(root.volumeSlots).slice();
        if (slots.length === 0) return;
        var idx = Math.max(0, Math.min(slots.length - 1, parseInt(slotIdx, 10) || 0));
        var cleanId = String(devId || "").trim();
        var fallbackLabel = cleanId === "@DEFAULT_SINK@" ? "預設主輸出" : (cleanId === "" ? ("通道 " + (idx + 1) + " (未指定)") : cleanId);
        slots[idx] = {
            "device": cleanId,
            "label": String(devLabel || "").trim() || fallbackLabel
        };
        root.volumeSlots = slots;
        root.syncVolumeStates();
        root.saveCoords();
        if (!audioProbeProc.running) audioProbeProc.running = true;
    }

    function addVolumeSlot() {
        var slots = root.normalizeVolumeSlots(root.volumeSlots).slice();
        if (slots.length >= 20) return;
        var nextNum = slots.length + 1;
        slots.push({
            "device": "",
            "label": "通道 " + nextNum + " (未指定)"
        });
        root.volumeSlots = slots;
        root.syncVolumeStates();
        root.saveCoords();
    }

    function removeVolumeSlot(slotIdx) {
        var slots = root.normalizeVolumeSlots(root.volumeSlots).slice();
        if (slots.length <= 1) return;
        var idx = (slotIdx === undefined || slotIdx === null)
            ? (slots.length - 1)
            : Math.max(0, Math.min(slots.length - 1, parseInt(slotIdx, 10) || 0));
        slots.splice(idx, 1);
        root.volumeSlots = slots;
        root.syncVolumeStates();
        root.saveCoords();
    }

    function refreshAudioDevices() {
        audioProbeProc.running = false;
        audioProbeProc.running = true;
    }

    property bool ptmEnabled: false
    property string ptmKey: "v"
    property bool ptmToggleMode: false
    property bool ptmComboShift: false
    property bool ptmComboCtrl: false
    property bool ptmComboAlt: false
    property bool ptmMuted: false
    property bool ptmLockedMuted: false
    readonly property bool ptmTempLive: root.ptmEnabled && !root.ptmMuted && root.ptmLockedMuted
    property bool ptmOsdVisible: false
    property bool ptmRestartPending: false

    function ptmComboPrefix() {
        var parts = [];
        if (root.ptmComboCtrl) parts.push("CTRL");
        if (root.ptmComboShift) parts.push("SHIFT");
        if (root.ptmComboAlt) parts.push("ALT");
        return parts.length > 0 ? (parts.join("+") + "+") : "";
    }

    Timer {
        id: ptmOsdTimer
        interval: 3000
        repeat: false
        onTriggered: root.ptmOsdVisible = false
    }

    function updatePtmOsd() {
        if (root.ptmTempLive) {
            ptmOsdTimer.stop();
            root.ptmOsdVisible = true;
        } else if (root.ptmMuted) {
            root.ptmOsdVisible = true;
            ptmOsdTimer.restart();
        } else {
            ptmOsdTimer.stop();
            root.ptmOsdVisible = false;
        }
    }

    onPtmMutedChanged: root.updatePtmOsd()
    onPtmLockedMutedChanged: root.updatePtmOsd()
    property string ptmBackendInfo: ""
    property string ptmLastError: ""
    property string currentWifi: "未連接"
    property string currentIme: "EN (英文)"

    property int activeWorkspace: Hyprland.focusedMonitor && Hyprland.focusedMonitor.activeWorkspace
                                  ? Hyprland.focusedMonitor.activeWorkspace.id : 1
    property string wsToastText: ""
    property bool wsToastVisible: false

    Timer {
        id: wsToastTimer
        interval: 1400
        repeat: false
        onTriggered: root.wsToastVisible = false
    }

    Process {
        id: wsSwitchProc
        property int targetWs: 1
        stdout: SplitParser {
            onRead: function(line) {
                var s = String(line).trim();
                if (s !== "") root.appendCombatLog("WHEEL-HYPR", s);
            }
        }
        stderr: SplitParser {
            onRead: function(line) {
                var s = String(line).trim();
                if (s !== "") root.appendCombatLog("WHEEL-ERR", s);
            }
        }
    }

    function onSelectWorkspace(ws) {
        var nextWs = Math.max(1, Math.min(10, parseInt(ws, 10) || 1));
        var hasMon = !!(Hyprland.focusedMonitor && Hyprland.focusedMonitor.activeWorkspace);
        var cur = hasMon ? Hyprland.focusedMonitor.activeWorkspace.id : root.activeWorkspace;
        appendCombatLog("WHEEL", "onSelectWorkspace 調用: req=" + ws + " nextWs=" + nextWs + " cur=" + cur + " hasMon=" + hasMon + " mon=" + (Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : "null"));
        if (nextWs === cur) {
            appendCombatLog("WHEEL", "跳過切換: nextWs === cur (" + cur + ")");
            return;
        }
        wsSwitchProc.targetWs = nextWs;
        var hlCmd = "hyprctl dispatch 'hl.dsp.focus({ workspace = " + nextWs + " })'";
        wsSwitchProc.command = [
            "sh", "-c",
            "OUT=$(" + hlCmd + " 2>&1); EC=$?; " +
            "if [ $EC -ne 0 ] || echo \"$OUT\" | grep -qiE 'invalid|error|unknown'; then " +
            "  OUT=\"$OUT | fallback:$(hyprctl dispatch workspace " + nextWs + " 2>&1)\"; EC=$?; " +
            "fi; " +
            "NOW_WS=$(hyprctl activeworkspace -j 2>/dev/null | awk '/\"id\"[ \\t]*:/ && id==\"\" {sub(/.*:[ \\t]*/,\"\"); sub(/[^0-9-].*/,\"\"); id=$0} /\"monitor\"[ \\t]*:/ && mon==\"\" {sub(/.*:[ \\t]*\"/,\"\"); sub(/\".*/,\"\"); mon=$0} END{if(id!=\"\") printf \"%s@%s\", id, mon; else print \"?\"}' 2>/dev/null || echo '?'); " +
            "echo \"cmd=" + hlCmd + " ec=$EC out=$OUT now=$NOW_WS\""
        ];
        wsSwitchProc.running = false;
        wsSwitchProc.running = true;
        if (Hyprland.refreshWorkspaces) Hyprland.refreshWorkspaces();
        root.wsToastText = "🖥️ 虛擬桌面 " + nextWs + " / 5";
        root.wsToastVisible = true;
        wsToastTimer.restart();
        soundPlayer.play(theme.soundClick);
    }

    // 遊戲作戰狀態 (支持多點 Alt+Z & Alt+X 精確打擊)
    property bool autoClickerEnabled: false
    property string clickerButtonCode: "0xC1"
    property bool autoQActive: false
    property bool qspamEmitFirst: true
    property bool qspamRestartPending: false
    property var spamKeys: ["q"]
    property bool cursorReturnEnabled: true

    onQspamEmitFirstChanged: {
        appendCombatLog("QSPAM", "首擊補發 (--emit-first) -> " + (root.qspamEmitFirst ? "ON" : "OFF (純原生直通首擊)"));
        if (root.autoQActive && root.sanitizeSpamKeys(root.spamKeys).length > 0) {
            launchQSpam();
        }
        if (root.coordsLoaded) saveCoords();
    }

    function normalizeSpamKey(raw) {
        var k = String(raw || "").trim().toLowerCase();
        if (k === "spc") k = "space";
        if (k === "ret" || k === "return") k = "enter";
        if (k === "escape") k = "esc";
        if (!/^([a-z0-9]|f([1-9]|1[0-2])|space|tab|enter|esc|up|down|left|right)$/.test(k)) {
            return "";
        }
        return k;
    }

    function sanitizeSpamKeys(arr) {
        var out = [];
        var seen = {};
        if (!arr) return out;
        for (var i = 0; i < arr.length; i++) {
            var k = normalizeSpamKey(arr[i]);
            if (!k || seen[k]) continue;
            seen[k] = true;
            out.push(k);
        }
        return out;
    }

    function hasSpamKey(keyName) {
        var k = normalizeSpamKey(keyName);
        return k !== "" && root.spamKeys && root.spamKeys.indexOf(k) !== -1;
    }

    function addSpamKeys(rawText) {
        var tokens = sanitizeSpamKeys(String(rawText || "").split(/[\s,]+/));
        if (tokens.length === 0) {
            appendCombatLog("QSPAM", "⚠️ 無有效按鍵名稱（支援 a-z, 0-9, f1-f12, space, tab, enter, esc, 方向鍵）");
            return false;
        }
        var next = sanitizeSpamKeys(root.spamKeys);
        var added = [];
        for (var i = 0; i < tokens.length; i++) {
            if (next.indexOf(tokens[i]) === -1) {
                next.push(tokens[i]);
                added.push(tokens[i]);
            }
        }
        if (added.length === 0) {
            appendCombatLog("QSPAM", "按鍵已在列表中: [" + next.join(", ") + "]");
            return true;
        }
        root.spamKeys = next;
        saveCoords();
        appendCombatLog("QSPAM", "已添加連發按鍵 [" + added.join(", ") + "] -> [" + root.spamKeys.join(", ") + "]");
        if (root.autoQActive) launchQSpam();
        return true;
    }

    function removeSpamKey(keyName) {
        var k = normalizeSpamKey(keyName);
        if (!k) return;
        var next = [];
        for (var i = 0; i < root.spamKeys.length; i++) {
            var cur = normalizeSpamKey(root.spamKeys[i]);
            if (cur && cur !== k) next.push(cur);
        }
        root.spamKeys = next;
        saveCoords();
        appendCombatLog("QSPAM", "已移除連發按鍵 [" + k + "] -> [" + (root.spamKeys.length > 0 ? root.spamKeys.join(", ") : "空") + "]");
        if (root.autoQActive) {
            if (next.length > 0) {
                launchQSpam();
            } else {
                stopQSpamNow();
            }
        }
        releaseOrphanBareBinds(k);
    }

    function toggleSpamKey(keyName) {
        var k = normalizeSpamKey(keyName);
        if (!k) return;
        if (hasSpamKey(k)) {
            removeSpamKey(k);
        } else {
            addSpamKeys(k);
        }
    }

    function setSpamKeysFromText(rawText) {
        var next = sanitizeSpamKeys(String(rawText || "").split(/[\s,]+/));
        root.spamKeys = next;
        saveCoords();
        appendCombatLog("QSPAM", "連發按鍵列表 -> [" + (root.spamKeys.length > 0 ? root.spamKeys.join(", ") : "空") + "]");
        if (root.autoQActive) {
            if (next.length > 0) launchQSpam();
            else stopQSpamNow();
        }
        releaseOrphanBareBinds("");
    }

    property var zPoints: [
        { "x": 880, "y": 988, "btn": "0xC2" }
    ]
    property var xPoints: [
        { "x": 1200, "y": 1085, "btn": "0xC1" }
    ]

    // 兼容量化舊字段 (與數組第 1 點保持同步)
    property int zTargetX: zPoints.length > 0 ? zPoints[0].x : 880
    property int zTargetY: zPoints.length > 0 ? zPoints[0].y : 988
    property string zButtonCode: zPoints.length > 0 ? zPoints[0].btn : "0xC2"
    property int xTargetX: xPoints.length > 0 ? xPoints[0].x : 1200
    property int xTargetY: xPoints.length > 0 ? xPoints[0].y : 1085
    property string xButtonCode: xPoints.length > 0 ? xPoints[0].btn : "0xC1"

    // 最近鼠標點擊坐標列表 & 已複製坐標緩存 (默認關閉全局錄製開關以節省性能)
    property bool clickRecordEnabled: false
    property bool screenPickerActive: false
    property var recentClicks: [
        { "time": "03:03:40", "x": 880, "y": 988, "btn": "0xC2", "source": "預設 Alt+Z 打擊點" },
        { "time": "03:03:42", "x": 1200, "y": 1085, "btn": "0xC1", "source": "預設 Alt+X 打擊點" }
    ]
    property var copiedCoord: null

    // Hyprland 遙測實時數據
    property string liveCursorPos: "0, 0"
    property string liveClass: "Desktop"
    property string liveTitle: "Wayland Compositor"
    property string liveAddr: "0x0"

    // Focus-NetMon 實時流量監控狀態
    property bool netmonEnabled: false
    property bool netmonPin: false
    property int netmonLevel: 2
    property string netmonMode: "stopped"
    property string netmonClass: "未啟動"
    property int netmonPid: 0
    property int netmonProcs: 0
    property real netmonTxKbps: 0
    property real netmonRxKbps: 0
    property int netmonTxPps: 0
    property int netmonRxPps: 0
    property var netmonEndpoints: []
    property var netmonPackets: []
    property var netmonAnomalyLog: []

    // Edge 刻度尺寸 (響應流光翻倍)
    readonly property int tickM1_H: boostGlow ? theme.boost_m1_h : theme.m1_h
    readonly property int tickM1_W: boostGlow ? theme.boost_m1_w : theme.m1_w
    readonly property int tickM5_H: boostGlow ? theme.boost_m5_h : theme.m5_h
    readonly property int tickM5_W: boostGlow ? theme.boost_m5_w : theme.m5_w
    readonly property int tickM10_H: boostGlow ? theme.boost_m10_h : theme.m10_h
    readonly property int tickM10_W: boostGlow ? theme.boost_m10_w : theme.m10_w
    readonly property int tickM30_H: boostGlow ? theme.boost_m30_h : theme.m30_h
    readonly property int tickM30_W: boostGlow ? theme.boost_m30_w : theme.m30_w
    readonly property int tickM60_H: boostGlow ? theme.boost_m60_h : theme.m60_h
    readonly property int tickM60_W: boostGlow ? theme.boost_m60_w : theme.m60_w

    // 雙諧波流體偏移 & 鬧鐘閃爍脈衝
    property real wavePhase1: 0.0
    property real wavePhase2: 0.0
    readonly property real fluidShift: (Math.sin(wavePhase1) * config.waveAmp1) + (Math.cos(wavePhase2) * config.waveAmp2)
    property real beaconPulse: 1.0

    NumberAnimation on wavePhase1 {
        from: 0; to: Math.PI * 2; duration: config.wavePeriod1; loops: Animation.Infinite; running: true
    }
    NumberAnimation on wavePhase2 {
        from: 0; to: Math.PI * 2; duration: config.wavePeriod2; loops: Animation.Infinite; running: true
    }
    SequentialAnimation on beaconPulse {
        loops: Animation.Infinite; running: root.alarmEnabled
        NumberAnimation { to: 0.28; duration: 900; easing.type: Easing.InOutSine }
        NumberAnimation { to: 1.0; duration: 900; easing.type: Easing.InOutSine }
    }

    // 時鐘上下文
    QtObject {
        id: clockObj
        property int currentHour: 0
        property int currentMinute: 0
        property int currentSecond: 0
        property real minuteProgress: 0.0
        property string fullTimeString: "00:00:00"
        property string fullDateString: "1970-01-01 星期四"
        property int totalMinutes: 0
        property int prevAnchorMin: 0
        property int nextAnchorMin: 30
    }

    function pad2(n) { return n < 10 ? "0" + n : "" + n; }

    function updateClock() {
        var now = new Date();
        var h24 = now.getHours();
        var m = now.getMinutes();
        var s = now.getSeconds();
        clockObj.currentHour = h24 % 12;
        clockObj.currentMinute = m;
        clockObj.currentSecond = s;
        clockObj.minuteProgress = (m * 60 + s) / 3600.0;
        clockObj.totalMinutes = clockObj.currentHour * 60 + m;
        clockObj.prevAnchorMin = Math.floor(clockObj.totalMinutes / 30) * 30;
        clockObj.nextAnchorMin = (clockObj.prevAnchorMin + 30) % 720;

        var weekdays = ["星期日", "星期一", "星期二", "星期三", "星期四", "星期五", "星期六"];
        clockObj.fullTimeString = pad2(h24) + ":" + pad2(m) + ":" + pad2(s);
        clockObj.fullDateString = now.getFullYear() + "-" + pad2(now.getMonth() + 1) + "-" + pad2(now.getDate()) + " " + weekdays[now.getDay()];

        // 整點輕聲微音
        if (root.chimeEnabled && m === 0 && s === 0) {
            soundPlayer.play(theme.soundChime);
        }
        // 航標鬧鐘觸發 (24 小時制 0730)
        if (root.alarmEnabled && h24 === root.alarmHour && m === root.alarmMinute && s === 0) {
            root.playAlarmSound();
        }
    }

    function isBrowserAudioApp(binStr, appStr) {
        var combined = (String(binStr || "") + " " + String(appStr || "")).toLowerCase();
        return /chrom|firefox|brave|vivaldi|opera|edge|zen|librewolf|webkit/.test(combined);
    }

    function refreshMediaState() {
        var playing = (root.activeAudioStreams && root.activeAudioStreams.length > 0);
        if (!playing && Mpris && Mpris.players && Mpris.players.values) {
            for (var i = 0; i < Mpris.players.values.length; i++) {
                var p = Mpris.players.values[i];
                if (p && p.isPlaying) {
                    playing = true;
                    break;
                }
            }
        }
        root.hasMediaBlocker = playing;
    }

    Process {
        id: audioStreamProbeProc
        running: true
        command: [
            "sh", "-c",
            "pactl list sink-inputs 2>/dev/null | awk '" +
            "function flush() { if (id != \"\" && cork == \"no\" && app !~ /canberra/i && bin !~ /canberra/i) { print (bin != \"\" ? bin : \"audio\") \"|\" app \"|\" media } } " +
            "/^Sink Input #/ { flush(); id=$0; cork=\"no\"; app=\"\"; bin=\"\"; media=\"\" } " +
            "/^[[:space:]]*Corked:/ { cork=$2 } " +
            "/application\\.name = / { sub(/^[^\"]*\"/, \"\"); sub(/\"$/, \"\"); app=$0 } " +
            "/application\\.process\\.binary = / { sub(/^[^\"]*\"/, \"\"); sub(/\"$/, \"\"); bin=$0 } " +
            "/media\\.name = / { sub(/^[^\"]*\"/, \"\"); sub(/\"$/, \"\"); media=$0 } " +
            "END { flush() }'"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                var lines = text.trim().split("\n");
                var out = [];
                var seen = {};
                for (var i = 0; i < lines.length; i++) {
                    var ln = lines[i].trim();
                    if (!ln) continue;
                    var parts = ln.split("|");
                    var bin = parts[0] || "audio";
                    var app = parts[1] || bin;
                    var media = parts[2] || "";
                    var key = (bin + "|" + app).toLowerCase();
                    if (seen[key]) continue;
                    seen[key] = true;
                    out.push({
                        "bin": bin,
                        "app": app,
                        "media": media,
                        "isBrowser": root.isBrowserAudioApp(bin, app)
                    });
                }
                root.activeAudioStreams = out;
                root.refreshMediaState();
            }
        }
    }

    Timer {
        interval: 1000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: {
            root.updateClock();
            root.refreshMediaState();
            root.isUserIdle = idleMon.isIdle;
            if (idleMon.isIdle) {
                root.inputCooldownSec = 0;
            } else if (root.inputCooldownSec > 0) {
                root.inputCooldownSec -= 1;
            }

            if (root.caffeineActive || !root.isUserIdle || root.hasMediaBlocker || root.hasGamingBlocker) {
                root.sleepCountdown = root.sleepMinutes * 60;
            } else if (root.sleepCountdown > 0) {
                root.sleepCountdown -= 1;
                if (root.sleepCountdown === 0) {
                    scriptRunner.run("systemctl suspend");
                }
            }
        }
    }

    // 睡眠空閒檢測 (忽略瀏覽器/遊戲 idle-inhibit 鎖，結合鍵鼠、媒體、手柄與顯卡3D/遊戲檢測)
    IdleMonitor {
        id: idleMon
        timeout: 2
        respectInhibitors: false
        onIsIdleChanged: {
            root.isUserIdle = idleMon.isIdle;
            root.inputCooldownSec = idleMon.isIdle ? 0 : 2;
            if (root.inspectMode) {
                appendCombatLog("SLEEP", "IdleMonitor -> isIdle=" + idleMon.isIdle + " hasMedia=" + root.hasMediaBlocker + " hasGame=" + root.hasGamingBlocker);
            }
        }
    }

    // ========================================================
    // 多點精確打擊點數組與最近點擊管理函數
    // ========================================================
    function clonePoints(arr) {
        var out = [];
        for (var i = 0; i < arr.length; i++) {
            out.push({ "x": Number(arr[i].x) || 0, "y": Number(arr[i].y) || 0, "btn": String(arr[i].btn || "0xC0") });
        }
        return out;
    }

    function addPoint(group) {
        var src = (group === "Z") ? root.zPoints : root.xPoints;
        var next = clonePoints(src);
        var last = next.length > 0 ? next[next.length - 1] : { "x": 960, "y": 540, "btn": "0xC0" };
        next.push({ "x": last.x, "y": last.y, "btn": last.btn });
        if (group === "Z") root.zPoints = next; else root.xPoints = next;
        saveCoords();
    }

    function removePoint(group, index) {
        var src = (group === "Z") ? root.zPoints : root.xPoints;
        if (src.length <= 1) return;
        var next = clonePoints(src);
        var idx = (index === undefined || index < 0 || index >= next.length) ? next.length - 1 : index;
        next.splice(idx, 1);
        if (group === "Z") root.zPoints = next; else root.xPoints = next;
        saveCoords();
    }

    function updatePoint(group, index, xVal, yVal, btnVal) {
        var src = (group === "Z") ? root.zPoints : root.xPoints;
        if (index < 0 || index >= src.length) return;
        var next = clonePoints(src);
        if (xVal !== undefined && xVal !== null) next[index].x = Math.max(0, Math.min(9999, parseInt(xVal, 10) || 0));
        if (yVal !== undefined && yVal !== null) next[index].y = Math.max(0, Math.min(9999, parseInt(yVal, 10) || 0));
        if (btnVal !== undefined && btnVal !== null) next[index].btn = String(btnVal);
        if (group === "Z") root.zPoints = next; else root.xPoints = next;
        saveCoords();
    }

    function recordRecentClick(xVal, yVal, btnVal, sourceLabel) {
        var next = [];
        next.push({
            "time": clockObj.fullTimeString,
            "x": parseInt(xVal, 10) || 0,
            "y": parseInt(yVal, 10) || 0,
            "btn": String(btnVal || "0xC0"),
            "source": String(sourceLabel || root.liveClass || "Desktop")
        });
        for (var i = 0; i < root.recentClicks.length && next.length < 10; i++) {
            next.push(root.recentClicks[i]);
        }
        root.recentClicks = next;
    }

    function copyRecentClick(rec) {
        root.copiedCoord = { "x": rec.x, "y": rec.y, "btn": rec.btn };
        clipboardWriter.copy(rec.x + ", " + rec.y);
        soundPlayer.play(theme.soundClick);
    }

    function pasteToPoint(group, index) {
        if (root.copiedCoord) {
            updatePoint(group, index, root.copiedCoord.x, root.copiedCoord.y, null);
            soundPlayer.play(theme.soundClick);
            return;
        }
        clipboardReader.pendingGroup = group;
        clipboardReader.pendingIndex = index;
        clipboardReader.running = true;
    }

    function mapBtnToHyprKey(btnCode) {
        if (btnCode === "0xC1") return "mouse:273";
        if (btnCode === "0xC2") return "mouse:274";
        return "mouse:272";
    }

    function executeStrikeSequence(label, points) {
        if (!points || points.length === 0) return;
        var moveDelay = "0.05";
        var holdDelay = "0.05";
        var returnDelay = "0.03";
        var cmds = [];

        if (root.cursorReturnEnabled) {
            cmds.push("CUR=$(hyprctl cursorpos 2>/dev/null | tr -d ' '); CX=${CUR%%,*}; CY=${CUR##*,}");
        }

        for (var i = 0; i < points.length; i++) {
            var pt = points[i];
            var key = mapBtnToHyprKey(pt.btn || "0xC0");
            var moveTarget = "hyprctl dispatch 'hl.dsp.cursor.move({ x = " + pt.x + ", y = " + pt.y + " })'";
            var nudgeHover = "ydotool mousemove -x 1 -y 0 && sleep 0.01 && ydotool mousemove -x -1 -y 0";
            var mouseDown  = "hyprctl dispatch 'hl.dsp.send_key_state({ state = \"down\", mods = \"\", key = \"" + key + "\", window = \"activewindow\" })'";
            var mouseUp    = "hyprctl dispatch 'hl.dsp.send_key_state({ state = \"up\", mods = \"\", key = \"" + key + "\", window = \"activewindow\" })'";
            cmds.push(moveTarget + " && sleep 0.01 && " + nudgeHover + " && sleep " + moveDelay + " && " + mouseDown + " && sleep " + holdDelay + " && " + mouseUp);
            if (i < points.length - 1) cmds.push("sleep 0.04");
        }

        if (root.cursorReturnEnabled) {
            cmds.push("case \"$CX,$CY\" in ''|*,|,*|*[!0-9,-]*) ;; *) sleep " + returnDelay + "; hyprctl dispatch \"hl.dsp.cursor.move({ x = $CX, y = $CY })\" && ydotool mousemove -x 1 -y 0 ;; esac");
        }

        appendCombatLog("STRIKE", label + " -> 執行 " + points.length + " 點打擊");
        strikeExec.command = ["sh", "-c", cmds.join("; ")];
        strikeExec.running = false;
        strikeExec.running = true;
        soundPlayer.play(theme.soundAlarm);
    }

    function pickCurrentCursorCoord(btnCode) {
        pickCoordProc.pendingBtn = btnCode || "0xC0";
        pickCoordProc.running = false;
        pickCoordProc.running = true;
    }

    function clearRecentClicks() {
        root.recentClicks = [];
    }

    // ========================================================
    // 持久化配置讀寫 (原子寫入 ~/.config/quickshell/coords.json，防重開機丟失)
    // ========================================================
    function buildCoordsPayload() {
        var firstZ = root.zPoints.length > 0 ? root.zPoints[0] : { "x": 880, "y": 988, "btn": "0xC2" };
        var firstX = root.xPoints.length > 0 ? root.xPoints[0] : { "x": 1200, "y": 1085, "btn": "0xC1" };
        return {
            "zx": firstZ.x,
            "zy": firstZ.y,
            "zbtn": firstZ.btn,
            "xx": firstX.x,
            "xy": firstX.y,
            "xbtn": firstX.btn,
            "zPoints": root.zPoints,
            "xPoints": root.xPoints,
            "snap": root.cursorReturnEnabled,
            "clickerBtn": root.clickerButtonCode,
            "autoClicker": root.autoClickerEnabled,
            "spamKeys": root.spamKeys,
            "autoQ": root.autoQActive,
            "qspamEmitFirst": root.qspamEmitFirst,
            "caffeine": root.caffeineActive,
            "sleepMinutes": root.sleepMinutes,
            "gameSleepGuardEnabled": root.gameSleepGuardEnabled,
            "boostGlow": root.boostGlow,
            "chimeEnabled": root.chimeEnabled,
            "alarmEnabled": root.alarmEnabled,
            "alarmHour": root.alarmHour,
            "alarmMinute": root.alarmMinute,
            "alarmSoundFile": root.alarmSoundFile,
            "netmonLevel": root.netmonLevel,
            "netmonPin": root.netmonPin,
            "ptmEnabled": root.ptmEnabled,
            "ptmKey": root.ptmKey,
            "ptmToggleMode": root.ptmToggleMode,
            "ptmComboShift": root.ptmComboShift,
            "ptmComboCtrl": root.ptmComboCtrl,
            "ptmComboAlt": root.ptmComboAlt,
            "volumeShiftOnly": root.volumeShiftOnly,
            "volumeSlots": root.volumeSlots,
            "activeTab": root.savedActiveTab,
            "cardLarge": root.savedCardLarge,
            "cardFullscreen": root.savedCardFullscreen,
            "customCardWidth": root.savedCustomCardWidth,
            "customCardHeight": root.savedCustomCardHeight
        };
    }

    function flushSaveCoords() {
        if (saveCoordsProc.running) {
            root.savePending = true;
            return;
        }
        root.savePending = false;
        var jsonStr = JSON.stringify(buildCoordsPayload(), null, 2);
        saveCoordsProc.command = [
            "sh", "-c",
            "CFG_DIR=\"${XDG_CONFIG_HOME:-$HOME/.config}/quickshell\"; " +
            "CFG_FILE=\"$CFG_DIR/coords.json\"; " +
            "mkdir -p \"$CFG_DIR\" && " +
            "TMP_FILE=\"$CFG_FILE.tmp.$$\"; " +
            "cat <<'__QS_COORDS_EOF__' > \"$TMP_FILE\"\n" +
            jsonStr + "\n" +
            "__QS_COORDS_EOF__\n" +
            "sync \"$TMP_FILE\" 2>/dev/null || true; " +
            "mv -f \"$TMP_FILE\" \"$CFG_FILE\""
        ];
        saveCoordsProc.running = true;
    }

    Timer {
        id: saveCoordsDebounce
        interval: 150
        repeat: false
        onTriggered: root.flushSaveCoords()
    }

    function saveCoords() {
        if (!root.coordsLoaded) return;
        saveCoordsDebounce.restart();
    }

    Process {
        id: loadCoordsProc
        running: false
        command: [
            "sh", "-c",
            "CFG_FILE=\"${XDG_CONFIG_HOME:-$HOME/.config}/quickshell/coords.json\"; " +
            "LOCAL_FILE=" + JSON.stringify(root.localCoordsPath) + "; " +
            "if [ -s \"$CFG_FILE\" ]; then cat \"$CFG_FILE\"; " +
            "elif [ -s \"$LOCAL_FILE\" ]; then cat \"$LOCAL_FILE\"; " +
            "else echo '__QS_COORDS_MISSING__'; fi"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                var data = text.trim();
                var parsedOk = false;
                var needCreate = (data === "" || data === "{}" || data === "__QS_COORDS_MISSING__");
                if (!needCreate) {
                    try {
                        var obj = JSON.parse(data);
                        parsedOk = true;
                        if (obj.zPoints && obj.zPoints.length > 0) {
                            root.zPoints = obj.zPoints;
                        } else if (obj.zx !== undefined) {
                            root.zPoints = [{ "x": Number(obj.zx), "y": Number(obj.zy || 0), "btn": String(obj.zbtn || "0xC2") }];
                        }
                        if (obj.xPoints && obj.xPoints.length > 0) {
                            root.xPoints = obj.xPoints;
                        } else if (obj.xx !== undefined) {
                            root.xPoints = [{ "x": Number(obj.xx), "y": Number(obj.xy || 0), "btn": String(obj.xbtn || "0xC1") }];
                        }
                        if (obj.snap !== undefined) root.cursorReturnEnabled = !!obj.snap;
                        if (obj.clickerBtn) root.clickerButtonCode = String(obj.clickerBtn);
                        if (Array.isArray(obj.spamKeys)) {
                            root.spamKeys = root.sanitizeSpamKeys(obj.spamKeys);
                        }
                        if (obj.qspamEmitFirst !== undefined) root.qspamEmitFirst = !!obj.qspamEmitFirst;
                        if (obj.caffeine !== undefined) root.caffeineActive = !!obj.caffeine;
                        if (obj.sleepMinutes !== undefined && obj.sleepMinutes >= 1) {
                            root.sleepMinutes = Number(obj.sleepMinutes);
                            root.sleepCountdown = root.sleepMinutes * 60;
                        }
                        if (obj.gameSleepGuardEnabled !== undefined) root.gameSleepGuardEnabled = !!obj.gameSleepGuardEnabled;
                        if (obj.boostGlow !== undefined) root.boostGlow = !!obj.boostGlow;
                        if (obj.chimeEnabled !== undefined) root.chimeEnabled = !!obj.chimeEnabled;
                        if (obj.alarmEnabled !== undefined) root.alarmEnabled = !!obj.alarmEnabled;
                        if (obj.alarmHour !== undefined) root.alarmHour = ((parseInt(obj.alarmHour, 10) || 0) % 24 + 24) % 24;
                        if (obj.alarmMinute !== undefined) root.alarmMinute = ((parseInt(obj.alarmMinute, 10) || 0) % 60 + 60) % 60;
                        if (obj.alarmSoundFile !== undefined) root.alarmSoundFile = String(obj.alarmSoundFile || "");
                        if (obj.netmonLevel !== undefined) root.netmonLevel = Math.max(1, Math.min(10, parseInt(obj.netmonLevel, 10) || 2));
                        if (obj.netmonPin !== undefined) root.netmonPin = !!obj.netmonPin;
                        if (obj.ptmKey !== undefined) {
                            var loadedPtmKey = root.normalizePtmKey(obj.ptmKey);
                            if (loadedPtmKey) root.ptmKey = loadedPtmKey;
                        }
                        if (obj.ptmToggleMode !== undefined) root.ptmToggleMode = !!obj.ptmToggleMode;
                        if (obj.ptmComboShift !== undefined) root.ptmComboShift = !!obj.ptmComboShift;
                        if (obj.ptmComboCtrl !== undefined) root.ptmComboCtrl = !!obj.ptmComboCtrl;
                        if (obj.ptmComboAlt !== undefined) root.ptmComboAlt = !!obj.ptmComboAlt;
                        if (obj.volumeShiftOnly !== undefined) root.volumeShiftOnly = !!obj.volumeShiftOnly;
                        if (obj.volumeSlots && Array.isArray(obj.volumeSlots)) {
                            root.volumeSlots = root.normalizeVolumeSlots(obj.volumeSlots);
                            root.syncVolumeStates();
                        }
                        if (obj.activeTab !== undefined) root.savedActiveTab = Math.max(0, Math.min(3, parseInt(obj.activeTab, 10) || 0));
                        if (obj.cardLarge !== undefined) root.savedCardLarge = !!obj.cardLarge;
                        if (obj.cardFullscreen !== undefined) root.savedCardFullscreen = !!obj.cardFullscreen;
                        if (obj.customCardWidth !== undefined) root.savedCustomCardWidth = Math.max(0, parseInt(obj.customCardWidth, 10) || 0);
                        if (obj.customCardHeight !== undefined) root.savedCustomCardHeight = Math.max(0, parseInt(obj.customCardHeight, 10) || 0);
                        if (obj.autoClicker !== undefined) root.autoClickerEnabled = !!obj.autoClicker;
                        if (obj.autoQ !== undefined) root.autoQActive = !!obj.autoQ;
                        if (obj.ptmEnabled !== undefined) root.ptmEnabled = !!obj.ptmEnabled;
                    } catch(e) {
                        needCreate = true;
                        root.appendCombatLog("CONFIG-ERR", "解析 coords.json 失敗，將重建預設配置: " + e);
                    }
                }
                root.coordsLoaded = true;
                root.appendCombatLog(
                    "CONFIG",
                    (parsedOk ? "已載入持久化設定" : "未找到 coords.json，已自動建立預設配置") +
                    " | spamKeys=[" + root.spamKeys.join(",") + "] autoQ=" + root.autoQActive + " autoClicker=" + root.autoClickerEnabled + " ptm=" + root.ptmEnabled + "(" + root.ptmKey + ",toggle=" + root.ptmToggleMode + ")"
                );
                if (needCreate) {
                    root.flushSaveCoords();
                }
                root.releaseOrphanBareBinds("");
            }
        }
    }

    Process {
        id: saveCoordsProc
        onExited: function(code, status) {
            if (code !== 0) {
                root.appendCombatLog("CONFIG-ERR", "寫入 coords.json 失敗 code=" + code);
            }
            if (root.savePending) {
                root.flushSaveCoords();
            }
        }
        stderr: SplitParser {
            onRead: function(line) {
                var s = String(line).trim();
                if (s !== "") root.appendCombatLog("CONFIG-ERR", s);
            }
        }
    }

    // ========================================================
    // 全局快捷鍵與外設執行器
    // ========================================================
    GlobalShortcut {
        name: "inspect_time"
        description: "Toggle CenterInspect HUD"
        onPressed: root.inspectMode = !root.inspectMode
    }

    GlobalShortcut {
        name: "inspect_hud"
        description: "Toggle CenterInspect HUD (Alias)"
        onPressed: root.inspectMode = !root.inspectMode
    }

    GlobalShortcut {
        name: "strike_z"
        description: "Execute Multi-Point Precision Strike Alt+Z"
        onPressed: root.executeStrikeSequence("Alt+Z", root.zPoints)
    }

    GlobalShortcut {
        name: "strike_x"
        description: "Execute Multi-Point Precision Strike Alt+X"
        onPressed: root.executeStrikeSequence("Alt+X", root.xPoints)
    }

    Process {
        id: strikeExec
        stderr: SplitParser {
            onRead: function(line) {
                var s = String(line).trim();
                if (s !== "") root.appendCombatLog("STRIKE-ERR", s);
            }
        }
    }

    readonly property string clickerBinPath: Qt.resolvedUrl("albion-clicker").toString().replace(/^file:\/\//, "")
    readonly property string qspamBinPath: Qt.resolvedUrl("albion-qspam").toString().replace(/^file:\/\//, "")
    readonly property string qspamRustBinPath: Qt.resolvedUrl("rust/albion-qspam/target/release/albion-qspam").toString().replace(/^file:\/\//, "")
    readonly property string qspamWorkspaceBinPath: Qt.resolvedUrl("rust/target/release/albion-qspam").toString().replace(/^file:\/\//, "")
    readonly property string qspamRustSrcPath: Qt.resolvedUrl("rust/albion-qspam/src/main.rs").toString().replace(/^file:\/\//, "")
    readonly property string qspamRustManifestPath: Qt.resolvedUrl("rust/albion-qspam/Cargo.toml").toString().replace(/^file:\/\//, "")
    readonly property string ptmBinPath: Qt.resolvedUrl("albion-ptm").toString().replace(/^file:\/\//, "")
    readonly property string ptmRustBinPath: Qt.resolvedUrl("rust/albion-ptm/target/release/albion-ptm").toString().replace(/^file:\/\//, "")
    readonly property string ptmWorkspaceBinPath: Qt.resolvedUrl("rust/target/release/albion-ptm").toString().replace(/^file:\/\//, "")
    readonly property string ptmRustSrcPath: Qt.resolvedUrl("rust/albion-ptm/src/main.rs").toString().replace(/^file:\/\//, "")
    readonly property string ptmRustManifestPath: Qt.resolvedUrl("rust/albion-ptm/Cargo.toml").toString().replace(/^file:\/\//, "")
    readonly property string recorderBinPath: Qt.resolvedUrl("albion-recorder").toString().replace(/^file:\/\//, "")
    readonly property string recorderRustBinPath: Qt.resolvedUrl("rust/albion-recorder/target/release/albion-recorder").toString().replace(/^file:\/\//, "")
    readonly property string recorderWorkspaceBinPath: Qt.resolvedUrl("rust/target/release/albion-recorder").toString().replace(/^file:\/\//, "")
    readonly property string gameGuardBinPath: Qt.resolvedUrl("albion-gameguard").toString().replace(/^file:\/\//, "")
    readonly property string gameGuardRustBinPath: Qt.resolvedUrl("rust/albion-gameguard/target/release/albion-gameguard").toString().replace(/^file:\/\//, "")
    readonly property string gameGuardWorkspaceBinPath: Qt.resolvedUrl("rust/target/release/albion-gameguard").toString().replace(/^file:\/\//, "")
    readonly property string gameGuardRustSrcPath: Qt.resolvedUrl("rust/albion-gameguard/src/main.rs").toString().replace(/^file:\/\//, "")
    readonly property string gameGuardRustManifestPath: Qt.resolvedUrl("rust/albion-gameguard/Cargo.toml").toString().replace(/^file:\/\//, "")
    property bool gameGuardUsingFallback: false

    property var combatDebugLogs: []
    property bool clickerRunningReal: autoClickerRunner.running
    property bool qspamRunningReal: autoQRunner.running
    property bool ptmRunningReal: ptmRunner.running

    function appendCombatLog(tag, msg) {
        var line = "[" + clockObj.fullTimeString + "] [" + tag + "] " + String(msg);
        console.warn("[CombatHUD]", line);
        var next = [line];
        for (var i = 0; i < root.combatDebugLogs.length && next.length < 40; i++) {
            next.push(root.combatDebugLogs[i]);
        }
        root.combatDebugLogs = next;
        debugFlushTimer.restart();
    }

    function clearCombatLogs() {
        root.combatDebugLogs = [];
        debugFileWriter.clearFile();
    }

    function runCombatEnvDiagnostics() {
        appendCombatLog("DIAG", "開始檢查 albion-clicker / albion-qspam / 鎖定文件 / /dev/uinput...");
        combatDiagProc.running = false;
        combatDiagProc.running = true;
    }

    Process {
        id: startupCleanupProc
        command: ["sh", "-c", "rm -f /tmp/q_spam_enabled /tmp/clicker_enabled /tmp/netmon_pin; pkill -x albion-qspam 2>/dev/null || true; pkill -x albion-clicker 2>/dev/null || true; pkill -x albion-ptm 2>/dev/null || true; pkill -x albion-recorder 2>/dev/null || true; pkill -x albion-gameguard 2>/dev/null || true; pkill -x focus-netmon 2>/dev/null || true; pkill -f '[s]leep_guard.sh' 2>/dev/null || true; " + root.ptmMuteShellCmd(false)]
        onExited: {
            loadCoordsProc.running = false;
            loadCoordsProc.running = true;
        }
    }

    Component.onCompleted: {
        startupCleanupProc.running = true;
        appendCombatLog("INIT", "Quickshell 已初始化，正在清理舊鎖定文件並載入持久化配置...");
    }

    Timer {
        id: debugFlushTimer
        interval: 150; repeat: false
        onTriggered: debugFileWriter.flush(root.combatDebugLogs)
    }

    Process {
        id: debugFileWriter
        function flush(lines) {
            var body = lines.slice().reverse().join("\n");
            command = ["sh", "-c", "cat <<'EOF' > /tmp/quickshell_combat_debug.log\n" + body + "\nEOF"];
            running = false;
            running = true;
        }
        function clearFile() {
            command = ["sh", "-c", ": > /tmp/quickshell_combat_debug.log"];
            running = false;
            running = true;
        }
    }

    Process {
        id: combatDiagProc
        command: [
            "sh", "-c",
            "echo \"SHELL_DIR=$(dirname " + JSON.stringify(root.clickerBinPath) + ")\"; " +
            "ls -la " + JSON.stringify(root.clickerBinPath) + " " + JSON.stringify(root.qspamBinPath) + " " + JSON.stringify(root.ptmBinPath) + " " + JSON.stringify(root.recorderBinPath) + " " + JSON.stringify(root.gameGuardBinPath) + " \"$HOME/.config/quickshell/albion-clicker\" \"$HOME/.config/quickshell/albion-qspam\" \"$HOME/.config/quickshell/albion-ptm\" \"$HOME/.config/quickshell/albion-recorder\" \"$HOME/.config/quickshell/albion-gameguard\" 2>&1; " +
            "echo \"LOCK_CLICKER=$( [ -e /tmp/clicker_enabled ] && echo YES || echo NO ) BTN=$(cat /tmp/clicker_btn 2>/dev/null || echo unset) LOCK_Q=$( [ -e /tmp/q_spam_enabled ] && echo YES || echo NO )\"; " +
            "ls -la /dev/uinput /tmp/.ydotool_socket \"${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/.ydotool_socket\" 2>&1; " +
            "pgrep -af 'ydotoold|albion-clicker|albion-qspam|albion-ptm|albion-recorder|albion-gameguard|keyd|kanata|xremap' 2>&1 || echo 'NO_DAEMON_RUNNING'; " +
            "hyprctl binds -j 2>/dev/null | grep -o '\"key\":\"[^\"]*\"' | head -n 20 || true; " +
            "grep -RnE '(^[[:space:]]*bind[a-z]*[[:space:]]*=[[:space:]]*,[[:space:]]*[a-zA-Z0-9:]+|hl\\.bind[[:space:]]*\\([[:space:]]*['\\''\"][[:space:]]*[a-zA-Z0-9:]+[[:space:]]*['\\''\"])' \"${XDG_CONFIG_HOME:-$HOME/.config}/hypr\" 2>/dev/null | head -n 15 || true"
        ]
        stdout: SplitParser {
            onRead: function(line) {
                var s = String(line).trim();
                if (s !== "") root.appendCombatLog("DIAG", s);
            }
        }
        stderr: SplitParser {
            onRead: function(line) {
                var s = String(line).trim();
                if (s !== "") root.appendCombatLog("DIAG-ERR", s);
            }
        }
    }

    onAutoClickerEnabledChanged: {
        appendCombatLog("CLICKER", "開關切換 -> " + (autoClickerEnabled ? "ON" : "OFF") + " (按鍵=" + clickerButtonCode + " --hold)");
        if (autoClickerEnabled) {
            autoClickerRunner.running = false;
            autoClickerRunner.running = true;
        } else {
            autoClickerRunner.running = false;
            clickerKillProc.running = false;
            clickerKillProc.running = true;
        }
        if (root.coordsLoaded) saveCoords();
    }

    onClickerButtonCodeChanged: {
        appendCombatLog("CLICKER", "切換連擊按鍵 -> " + clickerButtonCode);
        if (root.autoClickerEnabled) {
            clickerBtnWriter.command = ["sh", "-c", "printf '%s' " + JSON.stringify(root.clickerButtonCode) + " > /tmp/clicker_btn"];
            clickerBtnWriter.running = false;
            clickerBtnWriter.running = true;
        }
        if (root.coordsLoaded) saveCoords();
    }

    property string pendingBindReleaseKey: ""

    function releaseOrphanBareBinds(justRemovedKey) {
        root.pendingBindReleaseKey = root.normalizeSpamKey(justRemovedKey);
        hyprBindAuditProc.running = false;
        hyprBindAuditProc.running = true;
    }

    Process {
        id: hyprBindAuditProc
        command: ["sh", "-c", "hyprctl binds -j 2>/dev/null || echo '[]'"]
        stdout: StdioCollector {
            onStreamFinished: {
                var raw = text.trim();
                if (!raw || raw === "[]") return;
                try {
                    var binds = JSON.parse(raw);
                    if (!Array.isArray(binds)) return;
                    var toUnbind = [];
                    var seenUnbind = {};
                    var removedTarget = root.pendingBindReleaseKey;
                    for (var i = 0; i < binds.length; i++) {
                        var b = binds[i];
                        if (!b || b.modmask !== 0 || b.mouse) continue;
                        var sub = String(b.submap || "").trim();
                        if (sub !== "") continue;
                        var rawKey = String(b.key || "").trim();
                        var kc = parseInt(b.keycode, 10) || 0;
                        var norm = root.normalizeSpamKey(rawKey);
                        if (!norm && kc === 24) norm = "q";
                        var isTypingKey = /^[a-z0-9]$/.test(norm);
                        var isJustRemoved = (removedTarget !== "" && norm === removedTarget);
                        if (!isTypingKey && !isJustRemoved) continue;
                        if (root.autoQActive && root.hasSpamKey(norm)) continue;
                        var spec = rawKey !== "" ? rawKey : (kc > 0 ? ("code:" + kc) : norm);
                        if (!spec || seenUnbind[spec]) continue;
                        seenUnbind[spec] = true;
                        toUnbind.push({
                            "spec": spec,
                            "kc": kc,
                            "norm": norm,
                            "disp": String(b.dispatcher || ""),
                            "arg": String(b.arg || "")
                        });
                    }
                    if (toUnbind.length > 0) {
                        var cmds = [];
                        var checkKeys = [];
                        for (var j = 0; j < toUnbind.length; j++) {
                            var item = toUnbind[j];
                            root.appendCombatLog(
                                "QSPAM-UNBIND",
                                "🔓 偵測到 Hyprland 裸鍵攔截 [" + item.spec + "] (" + item.disp + " " + item.arg + ")，正在嘗試解除..."
                            );
                            var variants = [item.spec];
                            if (variants.indexOf(item.spec.toLowerCase()) === -1) variants.push(item.spec.toLowerCase());
                            if (variants.indexOf(item.spec.toUpperCase()) === -1) variants.push(item.spec.toUpperCase());
                            if (item.kc > 0 && variants.indexOf("code:" + item.kc) === -1) variants.push("code:" + item.kc);
                            for (var vi = 0; vi < variants.length; vi++) {
                                var v = variants[vi];
                                var luaCall = "hl.unbind(" + JSON.stringify(v) + ")";
                                cmds.push("hyprctl eval " + JSON.stringify(luaCall) + " >/dev/null 2>&1 || true");
                                cmds.push("hyprctl keyword unbind " + JSON.stringify("," + v) + " >/dev/null 2>&1 || true");
                                cmds.push("hyprctl keyword unbind " + JSON.stringify(", " + v) + " >/dev/null 2>&1 || true");
                            }
                            if (checkKeys.indexOf(item.norm) === -1) checkKeys.push(item.norm);
                        }
                        cmds.push(
                            "AFTER=$(hyprctl binds 2>/dev/null | awk 'BEGIN{m=-1;mo=0;s=\"\";k=\"\";d=\"\";a=\"\"} /^bind/{if(m==0&&mo==0&&s==\"\"&&(k!=\"\")) print k\"|\"d\"|\"a; m=-1;mo=0;s=\"\";k=\"\";d=\"\";a=\"\"} /^[[:space:]]*modmask:/{m=$2} /^[[:space:]]*mouse:/{mo=$2} /^[[:space:]]*submap:/{s=$2} /^[[:space:]]*key:/{k=$2} /^[[:space:]]*dispatcher:/{d=$2} /^[[:space:]]*arg:/{$1=\"\";sub(/^[[:space:]]+/,\"\");a=$0} END{if(m==0&&mo==0&&s==\"\"&&(k!=\"\")) print k\"|\"d\"|\"a}'); " +
                            "if [ -n \"$AFTER\" ]; then echo \"STILL|$AFTER\"; else echo 'CLEARED|OK'; fi"
                        );
                        cmds.push(
                            "grep -RnE '(^[[:space:]]*bind[a-z]*[[:space:]]*=[[:space:]]*,[[:space:]]*[a-zA-Z0-9:]+|hl\\.bind[[:space:]]*\\([[:space:]]*['\\''\"][[:space:]]*[a-zA-Z0-9:]+[[:space:]]*['\\''\"])' \"${XDG_CONFIG_HOME:-$HOME/.config}/hypr\" 2>/dev/null | head -n 8 || true"
                        );
                        hyprUnbindExecProc.command = ["sh", "-c", cmds.join("; ")];
                        hyprUnbindExecProc.running = false;
                        hyprUnbindExecProc.running = true;
                    }
                } catch(e) {
                    // ignore non-Hyprland environment
                }
            }
        }
    }

    Process {
        id: hyprUnbindExecProc
        stdout: SplitParser {
            onRead: function(line) {
                var s = String(line).trim();
                if (!s) return;
                if (s === "CLEARED|OK") {
                    root.appendCombatLog("QSPAM-UNBIND", "✅ 已確認 Hyprland 裸鍵綁定已清除，原生按鍵應已恢復");
                    return;
                }
                if (s.indexOf("STILL|") === 0) {
                    root.appendCombatLog("QSPAM-ERR", "⚠️ 動態解除後 Hyprland 仍保留裸鍵綁定（請至配置檔移除）: " + s.slice(6));
                    return;
                }
                root.appendCombatLog("HYPR-CONF", "⚠️ Hyprland 配置檔仍有裸鍵綁定（請刪除以免重載後再攔截）: " + s);
            }
        }
    }

    function stopQSpamNow() {
        root.qspamRestartPending = false;
        qspamRestartTimer.stop();
        autoQRunner.running = false;
        qspamKillProc.running = false;
        qspamKillProc.running = true;
    }

    function startQSpamProcessNow() {
        var cleanKeys = root.sanitizeSpamKeys(root.spamKeys);
        if (cleanKeys.length === 0) {
            root.appendCombatLog("QSPAM", "⚠️ 尚未設定連發按鍵，已暫停連發（點擊「+」即可自由設定按鍵）");
            stopQSpamNow();
            return;
        }
        var keysArg = cleanKeys.join(",");
        var emitFlag = root.qspamEmitFirst ? "--emit-first" : "--no-emit-first";

        autoQRunner.command = [
            "sh", "-c",
            "export PATH=\"$PATH:$HOME/.cargo/bin:/run/current-system/sw/bin:/etc/profiles/per-user/$USER/bin:$HOME/.nix-profile/bin\"; " +
            "pkill -x albion-qspam 2>/dev/null || true; " +
            "touch /tmp/q_spam_enabled && " +
            "BIN=''; " +
            "for cand in " + JSON.stringify(root.qspamWorkspaceBinPath) + " " + JSON.stringify(root.qspamRustBinPath) + " \"$HOME/.config/quickshell/rust/target/release/albion-qspam\" \"$HOME/.config/quickshell/rust/albion-qspam/target/release/albion-qspam\" " + JSON.stringify(root.qspamBinPath) + " \"$HOME/.config/quickshell/albion-qspam\"; do " +
            "  if [ -e \"$cand\" ]; then " +
            "    [ -x \"$cand\" ] || chmod +x \"$cand\" 2>/dev/null || true; " +
            "    if [ -x \"$cand\" ] && grep -qa 'no_grab_passthrough' \"$cand\" 2>/dev/null; then BIN=\"$cand\"; break; fi; " +
            "  fi; " +
            "done; " +
            "SRC=''; for s in " + JSON.stringify(root.qspamRustSrcPath) + " \"$HOME/.config/quickshell/rust/albion-qspam/src/main.rs\"; do if [ -f \"$s\" ]; then SRC=\"$s\"; break; fi; done; " +
            "TOML=''; for m in " + JSON.stringify(root.qspamRustManifestPath) + " \"$HOME/.config/quickshell/rust/albion-qspam/Cargo.toml\"; do if [ -f \"$m\" ]; then TOML=\"$m\"; break; fi; done; " +
            "if [ -n \"$SRC\" ] && [ -n \"$TOML\" ] && { [ -z \"$BIN\" ] || [ \"$SRC\" -nt \"$BIN\" ]; }; then " +
            "  if command -v cargo >/dev/null 2>&1; then " +
            "    echo 'INFO|building_qspam'; " +
            "    if cargo build --release --manifest-path \"$TOML\" >/tmp/albion_qspam_build.log 2>&1; then " +
            "      NEW_BIN=''; " +
            "      for nb in \"$(dirname \"$TOML\")/target/release/albion-qspam\" \"$(dirname \"$(dirname \"$TOML\")\")/target/release/albion-qspam\"; do " +
            "        if [ -x \"$nb\" ]; then NEW_BIN=\"$nb\"; break; fi; " +
            "      done; " +
            "      if [ -n \"$NEW_BIN\" ]; then " +
            "        BIN=\"$NEW_BIN\"; " +
            "        cp -f \"$NEW_BIN\" " + JSON.stringify(root.qspamBinPath) + " 2>/dev/null || true; " +
            "      fi; " +
            "    else " +
            "      echo \"ERR|cargo_build_failed:$(tail -n 1 /tmp/albion_qspam_build.log 2>/dev/null)\"; " +
            "    fi; " +
            "  fi; " +
            "fi; " +
            "if [ -n \"$BIN\" ]; then " +
            "  echo \"LAUNCH $BIN --flag /tmp/q_spam_enabled $2 --delay 180 --keys $1\"; " +
            "  exec \"$BIN\" --flag /tmp/q_spam_enabled \"$2\" --delay 180 --keys \"$1\" 2>&1; " +
            "fi; " +
            "echo 'ERR|no_rust_qspam_binary'; " +
            "exit 127",
            "_", keysArg, emitFlag
        ];
        autoQRunner.running = true;
    }

    function launchQSpam() {
        var cleanKeys = root.sanitizeSpamKeys(root.spamKeys);
        if (cleanKeys.length === 0) {
            stopQSpamNow();
            return;
        }
        if (autoQRunner.running) {
            root.qspamRestartPending = true;
            autoQRunner.running = false;
            qspamRestartTimer.restart();
            return;
        }
        root.qspamRestartPending = false;
        qspamRestartTimer.stop();
        startQSpamProcessNow();
    }

    Timer {
        id: qspamRestartTimer
        interval: 90
        repeat: false
        onTriggered: {
            if (!root.autoQActive || !root.qspamRestartPending) return;
            if (!autoQRunner.running) {
                root.qspamRestartPending = false;
                root.startQSpamProcessNow();
            } else {
                qspamRestartTimer.restart();
            }
        }
    }

    onAutoQActiveChanged: {
        appendCombatLog("QSPAM", "開關切換 -> " + (autoQActive ? "ON" : "OFF") + " (按鍵=" + (root.spamKeys.length > 0 ? root.spamKeys.join(",") : "空") + ")");
        if (autoQActive) {
            launchQSpam();
        } else {
            stopQSpamNow();
        }
        releaseOrphanBareBinds("");
        if (root.coordsLoaded) saveCoords();
    }

    Process { id: clickerBtnWriter }

    Process {
        id: clickerKillProc
        command: ["sh", "-c", "rm -f /tmp/clicker_enabled; pkill -x albion-clicker 2>/dev/null || true"]
    }

    Process {
        id: qspamKillProc
        command: ["sh", "-c", "rm -f /tmp/q_spam_enabled; pkill -x albion-qspam 2>/dev/null || true"]
    }

    Process {
        id: autoClickerRunner
        command: [
            "sh", "-c",
            "pkill -x albion-clicker 2>/dev/null || true; " +
            "printf '%s' " + JSON.stringify(root.clickerButtonCode) + " > /tmp/clicker_btn && " +
            "touch /tmp/clicker_enabled && " +
            "BIN=" + JSON.stringify(root.clickerBinPath) + "; " +
            "[ -x \"$BIN\" ] || BIN=\"$HOME/.config/quickshell/albion-clicker\"; " +
            "if [ ! -e \"$BIN\" ]; then echo \"ERR: binary not found at $BIN\" >&2; exit 127; fi; " +
            "if [ ! -x \"$BIN\" ]; then chmod +x \"$BIN\" 2>/dev/null || true; fi; " +
            "echo \"LAUNCH $BIN --hold (btn=" + root.clickerButtonCode + ")\"; " +
            "exec \"$BIN\" --hold 2>&1"
        ]
        onStarted: root.appendCombatLog("CLICKER", "albion-clicker --hold 已啟動 (/tmp/clicker_enabled 已建立)")
        onExited: function(code, status) {
            root.appendCombatLog("CLICKER", "進程退出 code=" + code + " status=" + status);
            if (root.autoClickerEnabled && code !== 0) {
                root.appendCombatLog("CLICKER", "⚠️ albion-clicker 異常退出，請查看上方日誌或點擊「🩺 診斷環境」");
            }
        }
        stdout: SplitParser {
            onRead: function(line) {
                var s = String(line).trim();
                if (s !== "") root.appendCombatLog("CLICKER-OUT", s);
            }
        }
        stderr: SplitParser {
            onRead: function(line) {
                var s = String(line).trim();
                if (s !== "") root.appendCombatLog("CLICKER-ERR", s);
            }
        }
    }

    Process {
        id: autoQRunner
        onStarted: root.appendCombatLog("QSPAM", "albion-qspam 已啟動 (keys=" + root.spamKeys.join(",") + ", emitFirst=" + root.qspamEmitFirst + ")")
        onExited: function(code, status) {
            root.appendCombatLog("QSPAM", "進程退出 code=" + code + " status=" + status);
            if (root.autoQActive && root.qspamRestartPending) {
                root.qspamRestartPending = false;
                qspamRestartTimer.stop();
                root.startQSpamProcessNow();
                return;
            }
            if (root.autoQActive && code !== 0) {
                root.appendCombatLog("QSPAM", "⚠️ albion-qspam 異常退出，請查看上方日誌或點擊「🩺 診斷環境」");
            }
        }
        stdout: SplitParser {
            onRead: function(line) {
                var s = String(line).trim();
                if (!s) return;
                if (s === "INFO|building_qspam") {
                    root.appendCombatLog("QSPAM", "⏳ 檢測到 albion-qspam 原始碼更新，正在自動編譯...");
                    return;
                }
                if (s === "ERR|no_rust_qspam_binary") {
                    root.appendCombatLog("QSPAM-ERR", "⚠️ 未找到新版 Rust 二進制 albion-qspam，請執行: cd ~/.config/quickshell/rust/albion-qspam && cargo build --release && cp target/release/albion-qspam ../../");
                    return;
                }
                root.appendCombatLog("QSPAM-OUT", s);
            }
        }
        stderr: SplitParser {
            onRead: function(line) {
                var s = String(line).trim();
                if (s !== "") root.appendCombatLog("QSPAM-ERR", s);
            }
        }
    }

    function normalizePtmKey(raw) {
        var k = String(raw || "").trim().toLowerCase();
        if (k === "caps" || k === "caps_lock") k = "capslock";
        if (k === "`") k = "grave";
        if (k === "spc") k = "space";
        if (k === "ret" || k === "return") k = "enter";
        if (k === "escape") k = "esc";
        if (k === "-") k = "minus";
        if (k === "=") k = "equal";
        if (k === "super" || k === "super_l" || k === "lmeta" || k === "meta" || k === "meta_l" || k === "win" || k === "lwin" || k === "mod4") k = "lsuper";
        if (k === "super_r" || k === "rmeta" || k === "meta_r" || k === "rwin") k = "rsuper";
        if (k === "mmiddle" || k === "middle") k = "mousemiddle";
        if (k === "mside" || k === "side") k = "mouse4";
        if (k === "mextra" || k === "extra") k = "mouse5";
        if (!/^([a-z0-9]|f([1-9]|1[0-2])|capslock|grave|tab|space|enter|esc|minus|equal|lshift|rshift|lctrl|rctrl|lalt|ralt|lsuper|rsuper|pause|scrolllock|insert|up|down|left|right|mousemiddle|mouse4|mouse5)$/.test(k)) {
            return "";
        }
        return k;
    }

    function setPtmKey(raw) {
        var k = normalizePtmKey(raw);
        if (!k) {
            appendCombatLog("PTM", "⚠️ 無效的 Push-to-Mute 鍵位: " + raw);
            return false;
        }
        if (root.ptmKey !== k) {
            root.ptmKey = k;
        } else if (root.ptmEnabled) {
            launchPtm();
        }
        return true;
    }

    function ptmMuteShellCmd(muted) {
        var v = muted ? "1" : "0";
        var p = muted ? "-m" : "-u";
        return "if command -v wpctl >/dev/null 2>&1; then " +
               "wpctl set-mute @DEFAULT_AUDIO_SOURCE@ " + v + " 2>/dev/null || true; " +
               "for id in $(wpctl status 2>/dev/null | awk '/^Audio/{a=1} /^Video|^Settings/{a=0} a && /Sources:/{f=1;next} f && /(Filters|Streams|Sinks|Endpoints):/{f=0} f{for(i=1;i<=NF;i++) if($i ~ /^[0-9]+\\.$/){sub(/\\.$/,\"\",$i); print $i; break}}'); do " +
               "wpctl set-mute \"$id\" " + v + " 2>/dev/null || true; " +
               "done; fi; " +
               "if command -v pactl >/dev/null 2>&1; then " +
               "pactl set-source-mute @DEFAULT_SOURCE@ " + v + " 2>/dev/null || true; " +
               "for s in $(pactl list short sources 2>/dev/null | awk '$2 !~ /\\.monitor$/ {print $1}'); do " +
               "pactl set-source-mute \"$s\" " + v + " 2>/dev/null || true; " +
               "done; fi; " +
               "if ! command -v wpctl >/dev/null 2>&1 && ! command -v pactl >/dev/null 2>&1 && command -v pamixer >/dev/null 2>&1; then " +
               "pamixer --default-source " + p + " 2>/dev/null || true; fi";
    }

    function ptmUnmuteNow() {
        var hadLock = root.ptmLockedMuted;
        root.ptmMuted = false;
        root.ptmLockedMuted = false;
        if (root.ptmEnabled && (root.ptmToggleMode || hadLock)) {
            launchPtm();
            return;
        }
        ptmUnmuteProc.command = ["sh", "-c", root.ptmMuteShellCmd(false)];
        ptmUnmuteProc.running = false;
        ptmUnmuteProc.running = true;
    }

    function testPtmAudioMute() {
        if (ptmTestMuteProc.running) return;
        root.ptmMuted = true;
        ptmTestMuteProc.command = [
            "sh", "-c",
            root.ptmMuteShellCmd(true) + "; " +
            "echo \"TEST|MUTED|$(wpctl get-volume @DEFAULT_AUDIO_SOURCE@ 2>/dev/null || pactl get-source-mute @DEFAULT_SOURCE@ 2>/dev/null || echo ok)\"; " +
            "sleep 1.2; " +
            root.ptmMuteShellCmd(false) + "; " +
            "echo \"TEST|LIVE|$(wpctl get-volume @DEFAULT_AUDIO_SOURCE@ 2>/dev/null || pactl get-source-mute @DEFAULT_SOURCE@ 2>/dev/null || echo ok)\""
        ];
        ptmTestMuteProc.running = true;
    }

    function startPtmProcessNow() {
        var k = root.normalizePtmKey(root.ptmKey) || "v";
        var modeArg = root.ptmToggleMode ? "--toggle" : "--hold";
        var modeLabel = root.ptmToggleMode ? "toggle" : "hold";
        var extraFlags = "";
        if (root.ptmComboShift) extraFlags += " --combo-shift";
        if (root.ptmComboCtrl) extraFlags += " --combo-ctrl";
        if (root.ptmComboAlt) extraFlags += " --combo-alt";
        root.ptmMuted = false;
        root.ptmLockedMuted = false;

        ptmRunner.command = [
            "sh", "-c",
            "export PATH=\"$PATH:$HOME/.cargo/bin:/run/current-system/sw/bin:/etc/profiles/per-user/$USER/bin:$HOME/.nix-profile/bin\"; " +
            "pkill -x albion-ptm 2>/dev/null || true; " +
            "BIN=''; " +
            "for cand in " + JSON.stringify(root.ptmWorkspaceBinPath) + " " + JSON.stringify(root.ptmRustBinPath) + " \"$HOME/.config/quickshell/rust/target/release/albion-ptm\" \"$HOME/.config/quickshell/rust/albion-ptm/target/release/albion-ptm\" " + JSON.stringify(root.ptmBinPath) + " \"$HOME/.config/quickshell/albion-ptm\"; do " +
            "  if [ -e \"$cand\" ]; then " +
            "    [ -x \"$cand\" ] || chmod +x \"$cand\" 2>/dev/null || true; " +
            "    if [ -x \"$cand\" ]; then BIN=\"$cand\"; break; fi; " +
            "  fi; " +
            "done; " +
            "SRC=''; for s in " + JSON.stringify(root.ptmRustSrcPath) + " \"$HOME/.config/quickshell/rust/albion-ptm/src/main.rs\"; do if [ -f \"$s\" ]; then SRC=\"$s\"; break; fi; done; " +
            "TOML=''; for m in " + JSON.stringify(root.ptmRustManifestPath) + " \"$HOME/.config/quickshell/rust/albion-ptm/Cargo.toml\"; do if [ -f \"$m\" ]; then TOML=\"$m\"; break; fi; done; " +
            "if [ -n \"$SRC\" ] && [ -n \"$TOML\" ] && { [ -z \"$BIN\" ] || [ \"$SRC\" -nt \"$BIN\" ]; }; then " +
            "  if command -v cargo >/dev/null 2>&1; then " +
            "    echo 'INFO|building_ptm'; " +
            "    if cargo build --release --manifest-path \"$TOML\" >/tmp/albion_ptm_build.log 2>&1; then " +
            "      NEW_BIN=''; " +
            "      for nb in \"$(dirname \"$TOML\")/target/release/albion-ptm\" \"$(dirname \"$(dirname \"$TOML\")\")/target/release/albion-ptm\"; do " +
            "        if [ -x \"$nb\" ]; then NEW_BIN=\"$nb\"; break; fi; " +
            "      done; " +
            "      if [ -n \"$NEW_BIN\" ]; then " +
            "        BIN=\"$NEW_BIN\"; " +
            "        cp -f \"$NEW_BIN\" " + JSON.stringify(root.ptmBinPath) + " 2>/dev/null || true; " +
            "      fi; " +
            "    else " +
            "      echo \"ERR|cargo_build_failed:$(tail -n 1 /tmp/albion_ptm_build.log 2>/dev/null)\"; " +
            "    fi; " +
            "  fi; " +
            "fi; " +
            "if [ -n \"$BIN\" ]; then exec \"$BIN\" --key \"$1\" \"$2\"" + extraFlags + " 2>&1; fi; " +
            "echo 'ERR|no_rust_ptm_binary'; " +
            "exit 127",
            "_", k, modeArg
        ];
        root.appendCombatLog("PTM", "啟動 Rust Push-to-Mute (key=" + k + ", mode=" + modeLabel + ", combo=" + (root.ptmComboPrefix() || "none") + ")");
        ptmRunner.running = true;
    }

    function launchPtm() {
        root.ptmMuted = false;
        root.ptmLockedMuted = false;
        if (ptmRunner.running) {
            root.ptmRestartPending = true;
            ptmRunner.running = false;
            ptmRestartTimer.restart();
            return;
        }
        root.ptmRestartPending = false;
        ptmRestartTimer.stop();
        startPtmProcessNow();
    }

    Timer {
        id: ptmRestartTimer
        interval: 90
        repeat: false
        onTriggered: {
            if (!root.ptmEnabled || !root.ptmRestartPending) return;
            if (!ptmRunner.running) {
                root.ptmRestartPending = false;
                root.startPtmProcessNow();
            } else {
                ptmRestartTimer.restart();
            }
        }
    }

    Process {
        id: ptmStopOnlyProc
        command: ["sh", "-c", "pkill -x albion-ptm 2>/dev/null || true"]
    }

    Process {
        id: ptmUnmuteProc
    }

    Process {
        id: ptmTestMuteProc
        stdout: SplitParser {
            onRead: function(line) {
                var s = String(line).trim();
                if (!s) return;
                root.appendCombatLog("PTM-TEST", s);
                if (s.indexOf("TEST|MUTED|") === 0) {
                    root.ptmMuted = true;
                    root.ptmBackendInfo = s;
                } else if (s.indexOf("TEST|LIVE|") === 0) {
                    root.ptmMuted = false;
                    root.ptmBackendInfo = s;
                }
            }
        }
        onExited: function() {
            if (!ptmRunner.running) root.ptmMuted = false;
        }
    }

    Process {
        id: ptmKillProc
        command: ["sh", "-c", "pkill -x albion-ptm 2>/dev/null || true; " + root.ptmMuteShellCmd(false)]
    }

    Process {
        id: ptmRunner
        onExited: function(code, status) {
            root.ptmMuted = false;
            root.ptmLockedMuted = false;
            root.appendCombatLog("PTM", "Push-to-Mute 進程退出 code=" + code + " status=" + status);
            if (root.ptmEnabled && root.ptmRestartPending) {
                root.ptmRestartPending = false;
                ptmRestartTimer.stop();
                root.startPtmProcessNow();
                return;
            }
            if (!root.ptmEnabled) {
                root.ptmUnmuteNow();
            } else if (code !== 0) {
                root.ptmLastError = "進程異常退出 code=" + code;
            }
        }
        stdout: SplitParser {
            onRead: function(line) {
                var s = String(line).trim();
                if (!s) return;
                if (s === "STATE|LOCKED") {
                    root.ptmLockedMuted = true;
                    root.ptmMuted = true;
                    root.updatePtmOsd();
                } else if (s === "STATE|TEMP_LIVE") {
                    root.ptmLockedMuted = true;
                    root.ptmMuted = false;
                    root.updatePtmOsd();
                } else if (s === "STATE|MUTED") {
                    root.ptmLockedMuted = false;
                    root.ptmMuted = true;
                    root.updatePtmOsd();
                } else if (s === "STATE|LIVE") {
                    root.ptmLockedMuted = false;
                    root.ptmMuted = false;
                    root.updatePtmOsd();
                } else if (s === "INFO|building_ptm") {
                    root.ptmBackendInfo = "⏳ 正在自動編譯新版 albion-ptm...";
                    root.appendCombatLog("PTM", "檢測到原始碼更新，正在自動 cargo build --release...");
                } else if (s.indexOf("READY|") === 0) {
                    if ((root.ptmComboShift || root.ptmComboCtrl || root.ptmComboAlt) && s.indexOf("|combo=") === -1) {
                        root.ptmLastError = "舊版 albion-ptm 不支援組合鍵，請在 rust/albion-ptm 執行 cargo build --release";
                        root.appendCombatLog("PTM-ERR", "⚠️ 舊版二進制忽略組合鍵: " + s);
                    } else {
                        root.ptmLastError = "";
                    }
                    root.ptmBackendInfo = s;
                    root.appendCombatLog("PTM", "就緒: " + s);
                } else if (s === "ERR|no_rust_ptm_binary") {
                    root.ptmLastError = "未編譯 albion-ptm (請在 rust/albion-ptm 執行 cargo build --release)";
                    root.appendCombatLog("PTM-ERR", "⚠️ 未找到 Rust 二進制 albion-ptm，請執行: cd ~/.config/quickshell/rust/albion-ptm && cargo build --release && cp target/release/albion-ptm ../../");
                } else if (s.indexOf("ERR|") === 0) {
                    root.ptmLastError = s;
                    root.appendCombatLog("PTM-ERR", s);
                }
            }
        }
        stderr: SplitParser {
            onRead: function(line) {
                var s = String(line).trim();
                if (s !== "") {
                    root.ptmLastError = s;
                    root.appendCombatLog("PTM-ERR", s);
                }
            }
        }
    }

    // 智慧遊戲 / 手柄 / GPU 3D (OpenGL / Vulkan) 防休眠守衛
    Process {
        id: gameGuardRunner
        running: root.gameSleepGuardEnabled && root.coordsLoaded
        command: [
            "sh", "-c",
            "export PATH=\"$PATH:$HOME/.cargo/bin:/run/current-system/sw/bin:/etc/profiles/per-user/$USER/bin:$HOME/.nix-profile/bin\"; " +
            "pkill -x albion-gameguard 2>/dev/null || true; " +
            "BIN=''; " +
            "for cand in " + JSON.stringify(root.gameGuardRustBinPath) + " " + JSON.stringify(root.gameGuardWorkspaceBinPath) + " \"$HOME/.config/quickshell/rust/albion-gameguard/target/release/albion-gameguard\" \"$HOME/.config/quickshell/rust/target/release/albion-gameguard\" " + JSON.stringify(root.gameGuardBinPath) + " \"$HOME/.config/quickshell/albion-gameguard\"; do " +
            "  if [ -e \"$cand\" ]; then " +
            "    [ -x \"$cand\" ] || chmod +x \"$cand\" 2>/dev/null || true; " +
            "    if [ -x \"$cand\" ]; then BIN=\"$cand\"; break; fi; " +
            "  fi; " +
            "done; " +
            "SRC=''; for s in " + JSON.stringify(root.gameGuardRustSrcPath) + " \"$HOME/.config/quickshell/rust/albion-gameguard/src/main.rs\"; do if [ -f \"$s\" ]; then SRC=\"$s\"; break; fi; done; " +
            "TOML=''; for m in " + JSON.stringify(root.gameGuardRustManifestPath) + " \"$HOME/.config/quickshell/rust/albion-gameguard/Cargo.toml\"; do if [ -f \"$m\" ]; then TOML=\"$m\"; break; fi; done; " +
            "if [ -n \"$SRC\" ] && [ -n \"$TOML\" ] && { [ -z \"$BIN\" ] || [ \"$SRC\" -nt \"$BIN\" ]; }; then " +
            "  if command -v cargo >/dev/null 2>&1; then " +
            "    echo 'INFO|building_gameguard'; " +
            "    if cargo build --release --manifest-path \"$TOML\" >/tmp/albion_gameguard_build.log 2>&1; then " +
            "      NEW_BIN=''; " +
            "      for nb in \"$(dirname \"$TOML\")/target/release/albion-gameguard\" \"$(dirname \"$(dirname \"$TOML\")\")/target/release/albion-gameguard\"; do " +
            "        if [ -x \"$nb\" ]; then NEW_BIN=\"$nb\"; break; fi; " +
            "      done; " +
            "      if [ -n \"$NEW_BIN\" ]; then " +
            "        BIN=\"$NEW_BIN\"; " +
            "        cp -f \"$NEW_BIN\" " + JSON.stringify(root.gameGuardBinPath) + " 2>/dev/null || true; " +
            "      fi; " +
            "    else " +
            "      echo \"ERR|cargo_build_failed:$(tail -n 1 /tmp/albion_gameguard_build.log 2>/dev/null)\"; " +
            "    fi; " +
            "  fi; " +
            "fi; " +
            "if [ -n \"$BIN\" ]; then exec \"$BIN\" 2>&1; fi; " +
            "echo 'ERR|no_rust_gameguard_binary'; " +
            "exit 127"
        ]
        onStarted: {
            root.gameGuardUsingFallback = false;
            root.appendCombatLog("GAMEGUARD", "albion-gameguard 已啟動（監控手柄 evdev + GPU 3D + OpenGL/Vulkan + GameMode）");
        }
        onExited: function(code, status) {
            if (!root.gameSleepGuardEnabled) {
                root.resetGameGuardState();
                return;
            }
            root.appendCombatLog("GAMEGUARD", "albion-gameguard 退出 code=" + code + " status=" + status + "，啟用輕量回退探針");
            root.gameGuardUsingFallback = true;
            if (!gameGuardFallbackProc.running) gameGuardFallbackProc.running = true;
        }
        stdout: SplitParser {
            onRead: function(line) {
                var s = String(line).trim();
                if (!s) return;
                if (s === "INFO|building_gameguard") {
                    root.appendCombatLog("GAMEGUARD", "⏳ 正在自動編譯 albion-gameguard...");
                    return;
                }
                if (s === "ERR|no_rust_gameguard_binary") {
                    root.appendCombatLog("GAMEGUARD", "未找到 albion-gameguard 二進制，已切換輕量 GPU/遊戲回退探測（可執行 deploy.sh 啟用完整手柄監控）");
                    root.gameGuardUsingFallback = true;
                    return;
                }
                if (s.indexOf("ERR|") === 0) {
                    root.appendCombatLog("GAMEGUARD-ERR", s);
                    return;
                }
                if (s.indexOf("STATE|") === 0) {
                    // STATE|any|pad_active|pad_name|pad_age_s|gpu_pct|gpu_active|game_active|game_name|game_api|gamemode|pad_count
                    var p = s.split("|");
                    if (p.length >= 12) {
                        var padOn = p[2] === "1";
                        var padNm = p[3] || "手柄控制器";
                        var padAge = parseInt(p[4], 10) || 0;
                        root.hasGamepadBlocker = padOn;
                        root.gamepadBlockerText = padOn
                            ? (padNm + (padAge > 0 ? (" · " + padAge + "s前操作 (15s保持)") : " · 實時輸入中"))
                            : "";
                        root.gpuUsagePercent = Math.max(0, Math.min(100, parseInt(p[5], 10) || 0));
                        root.hasGpuBlocker = p[6] === "1";
                        root.hasGameProcessBlocker = p[7] === "1";
                        root.gameProcessBlockerText = p[8] || "";
                        root.gameProcessApi = p[9] || "";
                        root.hasGameModeBlocker = p[10] === "1";
                        root.gamepadConnectedCount = parseInt(p[11], 10) || 0;
                    }
                }
            }
        }
        stderr: SplitParser {
            onRead: function(line) {
                var s = String(line).trim();
                if (s !== "") root.appendCombatLog("GAMEGUARD-ERR", s);
            }
        }
    }

    // 輕量回退探測：當系統未編譯 albion-gameguard 時，仍檢測 GPU 使用率、GameMode 與遊戲視窗/進程
    Timer {
        interval: 3000
        running: root.gameSleepGuardEnabled && root.gameGuardUsingFallback && !gameGuardRunner.running
        repeat: true
        onTriggered: {
            if (!gameGuardFallbackProc.running) gameGuardFallbackProc.running = true;
        }
    }

    Process {
        id: gameGuardFallbackProc
        command: [
            "sh", "-c",
            "GPU=0; " +
            "for f in /sys/class/drm/card*/device/gpu_busy_percent; do " +
            "  [ -r \"$f\" ] && v=$(cat \"$f\" 2>/dev/null | tr -dc '0-9') && [ -n \"$v\" ] && [ \"$v\" -gt \"$GPU\" ] && GPU=$v; " +
            "done; " +
            "if [ \"$GPU\" -eq 0 ] && command -v nvidia-smi >/dev/null 2>&1; then " +
            "  nv=$(nvidia-smi --query-gpu=utilization.gpu --format=csv,noheader,nounits 2>/dev/null | head -n1 | tr -dc '0-9'); " +
            "  [ -n \"$nv\" ] && GPU=$nv; " +
            "fi; " +
            "GM=0; if command -v gamemoded >/dev/null 2>&1 && gamemoded -s 2>/dev/null | grep -q 'is active'; then GM=1; fi; " +
            "CLS=''; FS=0; PID=''; " +
            "if command -v hyprctl >/dev/null 2>&1; then " +
            "  AW=$(hyprctl activewindow 2>/dev/null || true); " +
            "  CLS=$(printf '%s\\n' \"$AW\" | awk -F'class: ' '/^[[:space:]]*class:/{print $2; exit}'); " +
            "  FS=$(printf '%s\\n' \"$AW\" | awk -F'fullscreen: ' '/^[[:space:]]*fullscreen:/{print $2+0; exit}'); " +
            "  PID=$(printf '%s\\n' \"$AW\" | awk -F'pid: ' '/^[[:space:]]*pid:/{print $2+0; exit}'); " +
            "fi; " +
            "GNAME=''; " +
            "if [ -n \"$PID\" ] && [ -r \"/proc/$PID/maps\" ]; then " +
            "  if grep -qE 'libvulkan|dxvk|vkd3d|d3d11\\.dll|d3d12\\.dll|libGL\\.so' \"/proc/$PID/maps\" 2>/dev/null; then " +
            "    low=$(printf '%s' \"$CLS\" | tr '[:upper:]' '[:lower:]'); " +
            "    case \"$low\" in firefox*|chrom*|google-chrome*|brave*|zen*|obsidian*|code*|discord*|kitty|alacritty|foot|wezterm|ghostty|quickshell) ;; " +
            "      *) [ \"$FS\" -gt 0 ] || case \"$low\" in steam_app_*|gamescope|*.exe) true ;; *) [ \"$GPU\" -ge 15 ] ;; esac && GNAME=\"$CLS\" ;; " +
            "    esac; " +
            "  fi; " +
            "fi; " +
            "echo \"FALLBACK|$GPU|$GM|$GNAME\""
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                if (!root.gameSleepGuardEnabled || gameGuardRunner.running) return;
                var parts = text.trim().split("|");
                if (parts[0] === "FALLBACK" && parts.length >= 4) {
                    var gpuPct = Math.max(0, Math.min(100, parseInt(parts[1], 10) || 0));
                    var gm = parts[2] === "1";
                    var gname = parts[3] || "";
                    root.gpuUsagePercent = gpuPct;
                    root.hasGpuBlocker = gpuPct >= 20;
                    root.hasGameModeBlocker = gm;
                    root.hasGameProcessBlocker = gname !== "";
                    root.gameProcessBlockerText = gname;
                    root.gameProcessApi = gname !== "" ? "3D/Game" : "";
                    root.hasGamepadBlocker = false;
                    root.gamepadBlockerText = "";
                }
            }
        }
    }

    Process {
        id: scriptRunner
        function run(cmdStr) {
            command = ["sh", "-c", cmdStr];
            running = false;
            running = true;
        }
    }

    Process {
        id: clipboardWriter
        function copy(text) {
            command = ["sh", "-c", "printf '%s' " + JSON.stringify(String(text)) + " | wl-copy 2>/dev/null || true"];
            running = false;
            running = true;
        }
    }

    Process {
        id: clipboardReader
        property string pendingGroup: ""
        property int pendingIndex: -1
        command: ["sh", "-c", "wl-paste -n 2>/dev/null || true"]
        stdout: SplitParser {
            onRead: function(line) {
                var m = String(line).match(/(\d{1,4})\s*[,\s]\s*(\d{1,4})/);
                if (m && clipboardReader.pendingGroup !== "" && clipboardReader.pendingIndex >= 0) {
                    var px = Math.min(9999, parseInt(m[1], 10));
                    var py = Math.min(9999, parseInt(m[2], 10));
                    root.copiedCoord = { "x": px, "y": py, "btn": "0xC0" };
                    root.updatePoint(clipboardReader.pendingGroup, clipboardReader.pendingIndex, px, py, null);
                    soundPlayer.play(theme.soundClick);
                }
                clipboardReader.pendingGroup = "";
                clipboardReader.pendingIndex = -1;
            }
        }
    }

    onClickRecordEnabledChanged: {
        appendCombatLog("RECORDER", "全局鼠標坐標錄製開關 -> " + (clickRecordEnabled ? "ON (全屏點擊監聽中)" : "OFF (已停止，0性能開銷)"));
    }

    Process {
        id: clickRecorderProc
        running: root.clickRecordEnabled
        command: [
            "sh", "-c",
            "export PATH=\"$PATH:/run/current-system/sw/bin:/etc/profiles/per-user/$USER/bin:$HOME/.nix-profile/bin\"; " +
            "pkill -x albion-recorder 2>/dev/null || true; " +
            "BIN=''; " +
            "for cand in " + JSON.stringify(root.recorderWorkspaceBinPath) + " " + JSON.stringify(root.recorderRustBinPath) + " \"$HOME/.config/quickshell/rust/target/release/albion-recorder\" \"$HOME/.config/quickshell/rust/albion-recorder/target/release/albion-recorder\" " + JSON.stringify(root.recorderBinPath) + " \"$HOME/.config/quickshell/albion-recorder\"; do " +
            "  if [ -e \"$cand\" ]; then " +
            "    [ -x \"$cand\" ] || chmod +x \"$cand\" 2>/dev/null || true; " +
            "    if [ -x \"$cand\" ]; then BIN=\"$cand\"; break; fi; " +
            "  fi; " +
            "done; " +
            "if [ -n \"$BIN\" ]; then exec \"$BIN\" 2>&1; fi; " +
            "echo 'ERR|no_rust_recorder_binary'; " +
            "exit 127"
        ]
        stdout: SplitParser {
            onRead: function(line) {
                var s = String(line).trim();
                if (!s) return;
                var parts = s.split("|");
                if (parts[0] === "ERR") {
                    if (parts[1] === "no_rust_recorder_binary") {
                        root.appendCombatLog("RECORDER-ERR", "⚠️ 未找到 Rust 二進制 albion-recorder，請執行: cd ~/.config/quickshell/rust/albion-recorder && cargo build --release && cp target/release/albion-recorder ../../");
                    } else {
                        root.appendCombatLog("RECORDER-ERR", "無法讀取 /dev/input/event*，請改用「🎯 全屏取點」或確認用戶在 input 組");
                    }
                    root.clickRecordEnabled = false;
                    return;
                }
                if (parts.length >= 4) {
                    var px = parseInt(parts[0], 10) || 0;
                    var py = parseInt(parts[1], 10) || 0;
                    var btn = parts[2] || "0xC0";
                    var cls = parts[3] || "Desktop";
                    var title = parts[4] || "";
                    var addr = parts[5] || "0x0";
                    root.recordRecentClick(px, py, btn, cls);
                    if (centerInspect) {
                        centerInspect.pushHandleHistory("CLICK", cls, title, addr, px, py);
                    }
                }
            }
        }
        stderr: SplitParser {
            onRead: function(line) {
                var s = String(line).trim();
                if (s !== "") root.appendCombatLog("RECORDER-ERR", s);
            }
        }
    }

    Process {
        id: pickCoordProc
        property string pendingBtn: "0xC0"
        command: ["sh", "-c", "CUR=$(hyprctl cursorpos 2>/dev/null); echo \"$CUR\""]
        stdout: StdioCollector {
            onStreamFinished: {
                var parts = text.trim().split(",");
                if (parts.length >= 2) {
                    var px = parseInt(parts[0].trim(), 10) || 0;
                    var py = parseInt(parts[1].trim(), 10) || 0;
                    var btn = pickCoordProc.pendingBtn || "0xC0";
                    root.recordRecentClick(px, py, btn, "全屏取點 (" + root.liveClass + ")");
                    root.copiedCoord = { "x": px, "y": py, "btn": btn };
                    clipboardWriter.copy(px + ", " + py);
                    soundPlayer.play(theme.soundClick);
                    if (centerInspect) {
                        centerInspect.pushHandleHistory("CLICK", root.liveClass, "全屏取點 (" + btn + ")", root.liveAddr, px, py);
                    }
                }
            }
        }
    }

    // ========================================================
    // 音頻、音效、Wi-Fi、輸入法與 Hyprland 遙測守護
    // ========================================================
    Process {
        id: soundPlayer
        function play(soundName) {
            if (!soundName) return;
            command = ["canberra-gtk-play", "-i", soundName, "-V", theme.soundVolume];
            running = false;
            running = true;
        }
    }

    function playAlarmSound() {
        var f = String(root.alarmSoundFile || "").trim();
        if (f.indexOf("file://") === 0) {
            try { f = decodeURIComponent(f.slice(7)); } catch(e) { f = f.slice(7); }
        }
        if (f === "") {
            soundPlayer.play(theme.soundAlarm);
            return;
        }
        alarmAudioProc.command = [
            "sh", "-c",
            "export PATH=\"$PATH:/run/current-system/sw/bin:/etc/profiles/per-user/$USER/bin:$HOME/.nix-profile/bin\"; " +
            "F=" + JSON.stringify(f) + "; " +
            "case \"$F\" in \"~/\"*) F=\"$HOME/${F#~/}\" ;; esac; " +
            "if [ -f \"$F\" ]; then " +
            "  if command -v mpv >/dev/null 2>&1; then exec mpv --no-video --really-quiet \"$F\"; " +
            "  elif command -v ffplay >/dev/null 2>&1; then exec ffplay -nodisp -autoexit -loglevel quiet \"$F\"; " +
            "  elif command -v pw-play >/dev/null 2>&1; then exec pw-play \"$F\"; " +
            "  elif command -v paplay >/dev/null 2>&1; then exec paplay \"$F\"; " +
            "  else exec canberra-gtk-play -f \"$F\" -V " + JSON.stringify(theme.soundVolume) + "; fi; " +
            "else " +
            "  exec canberra-gtk-play -i " + JSON.stringify(theme.soundAlarm) + " -V " + JSON.stringify(theme.soundVolume) + "; " +
            "fi"
        ];
        alarmAudioProc.running = false;
        alarmAudioProc.running = true;
    }

    function stopAlarmSound() {
        alarmAudioProc.running = false;
    }

    function openAlarmFileBrowser(startDir) {
        root.alarmBrowserOpen = true;
        browseAlarmDir(startDir !== undefined ? startDir : root.alarmBrowserDir);
    }

    function closeAlarmFileBrowser() {
        root.alarmBrowserOpen = false;
    }

    function browseAlarmDir(dirPath) {
        var target = String(dirPath || "").trim();
        var saved = String(root.alarmSoundFile || "").trim();
        if (saved.indexOf("file://") === 0) {
            try { saved = decodeURIComponent(saved.slice(7)); } catch(e) { saved = saved.slice(7); }
        }
        var showAllArg = root.alarmBrowserShowAll ? "1" : "0";
        var shScript = [
            "REQ=\"$1\"; SAVED=\"$2\"; SHOW_ALL=\"$3\"",
            "case \"$REQ\" in \"~\") REQ=\"$HOME\" ;; \"~/\"*) REQ=\"$HOME/${REQ#~/}\" ;; esac",
            "case \"$SAVED\" in \"~\") SAVED=\"$HOME\" ;; \"~/\"*) SAVED=\"$HOME/${SAVED#~/}\" ;; esac",
            "D=\"$REQ\"",
            "if [ -z \"$D\" ] || [ ! -d \"$D\" ]; then",
            "  SDIR=\"\"",
            "  case \"$SAVED\" in */*) SDIR=\"${SAVED%/*}\"; [ -z \"$SDIR\" ] && SDIR=\"/\" ;; esac",
            "  if [ -n \"$SDIR\" ] && [ -d \"$SDIR\" ]; then D=\"$SDIR\"",
            "  elif [ -d \"$HOME/Music\" ]; then D=\"$HOME/Music\"",
            "  elif [ -d \"$HOME/音樂\" ]; then D=\"$HOME/音樂\"",
            "  elif [ -d \"$HOME/Downloads\" ]; then D=\"$HOME/Downloads\"",
            "  elif [ -d \"$HOME/下載\" ]; then D=\"$HOME/下載\"",
            "  else D=\"$HOME\"; fi",
            "fi",
            "D=$(CDPATH= cd -- \"$D\" 2>/dev/null && pwd -P || printf '%s' \"$HOME\")",
            "if [ \"$D\" = \"/\" ]; then PARENT=\"/\"; PREFIX=\"\"; else PARENT=\"${D%/*}\"; [ -z \"$PARENT\" ] && PARENT=\"/\"; PREFIX=\"$D\"; fi",
            "MUSIC=\"$HOME\"; if [ -d \"$HOME/Music\" ]; then MUSIC=\"$HOME/Music\"; elif [ -d \"$HOME/音樂\" ]; then MUSIC=\"$HOME/音樂\"; fi",
            "DL=\"$HOME\"; if [ -d \"$HOME/Downloads\" ]; then DL=\"$HOME/Downloads\"; elif [ -d \"$HOME/下載\" ]; then DL=\"$HOME/下載\"; fi",
            "printf 'DIR\\t%s\\n' \"$D\"",
            "printf 'PARENT\\t%s\\n' \"$PARENT\"",
            "printf 'HOME\\t%s\\n' \"$HOME\"",
            "printf 'MUSIC\\t%s\\n' \"$MUSIC\"",
            "printf 'DOWNLOADS\\t%s\\n' \"$DL\"",
            "CNT=0",
            "for p in \"$PREFIX\"/*; do",
            "  [ -e \"$p\" ] || continue",
            "  [ -d \"$p\" ] || continue",
            "  nm=\"${p##*/}\"",
            "  printf 'D\\t%s\\t%s\\n' \"$nm\" \"$p\"",
            "  CNT=$((CNT + 1))",
            "  [ $CNT -ge 200 ] && break",
            "done",
            "for p in \"$PREFIX\"/*; do",
            "  [ $CNT -ge 240 ] && break",
            "  [ -e \"$p\" ] || continue",
            "  [ -f \"$p\" ] || continue",
            "  nm=\"${p##*/}\"",
            "  if [ \"$SHOW_ALL\" = \"1\" ]; then",
            "    printf 'F\\t%s\\t%s\\n' \"$nm\" \"$p\"",
            "    CNT=$((CNT + 1))",
            "  else",
            "    case \"$nm\" in",
            "      *.[mM][pP]3|*.[wW][aA][vV]|*.[oO][gG][gG]|*.[fF][lL][aA][cC]|*.[mM]4[aA]|*.[oO][pP][uU][sS]|*.[aA][aA][cC]|*.[wW][mM][aA]|*.[wW][eE][bB][mM])",
            "        printf 'F\\t%s\\t%s\\n' \"$nm\" \"$p\"",
            "        CNT=$((CNT + 1))",
            "        ;;",
            "    esac",
            "  fi",
            "done"
        ].join("\n");
        root.alarmBrowserLoading = true;
        alarmDirListProc.command = ["sh", "-c", shScript, "_", target, saved, showAllArg];
        alarmDirListProc.running = false;
        alarmDirListProc.running = true;
    }

    function pickAlarmSoundFile() {
        if (root.alarmBrowserOpen) {
            root.closeAlarmFileBrowser();
            return;
        }
        if (alarmPickerProc.running) return;
        root.alarmPickerGotFile = false;
        root.alarmPickerFallbackSent = false;
        root.alarmPickerStartedAt = Date.now();
        root.alarmPickerRestoreInspect = false;
        alarmPickerProc.running = true;
    }

    Process {
        id: alarmAudioProc
    }

    Process {
        id: alarmDirListProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.alarmBrowserLoading = false;
                var lines = String(text || "").split("\n");
                var entries = [];
                for (var i = 0; i < lines.length; i++) {
                    var ln = lines[i];
                    if (!ln) continue;
                    var parts = ln.split("\t");
                    var tag = parts[0];
                    if (tag === "DIR" && parts.length >= 2) root.alarmBrowserDir = parts[1];
                    else if (tag === "PARENT" && parts.length >= 2) root.alarmBrowserParent = parts[1];
                    else if (tag === "HOME" && parts.length >= 2) root.alarmBrowserHome = parts[1];
                    else if (tag === "MUSIC" && parts.length >= 2) root.alarmBrowserMusic = parts[1];
                    else if (tag === "DOWNLOADS" && parts.length >= 2) root.alarmBrowserDownloads = parts[1];
                    else if (tag === "D" && parts.length >= 3) {
                        entries.push({ "name": parts[1], "path": parts.slice(2).join("\t"), "isDir": true });
                    } else if (tag === "F" && parts.length >= 3) {
                        entries.push({ "name": parts[1], "path": parts.slice(2).join("\t"), "isDir": false });
                    }
                }
                root.alarmBrowserEntries = entries;
            }
        }
        stderr: SplitParser {
            onRead: function(line) {
                var s = String(line).trim();
                if (s !== "") root.appendCombatLog("ALARM-ERR", s);
            }
        }
    }

    Process {
        id: alarmPickerProc
        command: [
            "sh", "-c",
            "export PATH=\"$PATH:/run/current-system/sw/bin:/etc/profiles/per-user/$USER/bin:$HOME/.nix-profile/bin\"; " +
            "START_DIR=\"$HOME\"; [ -d \"$HOME/Music\" ] && START_DIR=\"$HOME/Music\"; " +
            "RUN_TOOL=''; " +
            "if command -v zenity >/dev/null 2>&1; then RUN_TOOL='zenity'; " +
            "elif command -v kdialog >/dev/null 2>&1; then RUN_TOOL='kdialog'; " +
            "elif command -v yad >/dev/null 2>&1; then RUN_TOOL='yad'; " +
            "elif command -v qarma >/dev/null 2>&1; then RUN_TOOL='qarma'; fi; " +
            "if [ -z \"$RUN_TOOL\" ]; then echo '__NO_GUI_PICKER__'; exit 0; fi; " +
            "echo '__PICKER_GUI__'; " +
            "RES=''; EC=0; " +
            "case \"$RUN_TOOL\" in " +
            "  zenity) RES=$(zenity --file-selection --filename=\"$START_DIR/\" --title='選擇自定義鬧鐘音頻文件' --file-filter='音頻文件 | *.mp3 *.wav *.ogg *.flac *.m4a *.opus *.aac' --file-filter='所有文件 | *' 2>/dev/null); EC=$? ;; " +
            "  kdialog) RES=$(kdialog --getopenfilename \"$START_DIR\" 'Audio (*.mp3 *.wav *.ogg *.flac *.m4a *.opus *.aac)' 2>/dev/null); EC=$? ;; " +
            "  yad) RES=$(yad --file --filename=\"$START_DIR/\" --title='選擇自定義鬧鐘音頻文件' 2>/dev/null); EC=$? ;; " +
            "  qarma) RES=$(qarma --file-selection --title='選擇自定義鬧鐘音頻文件' 2>/dev/null); EC=$? ;; " +
            "esac; " +
            "if [ -n \"$RES\" ]; then printf '__PICKED__:%s\\n' \"$RES\"; " +
            "elif [ $EC -ne 0 ] && [ $EC -ne 1 ]; then echo '__NO_GUI_PICKER__'; fi"
        ]
        stdout: SplitParser {
            onRead: function(line) {
                var s = String(line).trim();
                if (s === "__PICKER_GUI__") {
                    if (root.inspectMode) {
                        root.alarmPickerRestoreInspect = true;
                        root.inspectMode = false;
                    }
                } else if (s === "__NO_GUI_PICKER__") {
                    root.alarmPickerFallbackSent = true;
                    root.openAlarmFileBrowser();
                } else if (s.indexOf("__PICKED__:") === 0) {
                    var picked = s.slice(11).trim();
                    if (picked !== "") {
                        root.alarmPickerGotFile = true;
                        root.alarmSoundFile = picked;
                    }
                }
            }
        }
        onExited: function(code, status) {
            var elapsed = Date.now() - root.alarmPickerStartedAt;
            if (root.alarmPickerRestoreInspect) {
                root.inspectMode = true;
                root.alarmPickerRestoreInspect = false;
            }
            if (!root.alarmPickerGotFile && !root.alarmPickerFallbackSent && elapsed < 350) {
                root.openAlarmFileBrowser();
            }
        }
    }

    Process {
        id: volReader
        command: ["sh", "-c", "wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null || pamixer --get-volume 2>/dev/null || echo 'Volume: 0.50'"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                var str = text.trim();
                root.systemMuted = str.indexOf("MUTED") !== -1;
                var m = str.match(/([0-9]+(\.[0-9]+)?)/);
                if (m) {
                    var val = parseFloat(m[1]);
                    if (val <= 1.0) val = Math.round(val * 100);
                    root.systemVolume = Math.min(100, Math.max(0, Math.round(val)));
                }
            }
        }
    }

    function makeAudioDesc(nm, baseDesc, props, isHw) {
        var base = String(baseDesc || (props && (props["node.description"] || props["device.product.name"])) || nm || "");
        var nick = props && props["node.nick"] ? String(props["node.nick"]).trim() : "";
        var card = props && props["alsa.card_name"] ? String(props["alsa.card_name"]).trim() : "";
        var nmLow = String(nm || "").toLowerCase();
        if (nick && base.toLowerCase().indexOf(nick.toLowerCase()) === -1 && nick.length >= 3) {
            if (isHw && (nmLow.indexOf("hdmi") !== -1 || nick.toLowerCase().indexOf("monitor") !== -1 || nick.toLowerCase().indexOf("dell") !== -1)) {
                return nick + " · " + base;
            }
        }
        if (isHw && card && base.toLowerCase().indexOf(card.toLowerCase()) === -1) {
            return card + " · " + base;
        }
        return base;
    }

    function isAudioHardware(nm, props) {
        var fact = props && props["factory.name"] ? String(props["factory.name"]).toLowerCase() : "";
        var api = props && props["device.api"] ? String(props["device.api"]).toLowerCase() : "";
        var nv = props && props["node.virtual"] ? String(props["node.virtual"]).toLowerCase() : "";
        var hasHwPrefix = nm.indexOf("alsa_output.") === 0 || nm.indexOf("alsa_input.") === 0 || nm.indexOf("bluez_output.") === 0 || nm.indexOf("bluez_input.") === 0;
        var hasHwProp = (props && props["alsa.card"] !== undefined) || api.indexOf("bluez") !== -1;
        return (hasHwPrefix || hasHwProp) && nv !== "true" && fact.indexOf("null-audio-sink") === -1 && fact.indexOf("loopback") === -1 && fact.indexOf("filter") === -1;
    }

    function sortAudioDevices(list) {
        list.sort(function(a, b) {
            var ka = a.kind === "sink" ? 0 : 1;
            var kb = b.kind === "sink" ? 0 : 1;
            if (ka !== kb) return ka - kb;
            var da = a.isDefault ? 0 : 1;
            var db = b.isDefault ? 0 : 1;
            if (da !== db) return da - db;
            var va = a.isVirtual ? 1 : 0;
            var vb = b.isVirtual ? 1 : 0;
            if (va !== vb) return va - vb;
            return String(a.desc || "").toLowerCase().localeCompare(String(b.desc || "").toLowerCase());
        });
        return list;
    }

    Process {
        id: audioProbeProc
        running: true
        command: [
            "sh", "-c",
            "export PATH=\"$PATH:/run/current-system/sw/bin:/etc/profiles/per-user/$USER/bin:$HOME/.nix-profile/bin:/nix/var/nix/profiles/default/bin\"; " +
            "export LC_ALL=C; " +
            "if command -v pw-dump >/dev/null 2>&1; then " +
            "  echo '__MODE_PW_DUMP__'; " +
            "  pw-dump 2>/dev/null; " +
            "elif command -v wpctl >/dev/null 2>&1; then " +
            "  echo '__MODE_WPCTL__'; " +
            "  ST=$(wpctl status 2>/dev/null); " +
            "  printf '%s\\n' \"$ST\"; " +
            "  echo '__WPCTL_INSPECT__'; " +
            "  for id in $(printf '%s\\n' \"$ST\" | awk '/^Audio/{a=1;next} /^(Video|Settings)/{a=0} a && /(Sinks|Sources|Filters):/{f=1;next} a && /(Streams|Devices|Endpoints):/{f=0} a && f && /[0-9]+\\./{line=$0; sub(/^[^0-9]*/, \"\", line); sub(/\\..*$/, \"\", line); if (line ~ /^[0-9]+$/) print line}'); do " +
            "    echo \"__NODE__:$id\"; " +
            "    echo \"__VOL__:$(wpctl get-volume \"$id\" 2>/dev/null)\"; " +
            "    wpctl inspect \"$id\" 2>/dev/null; " +
            "  done; " +
            "elif command -v pactl >/dev/null 2>&1; then " +
            "  echo '__MODE_PACTL__'; " +
            "  echo \"__DEF__:$(pactl get-default-sink 2>/dev/null)\"; " +
            "  pactl list sinks 2>/dev/null; " +
            "  echo '__PACTL_SOURCES__'; " +
            "  pactl list sources 2>/dev/null; " +
            "else " +
            "  echo '__MODE_NONE__'; " +
            "fi"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                var raw = text.trim();
                if (!raw) {
                    root.audioProbeStatus = "探針無輸出";
                    return;
                }
                var devs = [];
                var defSink = "";
                var defVol = null;
                var defMuted = null;

                if (raw.indexOf("__MODE_PW_DUMP__") === 0) {
                    var jsonBody = raw.slice("__MODE_PW_DUMP__".length).trim();
                    try {
                        var objs = JSON.parse(jsonBody);
                        if (Array.isArray(objs)) {
                            for (var m = 0; m < objs.length; m++) {
                                var mo = objs[m];
                                if (mo && mo.type === "PipeWire:Interface:Metadata" && Array.isArray(mo.metadata)) {
                                    for (var j = 0; j < mo.metadata.length; j++) {
                                        var md = mo.metadata[j];
                                        if (md && (md.key === "default.audio.sink" || md.key === "default.configured.audio.sink") && !defSink) {
                                            var mv = md.value;
                                            if (typeof mv === "string") {
                                                try { mv = JSON.parse(mv); } catch(e1) {}
                                            }
                                            if (mv && mv.name) defSink = String(mv.name);
                                        }
                                    }
                                }
                            }
                            for (var i = 0; i < objs.length; i++) {
                                var obj = objs[i];
                                if (!obj || obj.type !== "PipeWire:Interface:Node") continue;
                                var info = obj.info || {};
                                var props = info.props || {};
                                var mclass = String(props["media.class"] || "");
                                if (mclass.indexOf("Audio/Sink") !== 0 && mclass.indexOf("Audio/Source") !== 0 && mclass !== "Audio/Duplex") continue;
                                var nm = String(props["node.name"] || "");
                                if (!nm) continue;
                                if (nm.slice(-8) === ".monitor" || props["device.class"] === "monitor") continue;
                                var kind = mclass.indexOf("Audio/Source") === 0 ? "source" : "sink";
                                var pwId = parseInt(obj.id, 10) || 0;
                                var vol = null;
                                var muted = false;
                                var pList = (info.params && Array.isArray(info.params.Props)) ? info.params.Props : [];
                                for (var pi = 0; pi < pList.length; pi++) {
                                    var pr = pList[pi];
                                    if (!pr || typeof pr !== "object") continue;
                                    if (pr.mute !== undefined) muted = !!pr.mute;
                                    if (Array.isArray(pr.channelVolumes) && pr.channelVolumes.length > 0) {
                                        var sumCv = 0;
                                        for (var ci = 0; ci < pr.channelVolumes.length; ci++) {
                                            sumCv += Math.max(0, Number(pr.channelVolumes[ci]) || 0);
                                        }
                                        var avgCv = sumCv / pr.channelVolumes.length;
                                        vol = Math.max(0, Math.min(100, Math.round(Math.pow(avgCv, 1.0 / 3.0) * 100.0)));
                                    } else if (typeof pr.volume === "number" && vol === null) {
                                        vol = Math.max(0, Math.min(100, Math.round(Math.pow(Math.max(0, pr.volume), 1.0 / 3.0) * 100.0)));
                                    }
                                }
                                if (vol === null) vol = 100;
                                var isHw = root.isAudioHardware(nm, props);
                                var isDef = (kind === "sink" && nm === defSink);
                                if (isDef) { defVol = vol; defMuted = muted; }
                                devs.push({
                                    "id": kind === "sink" ? nm : ("source:" + nm),
                                    "pwId": pwId,
                                    "kind": kind,
                                    "name": nm,
                                    "desc": root.makeAudioDesc(nm, props["node.description"], props, isHw),
                                    "vol": vol,
                                    "muted": muted,
                                    "isVirtual": !isHw,
                                    "isDefault": isDef,
                                    "state": String(info.state || "")
                                });
                            }
                        }
                        root.audioProbeStatus = devs.length > 0 ? ("pw-dump:" + devs.length) : "pw-dump:0 設備";
                    } catch(e) {
                        root.audioProbeStatus = "pw-dump 解析失敗";
                    }
                } else if (raw.indexOf("__MODE_WPCTL__") === 0) {
                    var parts = raw.split("__WPCTL_INSPECT__");
                    var stTxt = parts[0] || "";
                    var inspTxt = parts[1] || "";
                    var statusMap = {};
                    var inAudio = false;
                    var sec = "";
                    var stLines = stTxt.split("\n");
                    for (var si = 0; si < stLines.length; si++) {
                        var cl = stLines[si].replace(/[│├└─]/g, " ").trim();
                        if (cl === "Audio") { inAudio = true; sec = ""; continue; }
                        if (cl === "Video" || cl === "Settings") { inAudio = false; sec = ""; continue; }
                        if (!inAudio) continue;
                        if (cl.indexOf("Sinks:") === 0) { sec = "sink"; continue; }
                        if (cl.indexOf("Sources:") === 0) { sec = "source"; continue; }
                        if (cl.indexOf("Filters:") === 0) { sec = "filter"; continue; }
                        if (cl.indexOf("Streams:") === 0 || cl.indexOf("Devices:") === 0 || cl.indexOf("Endpoints:") === 0) { sec = ""; continue; }
                        if (sec !== "sink" && sec !== "source" && sec !== "filter") continue;
                        var wm = cl.match(/^(\*?)\s*(\d+)\.\s+(.+)$/);
                        if (!wm) continue;
                        var wId = parseInt(wm[2], 10);
                        var tail = wm[3].trim();
                        var vm = tail.match(/\[vol:\s*([0-9.]+)(\s+MUTED)?\]/);
                        var cleanDesc = tail.replace(/\s*\[(?:vol:|Audio\/)[^\]]*\]\s*$/, "").trim();
                        statusMap[wId] = {
                            "sec": sec,
                            "isDef": wm[1] === "*",
                            "desc": cleanDesc,
                            "vol": vm ? Math.max(0, Math.min(100, Math.round(parseFloat(vm[1]) * 100))) : null,
                            "muted": !!(vm && vm[2])
                        };
                    }
                    var nodeChunks = inspTxt.split("__NODE__:");
                    for (var ni = 1; ni < nodeChunks.length; ni++) {
                        var chunkLines = nodeChunks[ni].split("\n");
                        var nId = parseInt(chunkLines[0], 10) || 0;
                        if (!nId) continue;
                        var stInfo = statusMap[nId] || { "sec": "sink", "isDef": false, "desc": "", "vol": null, "muted": false };
                        var nProps = {};
                        var nVol = stInfo.vol;
                        var nMuted = stInfo.muted;
                        for (var li = 1; li < chunkLines.length; li++) {
                            var ln = chunkLines[li];
                            if (ln.indexOf("__VOL__:") === 0) {
                                var vStr = ln.slice(8);
                                if (vStr.indexOf("MUTED") !== -1) nMuted = true;
                                var gm = vStr.match(/([0-9]+(\.[0-9]+)?)/);
                                if (gm && nVol === null) nVol = Math.max(0, Math.min(100, Math.round(parseFloat(gm[1]) * 100)));
                                continue;
                            }
                            var pm = ln.match(/^\s*\*?\s*([a-zA-Z0-9._-]+)\s*=\s*"?(.*?)"?\s*$/);
                            if (pm) nProps[pm[1]] = pm[2];
                        }
                        var mc = String(nProps["media.class"] || "");
                        var nKind = stInfo.sec;
                        if (nKind === "filter") {
                            if (mc.indexOf("Audio/Source") === 0) nKind = "source";
                            else if (mc.indexOf("Audio/Sink") === 0 || mc === "Audio/Duplex") nKind = "sink";
                            else continue;
                        }
                        var nName = String(nProps["node.name"] || ("pw_" + nId));
                        if (nKind === "source" && (nName.slice(-8) === ".monitor" || nProps["device.class"] === "monitor")) continue;
                        if (nVol === null) nVol = 100;
                        var nHw = root.isAudioHardware(nName, nProps);
                        if (stInfo.isDef && nKind === "sink") {
                            defSink = nName; defVol = nVol; defMuted = nMuted;
                        }
                        devs.push({
                            "id": nKind === "sink" ? nName : ("source:" + nName),
                            "pwId": nId,
                            "kind": nKind,
                            "name": nName,
                            "desc": root.makeAudioDesc(nName, stInfo.desc || nProps["node.description"], nProps, nHw),
                            "vol": nVol,
                            "muted": nMuted,
                            "isVirtual": !nHw,
                            "isDefault": stInfo.isDef && nKind === "sink",
                            "state": ""
                        });
                    }
                    root.audioProbeStatus = devs.length > 0 ? ("wpctl:" + devs.length) : "wpctl:0 設備";
                } else if (raw.indexOf("__MODE_PACTL__") === 0) {
                    var pParts = raw.split("__PACTL_SOURCES__");
                    var dm = (pParts[0] || "").match(/__DEF__:([^\n]*)/);
                    if (dm) defSink = dm[1].trim();
                    function parsePactlSection(txt, pKind) {
                        var lines = txt.split("\n");
                        var cur = null;
                        var inProps = false;
                        function flushCur() {
                            if (!cur || !cur.name) return;
                            if (pKind === "source" && (cur.name.slice(-8) === ".monitor" || cur.props["device.class"] === "monitor")) return;
                            var hw = root.isAudioHardware(cur.name, cur.props);
                            var isDef = (pKind === "sink" && cur.name === defSink);
                            if (isDef) { defVol = cur.vol; defMuted = cur.muted; }
                            devs.push({
                                "id": pKind === "sink" ? cur.name : ("source:" + cur.name),
                                "pwId": 0,
                                "kind": pKind,
                                "name": cur.name,
                                "desc": root.makeAudioDesc(cur.name, cur.desc, cur.props, hw),
                                "vol": cur.vol,
                                "muted": cur.muted,
                                "isVirtual": !hw,
                                "isDefault": isDef,
                                "state": cur.state
                            });
                        }
                        for (var i = 0; i < lines.length; i++) {
                            var rawL = lines[i];
                            if (/^(Sink|Source) #\d+/.test(rawL)) {
                                flushCur();
                                cur = { "name": "", "desc": "", "state": "", "vol": 50, "muted": false, "props": {} };
                                inProps = false;
                                continue;
                            }
                            if (!cur) continue;
                            var s = rawL.trim();
                            if (!inProps) {
                                if (s.indexOf("Name:") === 0) cur.name = s.slice(5).trim();
                                else if (s.indexOf("Description:") === 0) cur.desc = s.slice(12).trim();
                                else if (s.indexOf("State:") === 0) cur.state = s.slice(6).trim();
                                else if (s.indexOf("Mute:") === 0) cur.muted = (s.slice(5).trim().toLowerCase() === "yes");
                                else if (s.indexOf("Volume:") === 0) {
                                    var vm = s.match(/(\d+)%/);
                                    if (vm) cur.vol = Math.max(0, Math.min(100, parseInt(vm[1], 10) || 0));
                                } else if (s === "Properties:") inProps = true;
                            } else {
                                if (!/^(\t\t|        )/.test(rawL)) inProps = false;
                                else if (s.indexOf("=") !== -1) {
                                    var eq = s.indexOf("=");
                                    cur.props[s.slice(0, eq).trim()] = s.slice(eq + 1).trim().replace(/^"|"$/g, "");
                                }
                            }
                        }
                        flushCur();
                    }
                    parsePactlSection(pParts[0] || "", "sink");
                    parsePactlSection(pParts[1] || "", "source");
                    root.audioProbeStatus = devs.length > 0 ? ("pactl:" + devs.length) : "pactl:0 設備";
                } else {
                    root.audioProbeStatus = "找不到 pw-dump / wpctl / pactl";
                }

                root.sortAudioDevices(devs);
                if (defSink) root.defaultAudioSink = defSink;
                if (defVol !== null) root.systemVolume = Math.max(0, Math.min(100, defVol));
                if (defMuted !== null) root.systemMuted = !!defMuted;
                root.audioDevices = devs;
                if (!volApplyProc.running && volWriter.pendingCmd === "") {
                    root.syncVolumeStates();
                }
            }
        }
    }

    Timer {
        interval: root.inspectMode ? 1500 : 4000
        running: true
        repeat: true
        onTriggered: if (!audioProbeProc.running) audioProbeProc.running = true
    }

    Process {
        id: volApplyProc
        onExited: function() {
            if (volWriter.pendingCmd !== "") {
                var nextCmd = volWriter.pendingCmd;
                volWriter.pendingCmd = "";
                command = ["sh", "-c", "export PATH=\"$PATH:/run/current-system/sw/bin:/etc/profiles/per-user/$USER/bin:$HOME/.nix-profile/bin\"; " + nextCmd];
                running = true;
            }
        }
    }

    QtObject {
        id: volWriter
        property string pendingCmd: ""
        property var pendingTimers: ({})

        function resolvePwId(devId) {
            var dev = root.findAudioDeviceById(devId);
            return (dev && dev.pwId) ? parseInt(dev.pwId, 10) : 0;
        }

        function buildVolumeCmd(devId, clamped) {
            var wpVol = (clamped / 100.0).toFixed(2);
            if (!devId || devId === "@DEFAULT_SINK@") {
                return "(wpctl set-volume @DEFAULT_AUDIO_SINK@ " + wpVol + " 2>/dev/null || pactl set-sink-volume @DEFAULT_SINK@ " + clamped + "% 2>/dev/null || pamixer --set-volume " + clamped + ")";
            }
            var pwId = resolvePwId(devId);
            var wpPart = pwId > 0 ? ("wpctl set-volume " + pwId + " " + wpVol + " 2>/dev/null || ") : "";
            if (devId.indexOf("source:") === 0) {
                var srcName = devId.slice(7);
                return "(" + wpPart + "pactl set-source-volume " + JSON.stringify(srcName) + " " + clamped + "% 2>/dev/null || true)";
            }
            return "(" + wpPart + "pactl set-sink-volume " + JSON.stringify(devId) + " " + clamped + "% 2>/dev/null || true)";
        }

        function buildMuteCmd(devId, mutedBool) {
            var flag = mutedBool ? "1" : "0";
            if (!devId || devId === "@DEFAULT_SINK@") {
                return "(wpctl set-mute @DEFAULT_AUDIO_SINK@ " + flag + " 2>/dev/null || pactl set-sink-mute @DEFAULT_SINK@ " + flag + " 2>/dev/null || pamixer " + (mutedBool ? "-m" : "-u") + ")";
            }
            var pwId = resolvePwId(devId);
            var wpPart = pwId > 0 ? ("wpctl set-mute " + pwId + " " + flag + " 2>/dev/null || ") : "";
            if (devId.indexOf("source:") === 0) {
                var srcName = devId.slice(7);
                return "(" + wpPart + "pactl set-source-mute " + JSON.stringify(srcName) + " " + flag + " 2>/dev/null || true)";
            }
            return "(" + wpPart + "pactl set-sink-mute " + JSON.stringify(devId) + " " + flag + " 2>/dev/null || true)";
        }

        function dispatchShell(cmdStr) {
            if (volApplyProc.running) {
                volWriter.pendingCmd = cmdStr;
                return;
            }
            volApplyProc.command = ["sh", "-c", "export PATH=\"$PATH:/run/current-system/sw/bin:/etc/profiles/per-user/$USER/bin:$HOME/.nix-profile/bin\"; " + cmdStr];
            volApplyProc.running = true;
        }

        function setSlotVolume(slotIdx, pct) {
            var slots = root.volumeSlots || [];
            if (slots.length === 0) return;
            var idx = Math.max(0, Math.min(slots.length - 1, parseInt(slotIdx, 10) || 0));
            var devId = (idx < slots.length && slots[idx]) ? String(slots[idx].device || "") : "";
            if (!devId) return;
            var clamped = Math.max(0, Math.min(100, Math.round(pct)));

            // 立即樂觀更新 UI 滑塊狀態
            var states = (root.volumeStates || []).slice();
            if (states[idx]) {
                states[idx] = {
                    "vol": clamped,
                    "muted": clamped > 0 ? false : states[idx].muted,
                    "online": states[idx].online,
                    "label": states[idx].label,
                    "isVirtual": states[idx].isVirtual,
                    "isDefault": states[idx].isDefault,
                    "kind": states[idx].kind,
                    "pwId": states[idx].pwId || 0
                };
                root.volumeStates = states;
            }
            if (devId === "@DEFAULT_SINK@" || devId === root.defaultAudioSink) {
                root.systemVolume = clamped;
                if (clamped > 0 && root.systemMuted) root.systemMuted = false;
            }
            // 同步更新 audioDevices 緩存，避免下次輪詢回彈
            var devs = (root.audioDevices || []).slice();
            for (var i = 0; i < devs.length; i++) {
                if (devs[i] && (devs[i].id === devId || (devId === "@DEFAULT_SINK@" && devs[i].isDefault && devs[i].kind === "sink"))) {
                    devs[i].vol = clamped;
                    if (clamped > 0) devs[i].muted = false;
                }
            }
            root.audioDevices = devs;

            var cmd = buildVolumeCmd(devId, clamped);
            if (clamped > 0) {
                cmd = buildMuteCmd(devId, false) + "; " + cmd;
            }
            dispatchShell(cmd);
        }

        function toggleSlotMute(slotIdx) {
            var slots = root.volumeSlots || [];
            if (slots.length === 0) return;
            var idx = Math.max(0, Math.min(slots.length - 1, parseInt(slotIdx, 10) || 0));
            var devId = (idx < slots.length && slots[idx]) ? String(slots[idx].device || "") : "";
            if (!devId) return;
            var states = (root.volumeStates || []).slice();
            var nextMuted = states[idx] ? !states[idx].muted : !root.systemMuted;
            if (states[idx]) {
                states[idx] = {
                    "vol": states[idx].vol,
                    "muted": nextMuted,
                    "online": states[idx].online,
                    "label": states[idx].label,
                    "isVirtual": states[idx].isVirtual,
                    "isDefault": states[idx].isDefault,
                    "kind": states[idx].kind,
                    "pwId": states[idx].pwId || 0
                };
                root.volumeStates = states;
            }
            if (devId === "@DEFAULT_SINK@" || devId === root.defaultAudioSink) {
                root.systemMuted = nextMuted;
            }
            var devs = (root.audioDevices || []).slice();
            for (var i = 0; i < devs.length; i++) {
                if (devs[i] && (devs[i].id === devId || (devId === "@DEFAULT_SINK@" && devs[i].isDefault && devs[i].kind === "sink"))) {
                    devs[i].muted = nextMuted;
                }
            }
            root.audioDevices = devs;
            dispatchShell(buildMuteCmd(devId, nextMuted));
        }

        function setVolume(pct) {
            setSlotVolume(0, pct);
        }
        function toggleMute() {
            toggleSlotMute(0);
        }
    }

    Process {
        id: wifiProcess
        command: ["sh", "-c", "nmcli -t -f TYPE,CONNECTION dev | grep '^wifi:' | cut -d: -f2 | grep -v '^--$' | head -n1 || echo '未連接'"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                var s = text.trim();
                root.currentWifi = s.length > 0 ? s : "未連接";
            }
        }
    }

    Process {
        id: imeProcess
        command: ["sh", "-c", "STATE=$(fcitx5-remote 2>/dev/null); if [ \"$STATE\" = \"2\" ]; then echo '中 (拼音)'; else echo 'EN (英文)'; fi"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                var val = text.trim();
                if (val.length > 0) root.currentIme = val;
            }
        }
    }

    Process {
        id: cursorTracker
        command: ["sh", "-c", "hyprctl cursorpos 2>/dev/null"]
        stdout: SplitParser {
            onRead: function(line) {
                var s = String(line).trim();
                if (s !== "") root.liveCursorPos = s;
            }
        }
    }

    Process {
        id: activeWinTracker
        command: ["sh", "-c", "hyprctl activewindow -j 2>/dev/null"]
        stdout: SplitParser {
            splitMarker: ""
            onRead: function(data) {
                try {
                    var w = JSON.parse(data);
                    if (w && w.class) {
                        var changed = (w.address !== root.liveAddr || w.class !== root.liveClass);
                        root.liveClass = w.class || "Desktop";
                        root.liveTitle = w.title || "Wayland";
                        root.liveAddr = w.address || "0x0";
                        if (changed && centerInspect) {
                            centerInspect.pushHandleHistory("FOCUS", root.liveClass, root.liveTitle, root.liveAddr, 0, 0);
                        }
                    }
                } catch(e) {}
            }
        }
    }

    Timer {
        interval: (root.inspectMode || root.screenPickerActive) ? 250 : 1200
        running: true; repeat: true
        onTriggered: {
            if (root.inspectMode || root.screenPickerActive) {
                if (!cursorTracker.running) cursorTracker.running = true;
                if (!activeWinTracker.running) activeWinTracker.running = true;
            }
            if (!volReader.running) volReader.running = true;
            if (!wifiProcess.running) wifiProcess.running = true;
            if (!imeProcess.running) imeProcess.running = true;
            if (!audioStreamProbeProc.running) audioStreamProbeProc.running = true;
        }
    }

    // Focus-NetMon 流監視進程
    Process {
        id: netmonProc
        command: [
            "sh", "-c",
            "($HOME/.config/quickshell/focus-netmon || ./focus-netmon) --level " + root.netmonLevel + (root.netmonPin ? " --pin" : "")
        ]
        running: root.netmonEnabled
        stdout: SplitParser {
            onRead: function(line) {
                try {
                    var obj = JSON.parse(line);
                    if (obj.mode) root.netmonMode = obj.mode;
                    if (obj.class) root.netmonClass = obj.class;
                    if (obj.pid !== undefined) root.netmonPid = obj.pid;
                    if (obj.procs !== undefined) root.netmonProcs = obj.procs;
                    if (obj.tx_kbps !== undefined) root.netmonTxKbps = obj.tx_kbps;
                    if (obj.rx_kbps !== undefined) root.netmonRxKbps = obj.rx_kbps;
                    if (obj.tx_pps !== undefined) root.netmonTxPps = obj.tx_pps;
                    if (obj.rx_pps !== undefined) root.netmonRxPps = obj.rx_pps;
                    if (obj.endpoints) root.netmonEndpoints = obj.endpoints;
                    if (obj.packets) root.netmonPackets = obj.packets;
                    if (obj.anomalyLog) root.netmonAnomalyLog = obj.anomalyLog;
                } catch(e) {}
            }
        }
    }

    // ========================================================
    // 四邊 12 小時光譜邊界時鐘（已移除四角獨立彈窗，整合至 CenterInspect）
    // ========================================================
    EdgeTop    { rootContext: root; themeContext: theme; clockContext: clockObj }
    EdgeRight  { rootContext: root; themeContext: theme; clockContext: clockObj }
    EdgeBottom { rootContext: root; themeContext: theme; clockContext: clockObj }
    EdgeLeft   { rootContext: root; themeContext: theme; clockContext: clockObj }

    CenterInspect {
        id: centerInspect
        rootContext: root
        themeContext: theme
        clockContext: clockObj
        volControl: volWriter
        soundContext: soundPlayer
    }

    // 桌面左下角觸發熱區 (28x28 靈敏範圍)：平時完全隱藏，僅鼠標移入左下角時瞬間顯現三角形與微提示，移出立即消失
    Variants {
        model: Quickshell.screens
        PanelWindow {
            id: bottomLeftWheelCorner
            required property var modelData
            screen: modelData
            visible: !root.screenPickerActive
            anchors { bottom: true; left: true }
            implicitWidth: 28
            implicitHeight: 28
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            WlrLayershell.namespace: "quickshell-bottom-left-wheel"
            color: "transparent"

            property double lastWheelMs: 0
            onVisibleChanged: {
                if (!visible) root.cornerHovered = false;
            }

            Item {
                anchors.fill: parent

                // 左下角直角小三角形角標（默認不顯示，僅懸停瞬間顯現，移出立刻消失）
                Shape {
                    id: cornerTri
                    visible: cornerMouse.containsMouse
                    anchors.left: parent.left
                    anchors.bottom: parent.bottom
                    width: 15
                    height: 15

                    ShapePath {
                        strokeWidth: 0
                        fillColor: root.inspectMode ? "#fb7185" : theme.geminiGold
                        startX: 0
                        startY: cornerTri.height
                        PathLine { x: 0; y: 0 }
                        PathLine { x: cornerTri.width; y: cornerTri.height }
                        PathLine { x: 0; y: cornerTri.height }
                    }
                }

                MouseArea {
                    id: cornerMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.RightButton
                    preventStealing: true
                    cursorShape: Qt.PointingHandCursor
                    onContainsMouseChanged: {
                        root.cornerHovered = containsMouse;
                    }
                    onEntered: {
                        root.cornerHovered = true;
                        var cur = (Hyprland.focusedMonitor && Hyprland.focusedMonitor.activeWorkspace)
                                  ? Hyprland.focusedMonitor.activeWorkspace.id
                                  : root.activeWorkspace;
                        root.appendCombatLog("WHEEL", "進入左下角三角熱區 screen=" + (modelData ? modelData.name : "?") + " curWs=" + cur);
                    }
                    onExited: {
                        root.cornerHovered = false;
                    }
                    onPressed: function(mouse) {
                        if (mouse.button === Qt.RightButton) {
                            mouse.accepted = true;
                            soundPlayer.play(theme.soundClick);
                            root.inspectMode = !root.inspectMode;
                            root.appendCombatLog("WHEEL", "左下角熱區右鍵切換視界 -> " + (root.inspectMode ? "OPEN" : "CLOSE"));
                        }
                    }
                    onWheel: function(wheel) {
                        if (root.inspectMode) return;
                        wheel.accepted = true;
                        var ay = wheel.angleDelta ? wheel.angleDelta.y : 0;
                        var py = wheel.pixelDelta ? wheel.pixelDelta.y : 0;
                        var cur = (Hyprland.focusedMonitor && Hyprland.focusedMonitor.activeWorkspace)
                                  ? Hyprland.focusedMonitor.activeWorkspace.id
                                  : root.activeWorkspace;
                        root.appendCombatLog("WHEEL", "onWheel 事件: angleY=" + ay + " pixelY=" + py + " inv=" + (!!wheel.inverted) + " curWs=" + cur);
                        var dy = ay !== 0 ? ay : py;
                        if (dy === 0) {
                            root.appendCombatLog("WHEEL", "忽略 dy=0 的滾輪事件");
                            return;
                        }
                        var now = Date.now();
                        if (now - bottomLeftWheelCorner.lastWheelMs < 120) {
                            root.appendCombatLog("WHEEL", "節流跳過 (<120ms)");
                            return;
                        }
                        bottomLeftWheelCorner.lastWheelMs = now;
                        var nextWs = (dy > 0)
                            ? (cur <= 1 ? 5 : cur - 1)
                            : (cur >= 5 ? 1 : cur + 1);
                        root.onSelectWorkspace(nextWs);
                    }
                }
            }
        }
    }

    // 左下角輕量懸停 / 桌面切換浮動提示 (完全穿透鼠標，不佔用點擊熱區)
    Variants {
        model: Quickshell.screens
        PanelWindow {
            id: cornerHintWin
            required property var modelData
            screen: modelData
            readonly property bool showCornerHint: root.cornerHovered && !root.screenPickerActive
            readonly property bool showWsToast: root.wsToastVisible && !root.inspectMode && !root.screenPickerActive
            visible: showWsToast || showCornerHint
            anchors { bottom: true; left: true }
            implicitWidth: wsToastTxt.implicitWidth + 44
            implicitHeight: 58
            exclusionMode: ExclusionMode.Ignore
            mask: Region {}
            WlrLayershell.layer: WlrLayer.Overlay
            color: "transparent"

            Rectangle {
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 18
                anchors.left: parent.left
                anchors.leftMargin: 18
                width: wsToastTxt.implicitWidth + 20
                height: 24
                radius: 8
                color: "#e618181b"
                border.width: 1
                border.color: root.inspectMode ? "#fb7185" : (cornerHintWin.showWsToast ? theme.geminiGold : "#3f3f46")

                Text {
                    id: wsToastTxt
                    anchors.centerIn: parent
                    readonly property int curWs: (Hyprland.focusedMonitor && Hyprland.focusedMonitor.activeWorkspace)
                                                 ? Hyprland.focusedMonitor.activeWorkspace.id
                                                 : root.activeWorkspace
                    text: cornerHintWin.showWsToast
                          ? root.wsToastText
                          : (root.inspectMode ? "右鍵關閉視界" : ("W" + curWs + " · 滾輪切桌面 · 右鍵開視界"))
                    color: root.inspectMode ? "#fecdd3" : "#e4e4e7"
                    font.pixelSize: 10
                    font.bold: true
                }
            }
        }
    }

    // Push-to-Mute 麥克風靜音浮動指示膠囊 (穿透鼠標，按住靜音時顯示)
    Variants {
        model: Quickshell.screens
        PanelWindow {
            required property var modelData
            screen: modelData
            visible: root.ptmOsdVisible
            anchors { top: true; left: true; right: true }
            implicitHeight: 62
            exclusionMode: ExclusionMode.Ignore
            mask: Region {}
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "quickshell-ptm-osd"
            color: "transparent"

            Rectangle {
                anchors.top: parent.top
                anchors.topMargin: 20
                anchors.horizontalCenter: parent.horizontalCenter
                width: ptmOsdRow.implicitWidth + 28
                height: 30
                radius: 15
                color: root.ptmTempLive ? "#eb064e3b" : "#eb2a0a12"
                border.width: 1
                border.color: root.ptmTempLive ? "#34d399" : "#fb7185"

                Row {
                    id: ptmOsdRow
                    anchors.centerIn: parent
                    spacing: 8
                    Rectangle {
                        width: 7; height: 7; radius: 4
                        color: root.ptmTempLive ? "#34d399" : "#fb7185"
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Text {
                        text: {
                            var keyName = String(root.ptmKey || "v").toUpperCase();
                            var pfx = root.ptmComboPrefix();
                            var holdKey = (root.ptmToggleMode && pfx !== "") ? (pfx + keyName) : keyName;
                            var lockKey = (!root.ptmToggleMode && pfx !== "") ? (pfx + keyName) : keyName;
                            if (root.ptmTempLive) {
                                return "🎙️🔊 暫時解除靜音中 · 鬆開 [" + holdKey + "] 恢復鎖定";
                            }
                            if (root.ptmLockedMuted) {
                                return "🎙️🔒 持續靜音鎖定中 · 按住 [" + holdKey + "] 說話 / [" + lockKey + "] 解鎖";
                            }
                            return "🎙️✕ 麥克風靜音中 · 鬆開 [" + holdKey + "] 恢復";
                        }
                        color: root.ptmTempLive ? "#d1fae5" : "#ffe4e6"
                        font.pixelSize: 11
                        font.bold: true
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
            }
        }
    }

    // 全屏坐標取點覆蓋層 (按需開啟，零駐留開銷)
    PanelWindow {
        id: screenPickerWin
        visible: root.screenPickerActive
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: visible ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        color: "#1a000000"

        Item {
            anchors.fill: parent
            focus: root.screenPickerActive
            Keys.onEscapePressed: root.screenPickerActive = false

            // 十字準星線
            Rectangle {
                x: 0; y: pickerMouse.mouseY; width: parent.width; height: 1
                color: "#6638bdf8"
                visible: pickerMouse.containsMouse
            }
            Rectangle {
                x: pickerMouse.mouseX; y: 0; width: 1; height: parent.height
                color: "#6638bdf8"
                visible: pickerMouse.containsMouse
            }

            // 跟隨光標實時坐標膠囊
            Rectangle {
                visible: pickerMouse.containsMouse
                x: Math.min(parent.width - width - 12, pickerMouse.mouseX + 16)
                y: Math.min(parent.height - height - 12, pickerMouse.mouseY + 16)
                width: liveCoordTxt.implicitWidth + 16; height: 24; radius: 6
                color: "#e618181b"; border.color: theme.geminiCyan; border.width: 1
                Text {
                    id: liveCoordTxt
                    anchors.centerIn: parent
                    text: "🎯 " + root.liveCursorPos
                    color: theme.geminiGold; font.family: "monospace"; font.pixelSize: 11; font.bold: true
                }
            }

            // 頂部提示與取消按鈕
            Rectangle {
                anchors.top: parent.top; anchors.topMargin: 18; anchors.horizontalCenter: parent.horizontalCenter
                width: hintRow.implicitWidth + 24; height: 34; radius: 17
                color: "#e618181b"; border.color: theme.geminiCyan; border.width: 1; z: 5
                Row {
                    id: hintRow
                    anchors.centerIn: parent; spacing: 12
                    Text {
                        text: "🎯 全屏取點模式 — 在螢幕任意位置點擊即可記錄並複製坐標 (ESC 取消)"
                        color: "#f4f4f5"; font.pixelSize: 11; font.bold: true; anchors.verticalCenter: parent.verticalCenter
                    }
                    Rectangle {
                        width: 54; height: 22; radius: 11; color: "#27272a"; border.color: "#52525b"; border.width: 1
                        Text { anchors.centerIn: parent; text: "取消"; color: "#fda4af"; font.pixelSize: 10; font.bold: true }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: root.screenPickerActive = false
                        }
                    }
                }
            }

            MouseArea {
                id: pickerMouse
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                cursorShape: Qt.CrossCursor
                onClicked: function(mouse) {
                    var btn = "0xC0";
                    if (mouse.button === Qt.RightButton) btn = "0xC1";
                    else if (mouse.button === Qt.MiddleButton) btn = "0xC2";
                    root.pickCurrentCursorCoord(btn);
                    root.screenPickerActive = false;
                }
            }
        }
    }
}
