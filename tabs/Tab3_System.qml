import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Services.Mpris

Item {
    id: tab3
    property var rootContext
    property var themeContext
    property var clockContext
    property var centerWin
    property var scriptRunner
    property var handleHistory
    property var netTelemetryProc
    property var volControl
    property var soundContext

    width: parent ? parent.width : 900
    implicitHeight: Math.max(leftCol.implicitHeight, rightCol.implicitHeight) + 24

    // 原左下角狀態：0=默認, 1=Wi-Fi雷達, 2=藍牙樞紐
    property int stageMode: 0
    property bool showSleepBlockers: false
    property bool wifiScanning: false
    property bool btScanning: false
    property string btState: "ON"
    property string btName: "未連線"
    property bool btDiscoverable: false
    property bool btPairable: false
    property bool hasPairRequest: false
    property string pairReqMac: ""
    property string pairReqPasskey: ""
    property bool ptmKeyPickerOpen: false
    property int activeVolPickerSlot: -1

    function slotAccentColor(idx) {
        var mod = (parseInt(idx, 10) || 0) % 4;
        if (mod === 0) return themeContext ? themeContext.geminiCyan : "#38bdf8";
        if (mod === 1) return themeContext ? themeContext.geminiGold : "#fde047";
        if (mod === 2) return themeContext ? themeContext.geminiPurple : "#c084fc";
        return "#34d399";
    }

    function ptmKeyDisplay(raw) {
        var k = String(raw || "v").toLowerCase();
        if (k === "capslock") return "CAPS";
        if (k === "grave") return "`";
        if (k === "space") return "SPC";
        if (k === "lsuper") return "SUPER";
        if (k === "rsuper") return "RSUPER";
        if (k === "mouse4") return "側鍵4";
        if (k === "mouse5") return "側鍵5";
        if (k === "mousemiddle") return "中鍵";
        return k.toUpperCase();
    }

    property var sleepBlockerList: []

    function refreshSleepBlockers() {
        var next = [];
        var gold = themeContext ? String(themeContext.geminiGold) : "#fde047";
        var cyan = themeContext ? String(themeContext.geminiCyan) : "#38bdf8";
        var purple = themeContext ? String(themeContext.geminiPurple) : "#c084fc";

        if (rootContext && rootContext.caffeineActive) {
            next.push({ "icon": "☕", "tag": "手動常亮", "title": "已開啟「破曉無眠」常亮模式", "col": gold });
        }
        if (rootContext && !rootContext.isUserIdle) {
            var rem = Math.max(0, Math.min(2, rootContext.inputCooldownSec));
            next.push({
                "icon": "🖱️",
                "tag": "鍵鼠活動",
                "title": rem > 0 ? ("2秒內有鼠標/鍵盤輸入 (" + rem + "s)") : "檢測鍵鼠空閒狀態中...",
                "col": cyan
            });
        }
        if (rootContext && rootContext.gameSleepGuardEnabled) {
            if (rootContext.hasGamepadBlocker) {
                next.push({
                    "icon": "🎮",
                    "tag": "手柄操作",
                    "title": rootContext.gamepadBlockerText || "手把/搖桿活動中",
                    "col": "#34d399"
                });
            }
            if (rootContext.hasGameProcessBlocker) {
                var gameLabel = rootContext.gameProcessBlockerText || "3D 遊戲進程";
                var apiSuffix = rootContext.gameProcessApi ? (" · " + rootContext.gameProcessApi) : "";
                next.push({
                    "icon": "🕹️",
                    "tag": "遊戲運行",
                    "title": gameLabel + apiSuffix,
                    "col": "#fb7185"
                });
            }
            if (rootContext.hasGpuBlocker) {
                next.push({
                    "icon": "📊",
                    "tag": "顯卡 3D 負載",
                    "title": "GPU " + rootContext.gpuUsagePercent + "% · OpenGL/Vulkan 渲染中",
                    "col": "#f59e0b"
                });
            }
            if (rootContext.hasGameModeBlocker) {
                next.push({
                    "icon": "⚡",
                    "tag": "GameMode",
                    "title": "gamemoded 遊戲效能模式運行中",
                    "col": cyan
                });
            }
        }
        var seenApps = {};
        if (Mpris && Mpris.players && Mpris.players.values) {
            for (var i = 0; i < Mpris.players.values.length; i++) {
                var p = Mpris.players.values[i];
                if (p && p.isPlaying) {
                    var idName = String(p.identity || "MPRIS Player");
                    var isWeb = rootContext && rootContext.isBrowserAudioApp ? rootContext.isBrowserAudioApp(idName, idName) : false;
                    seenApps[idName.toLowerCase()] = true;
                    next.push({
                        "icon": isWeb ? "🌐" : "🎵",
                        "tag": isWeb ? "網頁播放" : "軟件播放",
                        "title": idName + (p.trackTitle ? (" · " + p.trackTitle) : ""),
                        "col": purple
                    });
                }
            }
        }
        if (rootContext && rootContext.activeAudioStreams) {
            for (var j = 0; j < rootContext.activeAudioStreams.length; j++) {
                var st = rootContext.activeAudioStreams[j];
                if (!st) continue;
                var stKey = String(st.app || st.bin || "").toLowerCase();
                if (seenApps[stKey]) continue;
                seenApps[stKey] = true;
                next.push({
                    "icon": st.isBrowser ? "🌐" : "🔊",
                    "tag": st.isBrowser ? "網頁播放" : "軟件播放",
                    "title": (st.app || st.bin || "Audio") + (st.media ? (" · " + st.media) : ""),
                    "col": purple
                });
            }
        }
        if (next.length === 0) {
            var idleTitle = (rootContext && rootContext.gameSleepGuardEnabled && rootContext.gamepadConnectedCount > 0)
                ? ("已連接 " + rootContext.gamepadConnectedCount + " 個手柄(無按鍵/搖桿輸入)，倒計時中")
                : "無鍵鼠/手柄/遊戲活動與媒體播放，正在倒計時";
            next.push({ "icon": "✅", "tag": "倒計時中", "title": idleTitle, "col": "#4ade80" });
        }
        sleepBlockerList = next;
    }

    function formatCountdown() {
        if (!rootContext) return "30:00";
        if (rootContext.caffeineActive) return "∞";
        var sec = Math.max(0, rootContext.sleepCountdown);
        var m = Math.floor(sec / 60);
        var s = sec % 60;
        return (m < 10 ? "0" : "") + m + ":" + (s < 10 ? "0" : "") + s;
    }

    function connectBt(mac) {
        var cmd = "bluetoothctl info " + mac + " | grep -q 'Connected: yes' && bluetoothctl disconnect " + mac + " || (bluetoothctl pair " + mac + " 2>/dev/null; bluetoothctl trust " + mac + " 2>/dev/null; bluetoothctl connect " + mac + ")";
        cmdRunner.run(cmd);
        stageMode = 0;
        btStatusProc.running = false;
        btStatusProc.running = true;
    }

    Process {
        id: cmdRunner
        function run(cmd) {
            command = ["sh", "-c", cmd];
            running = false;
            running = true;
        }
    }

    Process {
        id: pairReqReader
        command: ["sh", "-c", "cat /tmp/bt_pair_request 2>/dev/null || echo ''"]
        stdout: StdioCollector {
            onStreamFinished: {
                var str = text.trim();
                if (str.length > 0 && str.indexOf("|") !== -1) {
                    var p = str.split("|");
                    tab3.pairReqMac = p[0];
                    tab3.pairReqPasskey = p[1];
                    tab3.hasPairRequest = true;
                } else {
                    tab3.hasPairRequest = false;
                }
            }
        }
    }

    ListModel { id: wifiListModel }

    Process {
        id: scanWifiProc
        command: ["sh", "-c", "nmcli -t -f IN-USE,SSID,SIGNAL,SECURITY dev wifi list --rescan yes 2>/dev/null | awk -F: '$2 != \"\"' | head -n 4"]
        stdout: StdioCollector {
            onStreamFinished: {
                wifiListModel.clear();
                var lines = text.trim().split("\n");
                for (var i = 0; i < lines.length; i++) {
                    if (!lines[i]) continue;
                    var parts = lines[i].split(":");
                    if (parts.length >= 3) {
                        wifiListModel.append({
                            inUse: parts[0] === "*",
                            ssid: parts[1],
                            signal: parseInt(parts[2]) || 50,
                            security: parts[3] || ""
                        });
                    }
                }
                tab3.wifiScanning = false;
            }
        }
    }

    ListModel { id: btListModel }

    Process {
        id: scanBtProc
        command: ["sh", "-c", "bluetoothctl devices 2>/dev/null | head -n 4"]
        stdout: StdioCollector {
            onStreamFinished: {
                btListModel.clear();
                var lines = text.trim().split("\n");
                for (var i = 0; i < lines.length; i++) {
                    if (!lines[i]) continue;
                    var p = lines[i].split(" ");
                    if (p.length >= 3 && p[0] === "Device") {
                        btListModel.append({
                            mac: p[1],
                            name: p.slice(2).join(" ")
                        });
                    }
                }
                tab3.btScanning = false;
            }
        }
    }

    Process {
        id: startScanBtProc
        command: ["sh", "-c", "timeout 5 bluetoothctl scan on >/dev/null 2>&1; bluetoothctl devices 2>/dev/null | head -n 4"]
        stdout: StdioCollector {
            onStreamFinished: {
                btListModel.clear();
                var lines = text.trim().split("\n");
                for (var i = 0; i < lines.length; i++) {
                    if (!lines[i]) continue;
                    var p = lines[i].split(" ");
                    if (p.length >= 3 && p[0] === "Device") {
                        btListModel.append({
                            mac: p[1],
                            name: p.slice(2).join(" ")
                        });
                    }
                }
                tab3.btScanning = false;
            }
        }
    }

    Process {
        id: btStatusProc
        command: ["sh", "-c",
            "PWR=$(bluetoothctl show 2>/dev/null | grep -m1 'Powered:' | awk '{print $2}'); " +
            "DISC=$(bluetoothctl show 2>/dev/null | grep -m1 'Discoverable:' | awk '{print $2}'); " +
            "PAIR=$(bluetoothctl show 2>/dev/null | grep -m1 'Pairable:' | awk '{print $2}'); " +
            "DEV=$(bluetoothctl devices Connected 2>/dev/null | head -n1 | cut -d ' ' -f 3-); " +
            "echo \"$PWR|$DISC|$PAIR|$DEV\""
        ]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                var parts = text.trim().split("|");
                if (parts.length >= 3) {
                    var pwr = parts[0];
                    var disc = parts[1];
                    var pair = parts[2];
                    var dev = parts[3] || "";
                    tab3.btDiscoverable = (disc === "yes");
                    tab3.btPairable = (pair === "yes");

                    if (pwr !== "yes") {
                        tab3.btState = "OFF";
                        tab3.btName = "已關閉";
                    } else if (dev !== "") {
                        tab3.btState = "CONN";
                        tab3.btName = dev;
                    } else {
                        tab3.btState = "ON";
                        tab3.btName = "未連線";
                    }
                }
            }
        }
    }

    Connections {
        target: rootContext
        function onIsUserIdleChanged() { tab3.refreshSleepBlockers(); }
        function onInputCooldownSecChanged() { tab3.refreshSleepBlockers(); }
        function onCaffeineActiveChanged() { tab3.refreshSleepBlockers(); }
        function onActiveAudioStreamsChanged() { tab3.refreshSleepBlockers(); }
        function onHasMediaBlockerChanged() { tab3.refreshSleepBlockers(); }
        function onGameSleepGuardEnabledChanged() { tab3.refreshSleepBlockers(); }
        function onHasGamepadBlockerChanged() { tab3.refreshSleepBlockers(); }
        function onGamepadBlockerTextChanged() { tab3.refreshSleepBlockers(); }
        function onGamepadConnectedCountChanged() { tab3.refreshSleepBlockers(); }
        function onHasGameProcessBlockerChanged() { tab3.refreshSleepBlockers(); }
        function onGameProcessBlockerTextChanged() { tab3.refreshSleepBlockers(); }
        function onHasGpuBlockerChanged() { tab3.refreshSleepBlockers(); }
        function onGpuUsagePercentChanged() { tab3.refreshSleepBlockers(); }
        function onHasGameModeBlockerChanged() { tab3.refreshSleepBlockers(); }
    }

    Timer {
        interval: 500; running: tab3.showSleepBlockers; repeat: true
        onTriggered: tab3.refreshSleepBlockers()
    }

    Timer {
        interval: 1500; running: true; repeat: true; triggeredOnStart: true
        onTriggered: {
            tab3.refreshSleepBlockers();
            if (!btStatusProc.running) btStatusProc.running = true;
            if (!pairReqReader.running) pairReqReader.running = true;
        }
    }

    Row {
        anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 16; spacing: 14
        readonly property real colW: (width - spacing) / 2

        // ============================================================
        // 左列：生產力與電源中樞 (原左下角完整保留)
        // ============================================================
        Rectangle {
            id: leftCol
            width: parent.colW
            implicitHeight: leftInner.implicitHeight + 24
            radius: 12; color: "#e6141418"; border.color: "#3f3f46"; border.width: 1

            Column {
                id: leftInner
                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 12
                spacing: 10

                Item {
                    width: parent.width; height: 18
                    Text {
                        anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                        text: "⬡ 生產力與電源中樞"
                        color: themeContext ? themeContext.geminiGold : "#fde047"
                        font.pixelSize: 10; font.bold: true
                    }
                    Row {
                        visible: tab3.stageMode !== 0
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 6
                        Rectangle {
                            visible: tab3.stageMode === 1
                            width: 56; height: 18; radius: 4; color: "#27272a"
                            Text { anchors.centerIn: parent; text: "🔄 重掃"; color: themeContext.geminiGold; font.pixelSize: 9 }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    tab3.wifiScanning = true;
                                    scanWifiProc.running = false;
                                    scanWifiProc.running = true;
                                }
                            }
                        }
                        Rectangle {
                            visible: tab3.stageMode === 2 && tab3.btState !== "OFF"
                            width: 62; height: 18; radius: 4; color: "#27272a"
                            Text { anchors.centerIn: parent; text: tab3.btScanning ? "⏳ 探測中" : "🔍 掃描"; color: themeContext.geminiPurple; font.pixelSize: 9 }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    tab3.btScanning = true;
                                    startScanBtProc.running = false;
                                    startScanBtProc.running = true;
                                }
                            }
                        }
                        Rectangle {
                            width: 56; height: 18; radius: 4; color: "#27272a"
                            Text { anchors.centerIn: parent; text: "返回預設"; color: "#e4e4e7"; font.pixelSize: 9 }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: tab3.stageMode = 0 }
                        }
                    }
                }

                // 藍牙設備請求授權卡片 (原版 CornerBottomLeft 保留)
                Rectangle {
                    visible: tab3.hasPairRequest
                    width: parent.width; height: 52; radius: 8
                    color: "#2e1065"; border.width: 1; border.color: themeContext.geminiPurple
                    Row {
                        anchors.fill: parent; anchors.margins: 8; spacing: 8
                        Column {
                            width: parent.width - 120; anchors.verticalCenter: parent.verticalCenter; spacing: 2
                            Text {
                                text: "📱 收到配對請求 (" + tab3.pairReqMac.slice(0, 8) + ")"
                                color: "#ffffff"; font.pixelSize: 10; font.bold: true
                            }
                            Text {
                                text: "密鑰: " + tab3.pairReqPasskey
                                color: themeContext.geminiGold; font.family: "monospace"; font.pixelSize: 10; font.bold: true
                            }
                        }
                        Row {
                            spacing: 6; anchors.verticalCenter: parent.verticalCenter
                            Rectangle {
                                width: 50; height: 24; radius: 5; color: "#166534"
                                Text { anchors.centerIn: parent; text: "同意"; color: "#86efac"; font.pixelSize: 9; font.bold: true }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        cmdRunner.run("echo 'yes' > /tmp/bt_ctl_fifo; bluetoothctl trust " + tab3.pairReqMac + "; rm -f /tmp/bt_pair_request");
                                        tab3.hasPairRequest = false;
                                    }
                                }
                            }
                            Rectangle {
                                width: 50; height: 24; radius: 5; color: "#7f1d1d"
                                Text { anchors.centerIn: parent; text: "拒絕"; color: "#fca5a5"; font.pixelSize: 9; font.bold: true }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        cmdRunner.run("echo 'no' > /tmp/bt_ctl_fifo; rm -f /tmp/bt_pair_request");
                                        tab3.hasPairRequest = false;
                                    }
                                }
                            }
                        }
                    }
                }

                // Stage 0：睡眠阻擋診斷 + 咖啡因/定時休眠 + 音量滑塊
                Column {
                    visible: tab3.stageMode === 0
                    width: parent.width; spacing: 8

                    Rectangle {
                        id: sleepBlockersBox
                        visible: tab3.showSleepBlockers
                        width: parent.width; height: Math.max(46, sleepBlockersCol.implicitHeight + 12); radius: 8
                        color: "#121216"; border.color: "#2e2e36"; border.width: 1
                        Column {
                            id: sleepBlockersCol
                            anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 6; spacing: 4
                            Item {
                                width: parent.width; height: 18
                                Text {
                                    anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                                    text: "🛡️ 當前阻擋睡眠的動作"
                                    color: "#71717a"; font.pixelSize: 9; font.bold: true
                                }
                                Rectangle {
                                    id: gameGuardBtn
                                    readonly property bool guardOn: !rootContext || rootContext.gameSleepGuardEnabled !== false
                                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                    width: gameGuardRow.implicitWidth + 10; height: 16; radius: 4
                                    color: gameGuardBtn.guardOn ? "#052e16" : "#27272a"
                                    border.color: gameGuardBtn.guardOn ? "#10b981" : "#52525b"
                                    border.width: 1
                                    Row {
                                        id: gameGuardRow
                                        anchors.centerIn: parent; spacing: 3
                                        Text {
                                            text: gameGuardBtn.guardOn ? "●" : "○"
                                            color: gameGuardBtn.guardOn ? "#34d399" : "#71717a"
                                            font.pixelSize: 8; anchors.verticalCenter: parent.verticalCenter
                                        }
                                        Text {
                                            text: "🎮 遊戲/顯卡/手柄防休眠"
                                            color: gameGuardBtn.guardOn ? "#6ee7b7" : "#a1a1aa"
                                            font.pixelSize: 8; font.bold: true; anchors.verticalCenter: parent.verticalCenter
                                        }
                                    }
                                    MouseArea {
                                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (!rootContext) return;
                                            rootContext.gameSleepGuardEnabled = !rootContext.gameSleepGuardEnabled;
                                            tab3.refreshSleepBlockers();
                                            if (soundContext) soundContext.play(themeContext.soundClick);
                                        }
                                    }
                                }
                            }
                            Repeater {
                                model: tab3.sleepBlockerList
                                Rectangle {
                                    required property var modelData
                                    width: parent.width; height: 20; radius: 5; color: "#18181b"
                                    Row {
                                        anchors.fill: parent; anchors.leftMargin: 6; anchors.rightMargin: 6; spacing: 6
                                        Text { text: modelData.icon; font.pixelSize: 10; anchors.verticalCenter: parent.verticalCenter }
                                        Rectangle {
                                            id: tagPill
                                            width: tagT.implicitWidth + 8; height: 14; radius: 3; color: "#27272a"; anchors.verticalCenter: parent.verticalCenter
                                            Text { id: tagT; anchors.centerIn: parent; text: modelData.tag; color: modelData.col; font.pixelSize: 8; font.bold: true }
                                        }
                                        Text {
                                            text: modelData.title
                                            color: "#e4e4e7"; font.pixelSize: 9
                                            width: Math.max(80, parent.width - tagPill.width - 28)
                                            elide: Text.ElideRight
                                            anchors.verticalCenter: parent.verticalCenter
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // 破曉無眠 & 漏刻入眠
                    Rectangle {
                        width: parent.width; height: 38; radius: 8; color: "#18181b"
                        border.color: tab3.showSleepBlockers ? themeContext.geminiCyan : ((rootContext && rootContext.caffeineActive) ? themeContext.geminiGold : "#27272a")
                        border.width: 1

                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: { tab3.refreshSleepBlockers(); tab3.showSleepBlockers = !tab3.showSleepBlockers; }
                        }

                        Item {
                            anchors.fill: parent; anchors.leftMargin: 10; anchors.rightMargin: 10
                            Text {
                                anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                                text: (tab3.showSleepBlockers ? "▴ " : "▸ ") + ((rootContext && rootContext.caffeineActive) ? "☕ 破曉無眠 (常亮)" : ("🌙 漏刻入眠 (" + (rootContext ? rootContext.sleepMinutes : 30) + "分睡眠)"))
                                color: (rootContext && rootContext.caffeineActive) ? themeContext.geminiGold : "#e4e4e7"
                                font.pixelSize: 11; font.bold: true
                            }
                            Row {
                                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 8
                                Rectangle {
                                    width: 34; height: 18; radius: 9
                                    color: (rootContext && rootContext.caffeineActive) ? themeContext.geminiGold : "#3f3f46"
                                    Rectangle {
                                        width: 14; height: 14; radius: 7; color: "#ffffff"; y: 2
                                        x: (rootContext && rootContext.caffeineActive) ? 18 : 2
                                        Behavior on x { NumberAnimation { duration: 75 } }
                                    }
                                    MouseArea {
                                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (!rootContext) return;
                                            rootContext.caffeineActive = !rootContext.caffeineActive;
                                            rootContext.sleepCountdown = rootContext.sleepMinutes * 60;
                                            rootContext.saveCoords();
                                        }
                                    }
                                }

                                Rectangle {
                                    width: 48; height: 20; radius: 5; color: "#27272a"; border.color: "#3f3f46"; border.width: 1
                                    Text {
                                        anchors.centerIn: parent; text: tab3.formatCountdown()
                                        color: (rootContext && rootContext.caffeineActive) ? "#a1a1aa" : themeContext.geminiCyan
                                        font.family: "monospace"; font.pixelSize: 10; font.bold: true
                                    }
                                    MouseArea {
                                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (!rootContext) return;
                                            if (rootContext.caffeineActive) {
                                                rootContext.caffeineActive = false;
                                            } else {
                                                var presets = [5, 10, 15, 30, 60];
                                                var idx = presets.indexOf(rootContext.sleepMinutes);
                                                rootContext.sleepMinutes = presets[(idx + 1) % presets.length];
                                            }
                                            rootContext.sleepCountdown = rootContext.sleepMinutes * 60;
                                            rootContext.saveCoords();
                                        }
                                        onWheel: function(wheel) {
                                            if (!rootContext) return;
                                            rootContext.caffeineActive = false;
                                            var d = wheel.angleDelta.y > 0 ? 1 : -1;
                                            rootContext.sleepMinutes = Math.max(1, Math.min(120, rootContext.sleepMinutes + d));
                                            rootContext.sleepCountdown = rootContext.sleepMinutes * 60;
                                            rootContext.saveCoords();
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // 可增刪自定義音頻設備音量控制（1~20路，硬件輸出 / PipeWire 虛擬模塊）
                    Rectangle {
                        id: volCardBox
                        readonly property int slotCount: (rootContext && rootContext.volumeSlots && rootContext.volumeSlots.length > 0)
                            ? rootContext.volumeSlots.length
                            : 3
                        width: parent.width
                        implicitHeight: volCardCol.implicitHeight + 14
                        radius: 8; color: "#18181b"
                        border.color: tab3.activeVolPickerSlot >= 0 ? themeContext.geminiCyan : "#27272a"
                        border.width: 1

                        Column {
                            id: volCardCol
                            anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                            anchors.margins: 7; anchors.leftMargin: 10; anchors.rightMargin: 10
                            spacing: 6

                            // 標題列 + 滾輪直調開關 + 通道數量加減按鈕 (1~20)
                            Item {
                                width: parent.width; height: 22
                                Row {
                                    anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; spacing: 5
                                    Text {
                                        text: "🎛️ 音頻設備音量"
                                        color: "#e4e4e7"; font.pixelSize: 11; font.bold: true
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                    Text {
                                        text: "(" + ((rootContext && rootContext.audioDevices) ? rootContext.audioDevices.length : 0) + ")"
                                        color: "#71717a"; font.family: "monospace"; font.pixelSize: 9
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                }
                                Row {
                                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 4
                                    // 僅 Shift+滾輪開關（預設開啟：打開=只有 Shift+滾輪可調；關閉=直接滾輪可調）
                                    Rectangle {
                                        id: wheelModeBtn
                                        readonly property bool isShiftOnly: !rootContext || rootContext.volumeShiftOnly !== false
                                        width: wheelModeRow.implicitWidth + 10; height: 18; radius: 5
                                        color: isShiftOnly ? "#052e16" : "#27272a"
                                        border.color: isShiftOnly ? "#10b981" : "#52525b"
                                        border.width: 1
                                        Row {
                                            id: wheelModeRow
                                            anchors.centerIn: parent; spacing: 3
                                            Rectangle {
                                                width: 5; height: 5; radius: 2.5
                                                anchors.verticalCenter: parent.verticalCenter
                                                color: wheelModeBtn.isShiftOnly ? "#34d399" : "#71717a"
                                            }
                                            Text {
                                                text: "僅Shift"
                                                color: wheelModeBtn.isShiftOnly ? "#6ee7b7" : "#a1a1aa"
                                                font.pixelSize: 9; font.bold: true
                                                anchors.verticalCenter: parent.verticalCenter
                                            }
                                        }
                                        MouseArea {
                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (!rootContext) return;
                                                rootContext.volumeShiftOnly = !rootContext.volumeShiftOnly;
                                                rootContext.saveCoords();
                                                if (soundContext) soundContext.play(themeContext.soundClick);
                                            }
                                        }
                                    }
                                    Rectangle {
                                        width: 18; height: 18; radius: 4
                                        color: volCardBox.slotCount > 1 ? "#27272a" : "#1c1c21"
                                        border.color: volCardBox.slotCount > 1 ? "#3f3f46" : "#27272a"
                                        border.width: 1
                                        opacity: volCardBox.slotCount > 1 ? 1.0 : 0.45
                                        Text { anchors.centerIn: parent; text: "−"; color: "#fca5a5"; font.pixelSize: 11; font.bold: true }
                                        MouseArea {
                                            enabled: volCardBox.slotCount > 1
                                            anchors.fill: parent; cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                            onClicked: {
                                                if (!rootContext) return;
                                                if (tab3.activeVolPickerSlot >= volCardBox.slotCount - 1) {
                                                    tab3.activeVolPickerSlot = -1;
                                                }
                                                rootContext.removeVolumeSlot();
                                            }
                                        }
                                    }
                                    Text {
                                        text: volCardBox.slotCount + "/20"
                                        color: "#a1a1aa"; font.family: "monospace"; font.pixelSize: 9; font.bold: true
                                        anchors.verticalCenter: parent.verticalCenter
                                        horizontalAlignment: Text.AlignHCenter
                                        width: 26
                                    }
                                    Rectangle {
                                        width: 18; height: 18; radius: 4
                                        color: volCardBox.slotCount < 20 ? "#27272a" : "#1c1c21"
                                        border.color: volCardBox.slotCount < 20 ? "#3f3f46" : "#27272a"
                                        border.width: 1
                                        opacity: volCardBox.slotCount < 20 ? 1.0 : 0.45
                                        Text { anchors.centerIn: parent; text: "+"; color: "#6ee7b7"; font.pixelSize: 11; font.bold: true }
                                        MouseArea {
                                            enabled: volCardBox.slotCount < 20
                                            anchors.fill: parent; cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                            onClicked: {
                                                if (rootContext) rootContext.addVolumeSlot();
                                            }
                                        }
                                    }
                                    Rectangle {
                                        width: refreshAudioTxt.implicitWidth + 10; height: 18; radius: 5
                                        color: "#27272a"; border.color: "#3f3f46"; border.width: 1
                                        Text {
                                            id: refreshAudioTxt
                                            anchors.centerIn: parent
                                            text: "🔄 掃描"
                                            color: themeContext.geminiCyan; font.pixelSize: 9; font.bold: true
                                        }
                                        MouseArea {
                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            onClicked: if (rootContext) rootContext.refreshAudioDevices()
                                        }
                                    }
                                }
                            }

                            // 動態音頻設備滑塊 (1~20條)
                            Repeater {
                                model: volCardBox.slotCount
                                Rectangle {
                                    id: slotRowBox
                                    required property int index
                                    readonly property var slotCfg: (rootContext && rootContext.volumeSlots && index < rootContext.volumeSlots.length)
                                        ? rootContext.volumeSlots[index]
                                        : { "device": "", "label": "通道 " + (index + 1) }
                                    readonly property var slotState: (rootContext && rootContext.volumeStates && index < rootContext.volumeStates.length)
                                        ? rootContext.volumeStates[index]
                                        : { "vol": 0, "muted": false, "online": false, "label": "未指定", "isVirtual": false, "isDefault": false, "kind": "sink" }
                                    readonly property string devId: String(slotCfg.device || "")
                                    readonly property bool hasDevice: devId !== ""
                                    readonly property bool isPickerTarget: tab3.activeVolPickerSlot === index
                                    readonly property color accentCol: tab3.slotAccentColor(index)

                                    width: parent.width
                                    implicitHeight: slotInnerCol.implicitHeight + 8
                                    radius: 6
                                    color: isPickerTarget ? "#131b26" : "#121216"
                                    border.color: isPickerTarget ? accentCol : "#23232a"
                                    border.width: 1

                                    Column {
                                        id: slotInnerCol
                                        anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                        anchors.margins: 4; anchors.leftMargin: 7; anchors.rightMargin: 7
                                        spacing: 4

                                        // 設備選擇欄
                                        Item {
                                            width: parent.width; height: 18
                                            Row {
                                                anchors.left: parent.left; anchors.right: slotStatusBadge.left; anchors.rightMargin: 6
                                                anchors.verticalCenter: parent.verticalCenter; spacing: 5

                                                Rectangle {
                                                    width: 20; height: 15; radius: 4
                                                    color: slotRowBox.hasDevice ? "#1e293b" : "#27272a"
                                                    border.color: slotRowBox.hasDevice ? slotRowBox.accentCol : "#3f3f46"
                                                    border.width: 1
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    Text {
                                                        anchors.centerIn: parent
                                                        text: String(slotRowBox.index + 1)
                                                        color: slotRowBox.hasDevice ? slotRowBox.accentCol : "#71717a"
                                                        font.family: "monospace"; font.pixelSize: 9; font.bold: true
                                                    }
                                                }

                                                Rectangle {
                                                    visible: slotRowBox.hasDevice
                                                    width: typeTagTxt.implicitWidth + 8; height: 15; radius: 4
                                                    color: slotRowBox.devId === "@DEFAULT_SINK@" ? "#172554"
                                                        : (slotRowBox.slotState.isVirtual ? "#2e1065" : "#052e16")
                                                    border.color: slotRowBox.devId === "@DEFAULT_SINK@" ? "#38bdf8"
                                                        : (slotRowBox.slotState.isVirtual ? "#c084fc" : "#34d399")
                                                    border.width: 1
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    Text {
                                                        id: typeTagTxt
                                                        anchors.centerIn: parent
                                                        text: slotRowBox.devId === "@DEFAULT_SINK@" ? "預設"
                                                            : (slotRowBox.slotState.kind === "source" ? "虛擬源"
                                                            : (slotRowBox.slotState.isVirtual ? "虛擬" : "硬件"))
                                                        color: slotRowBox.devId === "@DEFAULT_SINK@" ? "#7dd3fc"
                                                            : (slotRowBox.slotState.isVirtual ? "#e9d5ff" : "#6ee7b7")
                                                        font.pixelSize: 8; font.bold: true
                                                    }
                                                }

                                                Text {
                                                    width: Math.max(40, parent.width - 78)
                                                    elide: Text.ElideRight
                                                    text: (slotRowBox.slotState.label || slotRowBox.slotCfg.label || "點擊選擇音頻設備") + (slotRowBox.isPickerTarget ? " ▴" : " ▾")
                                                    color: slotRowBox.hasDevice ? "#e4e4e7" : "#71717a"
                                                    font.pixelSize: 10; font.bold: slotRowBox.hasDevice
                                                    anchors.verticalCenter: parent.verticalCenter
                                                }
                                            }

                                            Row {
                                                id: slotStatusBadge
                                                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 4
                                                Rectangle {
                                                    width: 6; height: 6; radius: 3
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    color: !slotRowBox.hasDevice ? "#52525b"
                                                        : (slotRowBox.slotState.online ? "#4ade80" : "#f59e0b")
                                                }
                                                Text {
                                                    visible: slotRowBox.hasDevice && !slotRowBox.slotState.online
                                                    text: "離線"
                                                    color: "#fbbf24"; font.pixelSize: 8; font.bold: true
                                                    anchors.verticalCenter: parent.verticalCenter
                                                }
                                            }

                                            MouseArea {
                                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    var nextSlot = tab3.activeVolPickerSlot === slotRowBox.index ? -1 : slotRowBox.index;
                                                    tab3.activeVolPickerSlot = nextSlot;
                                                    if (nextSlot >= 0 && rootContext) rootContext.refreshAudioDevices();
                                                }
                                            }
                                        }

                                        // 靜音按鈕 + 滑塊 + 百分比（開啟「僅Shift」時僅 Shift+滾輪可調；關閉「僅Shift」時直接滾輪可調）
                                        Row {
                                            id: volSliderRow
                                            width: parent.width; height: 22; spacing: 8
                                            function handleVolWheel(w) {
                                                var shiftOnly = !rootContext || rootContext.volumeShiftOnly !== false;
                                                var hasShift = !!(w.modifiers & Qt.ShiftModifier);
                                                if (!volControl || !slotRowBox.hasDevice || (shiftOnly && !hasShift)) {
                                                    w.accepted = false;
                                                    return;
                                                }
                                                var dy = (w.angleDelta && w.angleDelta.y !== 0)
                                                    ? w.angleDelta.y
                                                    : (w.pixelDelta ? w.pixelDelta.y : 0);
                                                if (dy === 0) {
                                                    w.accepted = false;
                                                    return;
                                                }
                                                w.accepted = true;
                                                var cur = Number(slotRowBox.slotState.vol) || 0;
                                                var step = dy > 0 ? 5 : -5;
                                                volControl.setSlotVolume(slotRowBox.index, cur + step);
                                            }
                                            Text {
                                                text: (!slotRowBox.hasDevice) ? "🔈" : (slotRowBox.slotState.muted ? "🔇" : "🔊")
                                                font.pixelSize: 13
                                                opacity: slotRowBox.hasDevice ? 1.0 : 0.45
                                                anchors.verticalCenter: parent.verticalCenter
                                                MouseArea {
                                                    enabled: slotRowBox.hasDevice
                                                    anchors.fill: parent; cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                                    onClicked: if (volControl) volControl.toggleSlotMute(slotRowBox.index)
                                                    onWheel: function(w) { volSliderRow.handleVolWheel(w); }
                                                }
                                            }
                                            Item {
                                                id: slotTrack
                                                width: parent.width - 62; height: 22; anchors.verticalCenter: parent.verticalCenter
                                                Rectangle {
                                                    anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 6; radius: 3; color: "#27272a"
                                                    Rectangle {
                                                        height: parent.height; radius: 3
                                                        width: slotRowBox.hasDevice ? (parent.width * (Math.max(0, Math.min(100, Number(slotRowBox.slotState.vol) || 0)) / 100.0)) : 0
                                                        color: (!slotRowBox.hasDevice || slotRowBox.slotState.muted) ? "#52525b" : slotRowBox.accentCol
                                                    }
                                                }
                                                MouseArea {
                                                    enabled: slotRowBox.hasDevice
                                                    anchors.fill: parent; cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                                    function applySlotVol(mx) {
                                                        if (!volControl || slotTrack.width <= 0) return;
                                                        volControl.setSlotVolume(slotRowBox.index, (mx / slotTrack.width) * 100.0);
                                                    }
                                                    onPressed: function(m) { applySlotVol(m.x) }
                                                    onPositionChanged: function(m) { if (pressed) applySlotVol(m.x) }
                                                    onWheel: function(w) { volSliderRow.handleVolWheel(w); }
                                                }
                                            }
                                            Text {
                                                text: slotRowBox.hasDevice ? ((Number(slotRowBox.slotState.vol) || 0) + "%") : "--"
                                                color: slotRowBox.hasDevice ? (slotRowBox.slotState.muted ? "#71717a" : "#d4d4d8") : "#52525b"
                                                font.family: "monospace"; font.pixelSize: 10; font.bold: true
                                                width: 32; height: 22; verticalAlignment: Text.AlignVCenter; horizontalAlignment: Text.AlignRight; anchors.verticalCenter: parent.verticalCenter
                                                MouseArea {
                                                    enabled: slotRowBox.hasDevice
                                                    anchors.fill: parent
                                                    acceptedButtons: Qt.NoButton
                                                    onWheel: function(w) { volSliderRow.handleVolWheel(w); }
                                                }
                                            }
                                        }

                                        // 內嵌設備選擇抽屜 (展開於當前點擊通道下方)
                                        Rectangle {
                                            visible: slotRowBox.isPickerTarget
                                            width: parent.width
                                            implicitHeight: slotRowBox.isPickerTarget ? (devPickerWrap.implicitHeight + 12) : 0
                                            radius: 6; color: "#0f1014"
                                            border.color: slotRowBox.accentCol
                                            border.width: 1

                                            Column {
                                                id: devPickerWrap
                                                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                                anchors.margins: 6
                                                spacing: 5

                                                Item {
                                                    width: parent.width; height: 20
                                                    Text {
                                                        anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                                                        text: "選擇通道 " + (slotRowBox.index + 1) + " 音頻設備"
                                                        color: "#e4e4e7"; font.pixelSize: 10; font.bold: true
                                                    }
                                                    Row {
                                                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 4
                                                        Rectangle {
                                                            visible: volCardBox.slotCount > 1
                                                            width: delSlotTxt.implicitWidth + 10; height: 18; radius: 4
                                                            color: "#450a0a"; border.color: "#7f1d1d"; border.width: 1
                                                            Text { id: delSlotTxt; anchors.centerIn: parent; text: "刪除"; color: "#fca5a5"; font.pixelSize: 9; font.bold: true }
                                                            MouseArea {
                                                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                                onClicked: {
                                                                    var targetIdx = slotRowBox.index;
                                                                    tab3.activeVolPickerSlot = -1;
                                                                    if (rootContext) rootContext.removeVolumeSlot(targetIdx);
                                                                }
                                                            }
                                                        }
                                                        Rectangle {
                                                            width: clearSlotTxt.implicitWidth + 10; height: 18; radius: 4
                                                            color: "#27272a"; border.color: "#3f3f46"; border.width: 1
                                                            Text { id: clearSlotTxt; anchors.centerIn: parent; text: "清空"; color: "#a1a1aa"; font.pixelSize: 9; font.bold: true }
                                                            MouseArea {
                                                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                                onClicked: {
                                                                    if (rootContext) {
                                                                        rootContext.setVolumeSlotDevice(slotRowBox.index, "", "通道 " + (slotRowBox.index + 1) + " (未指定)");
                                                                    }
                                                                    tab3.activeVolPickerSlot = -1;
                                                                }
                                                            }
                                                        }
                                                        Rectangle {
                                                            width: 20; height: 18; radius: 4; color: "#27272a"; border.color: "#3f3f46"; border.width: 1
                                                            Text { anchors.centerIn: parent; text: "✕"; color: "#fda4af"; font.pixelSize: 9; font.bold: true }
                                                            MouseArea {
                                                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                                onClicked: tab3.activeVolPickerSlot = -1
                                                            }
                                                        }
                                                    }
                                                }

                                                Flickable {
                                                    width: parent.width
                                                    height: Math.min(200, pickerListCol.implicitHeight)
                                                    contentHeight: pickerListCol.implicitHeight
                                                    clip: true
                                                    boundsBehavior: Flickable.StopAtBounds

                                                    Column {
                                                        id: pickerListCol
                                                        width: parent.width
                                                        spacing: 3

                                                        // 系統預設主輸出選項
                                                        Rectangle {
                                                            readonly property bool isSelected: slotRowBox.devId === "@DEFAULT_SINK@"
                                                            width: parent.width; height: 28; radius: 5
                                                            color: isSelected ? "#172554" : "#18181b"
                                                            border.color: isSelected ? themeContext.geminiCyan : "#27272a"
                                                            border.width: 1
                                                            Row {
                                                                anchors.fill: parent; anchors.leftMargin: 7; anchors.rightMargin: 7; spacing: 6
                                                                Rectangle {
                                                                    width: 30; height: 15; radius: 4; color: "#0c4a6e"; border.color: "#38bdf8"; border.width: 1
                                                                    anchors.verticalCenter: parent.verticalCenter
                                                                    Text { anchors.centerIn: parent; text: "預設"; color: "#bae6fd"; font.pixelSize: 8; font.bold: true }
                                                                }
                                                                Text {
                                                                    width: parent.width - 78
                                                                    elide: Text.ElideRight
                                                                    text: "⭐ 系統預設主輸出 (@DEFAULT_SINK@)"
                                                                    color: "#f4f4f5"; font.pixelSize: 10; font.bold: true
                                                                    anchors.verticalCenter: parent.verticalCenter
                                                                }
                                                                Text {
                                                                    text: isSelected ? "✓" : ((rootContext ? rootContext.systemVolume : 50) + "%")
                                                                    color: isSelected ? themeContext.geminiCyan : "#71717a"
                                                                    font.family: "monospace"; font.pixelSize: 9; font.bold: true
                                                                    width: 30; horizontalAlignment: Text.AlignRight
                                                                    anchors.verticalCenter: parent.verticalCenter
                                                                }
                                                            }
                                                            MouseArea {
                                                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                                onClicked: {
                                                                    if (rootContext) {
                                                                        rootContext.setVolumeSlotDevice(slotRowBox.index, "@DEFAULT_SINK@", "預設主輸出");
                                                                    }
                                                                    tab3.activeVolPickerSlot = -1;
                                                                }
                                                            }
                                                        }

                                                        // 系統掃描到的真實硬件與 PipeWire 虛擬模塊
                                                        Repeater {
                                                            model: (rootContext && rootContext.audioDevices) ? rootContext.audioDevices : []
                                                            Rectangle {
                                                                required property var modelData
                                                                readonly property bool isSelected: slotRowBox.devId === String(modelData.id || "")
                                                                width: parent.width; height: 34; radius: 5
                                                                color: isSelected ? "#172554" : "#18181b"
                                                                border.color: isSelected ? themeContext.geminiCyan : "#27272a"
                                                                border.width: 1

                                                                Row {
                                                                    anchors.fill: parent; anchors.leftMargin: 7; anchors.rightMargin: 7; spacing: 6
                                                                    Rectangle {
                                                                        width: 30; height: 16; radius: 4
                                                                        color: modelData.kind === "source" ? "#451a03" : (modelData.isVirtual ? "#2e1065" : "#052e16")
                                                                        border.color: modelData.kind === "source" ? "#f59e0b" : (modelData.isVirtual ? "#c084fc" : "#34d399")
                                                                        border.width: 1
                                                                        anchors.verticalCenter: parent.verticalCenter
                                                                        Text {
                                                                            anchors.centerIn: parent
                                                                            text: modelData.kind === "source" ? "音源" : (modelData.isVirtual ? "虛擬" : "硬件")
                                                                            color: modelData.kind === "source" ? "#fde68a" : (modelData.isVirtual ? "#e9d5ff" : "#6ee7b7")
                                                                            font.pixelSize: 8; font.bold: true
                                                                        }
                                                                    }
                                                                    Column {
                                                                        width: parent.width - 78
                                                                        anchors.verticalCenter: parent.verticalCenter
                                                                        spacing: 1
                                                                        Text {
                                                                            width: parent.width; elide: Text.ElideRight
                                                                            text: String(modelData.desc || modelData.name || "Unknown")
                                                                            color: "#f4f4f5"; font.pixelSize: 10; font.bold: true
                                                                        }
                                                                        Text {
                                                                            width: parent.width; elide: Text.ElideRight
                                                                            text: String(modelData.name || "")
                                                                            color: "#71717a"; font.family: "monospace"; font.pixelSize: 8
                                                                        }
                                                                    }
                                                                    Text {
                                                                        text: isSelected ? "✓" : ((modelData.muted ? "🔇" : (modelData.vol + "%")))
                                                                        color: isSelected ? themeContext.geminiCyan : "#a1a1aa"
                                                                        font.family: "monospace"; font.pixelSize: 9; font.bold: true
                                                                        width: 30; horizontalAlignment: Text.AlignRight
                                                                        anchors.verticalCenter: parent.verticalCenter
                                                                    }
                                                                }

                                                                MouseArea {
                                                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                                    onClicked: {
                                                                        if (rootContext) {
                                                                            rootContext.setVolumeSlotDevice(slotRowBox.index, modelData.id, modelData.desc || modelData.name);
                                                                        }
                                                                        tab3.activeVolPickerSlot = -1;
                                                                    }
                                                                }
                                                            }
                                                        }

                                                        Text {
                                                            visible: !rootContext || !rootContext.audioDevices || rootContext.audioDevices.length === 0
                                                            width: parent.width
                                                            text: "⚠️ 未掃描到額外 PipeWire / PulseAudio 設備（狀態: " + (rootContext ? rootContext.audioProbeStatus : "無上下文") + " · 點擊「🔄 掃描設備」）"
                                                            color: "#71717a"; font.pixelSize: 9; wrapMode: Text.WordWrap
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Push-to-Mute 按住靜音開關與鍵位配置
                    Rectangle {
                        readonly property bool ptmOn: !!(rootContext && rootContext.ptmEnabled)
                        readonly property bool ptmRunning: !!(rootContext && rootContext.ptmRunningReal)
                        readonly property bool ptmActiveMute: !!(rootContext && rootContext.ptmMuted)
                        readonly property bool ptmTempSpeak: !!(rootContext && rootContext.ptmTempLive)
                        width: parent.width
                        implicitHeight: ptmCol.implicitHeight + 14
                        radius: 8
                        color: ptmTempSpeak ? "#064e3b" : (ptmActiveMute ? "#2a0a12" : "#18181b")
                        border.color: ptmTempSpeak ? "#34d399" : (ptmActiveMute ? "#fb7185" : ((ptmOn && ptmRunning) ? "#34d399" : (ptmOn ? "#f59e0b" : (tab3.ptmKeyPickerOpen ? themeContext.geminiCyan : "#27272a"))))
                        border.width: 1

                        Column {
                            id: ptmCol
                            anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                            anchors.margins: 7; anchors.leftMargin: 10; anchors.rightMargin: 10
                            spacing: 7

                            Item {
                                width: parent.width; height: 24
                                Row {
                                    anchors.left: parent.left; anchors.right: ptmRightRow.left; anchors.rightMargin: 6
                                    anchors.verticalCenter: parent.verticalCenter; spacing: 6
                                    Text {
                                        width: parent.width
                                        elide: Text.ElideRight
                                        text: (rootContext && rootContext.ptmTempLive)
                                            ? "🎙️🔊 暫時解除靜音中 (鬆開鎖回)"
                                            : ((rootContext && rootContext.ptmMuted)
                                                ? (rootContext.ptmLockedMuted ? "🎙️🔒 持續靜音鎖定中" : "🎙️✕ 麥克風靜音中")
                                                : ((rootContext && rootContext.ptmEnabled)
                                                    ? (rootContext.ptmRunningReal
                                                        ? ((rootContext && rootContext.ptmToggleMode)
                                                            ? (rootContext.ptmComboPrefix() !== "" ? "🎙️ 單鍵切換 · 組合按住" : "🎙️ 切換靜音就緒")
                                                            : (rootContext.ptmComboPrefix() !== "" ? "🎙️ 按住 · 組合持續切換" : "🎙️ 按住靜音就緒"))
                                                        : "⚠️ Push-to-Mute 未運行 (點擊重試)")
                                                    : ((rootContext && rootContext.ptmToggleMode) ? "🎙️ Push-to-Mute (切換持續)" : "🎙️ Push-to-Mute (按住靜音)")))
                                        color: (rootContext && rootContext.ptmTempLive)
                                            ? "#6ee7b7"
                                            : ((rootContext && rootContext.ptmMuted)
                                                ? "#fda4af"
                                                : ((rootContext && rootContext.ptmEnabled)
                                                    ? (rootContext.ptmRunningReal ? "#6ee7b7" : "#fbbf24")
                                                    : "#e4e4e7"))
                                        font.pixelSize: 11; font.bold: true
                                        MouseArea {
                                            enabled: !!(rootContext && rootContext.ptmEnabled && !rootContext.ptmRunningReal)
                                            anchors.fill: parent
                                            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                                            onClicked: if (rootContext) rootContext.launchPtm()
                                        }
                                    }
                                }

                                Row {
                                    id: ptmRightRow
                                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 5

                                    Rectangle {
                                        visible: !!(rootContext && (rootContext.ptmMuted || rootContext.ptmLockedMuted))
                                        width: 36; height: 20; radius: 5; color: "#4c0519"; border.color: "#fb7185"; border.width: 1
                                        Text { anchors.centerIn: parent; text: "解除"; color: "#ffe4e6"; font.pixelSize: 9; font.bold: true }
                                        MouseArea {
                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            onClicked: if (rootContext) rootContext.ptmUnmuteNow()
                                        }
                                    }

                                    // 模式切換開關：按住靜音 vs 切換持續靜音
                                    Rectangle {
                                        readonly property bool isToggle: !!(rootContext && rootContext.ptmToggleMode)
                                        width: ptmModeTxt.implicitWidth + 12; height: 20; radius: 5
                                        color: isToggle ? "#2e1065" : "#27272a"
                                        border.color: isToggle ? themeContext.geminiPurple : "#3f3f46"
                                        border.width: 1
                                        Text {
                                            id: ptmModeTxt
                                            anchors.centerIn: parent
                                            text: parent.isToggle ? "切換" : "按住"
                                            color: parent.isToggle ? "#e9d5ff" : "#d4d4d8"
                                            font.pixelSize: 9; font.bold: true
                                        }
                                        MouseArea {
                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            onClicked: if (rootContext) rootContext.ptmToggleMode = !rootContext.ptmToggleMode
                                        }
                                    }

                                    Rectangle {
                                        width: ptmBadgeTxt.implicitWidth + 12; height: 20; radius: 5
                                        color: tab3.ptmKeyPickerOpen ? "#172554" : "#27272a"
                                        border.color: tab3.ptmKeyPickerOpen ? themeContext.geminiCyan : "#3f3f46"
                                        border.width: 1
                                        Text {
                                            id: ptmBadgeTxt
                                            anchors.centerIn: parent
                                            text: "鍵: " + tab3.ptmKeyDisplay(rootContext ? rootContext.ptmKey : "v") + (tab3.ptmKeyPickerOpen ? " ▴" : " ▾")
                                            color: tab3.ptmKeyPickerOpen ? themeContext.geminiCyan : themeContext.geminiGold
                                            font.family: "monospace"; font.pixelSize: 9; font.bold: true
                                        }
                                        MouseArea {
                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            onClicked: tab3.ptmKeyPickerOpen = !tab3.ptmKeyPickerOpen
                                        }
                                    }

                                    Rectangle {
                                        width: 34; height: 18; radius: 9
                                        color: (rootContext && rootContext.ptmEnabled) ? "#10b981" : "#3f3f46"
                                        Rectangle {
                                            width: 14; height: 14; radius: 7; color: "#ffffff"; y: 2
                                            x: (rootContext && rootContext.ptmEnabled) ? 18 : 2
                                            Behavior on x { NumberAnimation { duration: 75 } }
                                        }
                                        MouseArea {
                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            onClicked: if (rootContext) rootContext.ptmEnabled = !rootContext.ptmEnabled
                                        }
                                    }
                                }
                            }

                            // 組合鍵持續切換勾選框 (Shift / Ctrl / Alt)：單鍵按住靜音，勾選組合鍵+單鍵直接持久切換
                            Item {
                                width: parent.width; height: 22
                                Row {
                                    id: ptmComboChecksRow
                                    anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; spacing: 5
                                    Text {
                                        text: "組合持續:"
                                        color: "#a1a1aa"; font.pixelSize: 9; font.bold: true
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                    Repeater {
                                        model: [
                                            { "id": "shift", "label": "Shift" },
                                            { "id": "ctrl",  "label": "Ctrl" },
                                            { "id": "alt",   "label": "Alt" }
                                        ]
                                        Rectangle {
                                            id: cbItem
                                            required property var modelData
                                            readonly property bool isChecked: {
                                                if (!rootContext) return false;
                                                if (modelData.id === "shift") return !!rootContext.ptmComboShift;
                                                if (modelData.id === "ctrl") return !!rootContext.ptmComboCtrl;
                                                return !!rootContext.ptmComboAlt;
                                            }
                                            width: cbInner.implicitWidth + 10; height: 19; radius: 4
                                            color: isChecked ? "#1e1b4b" : "#121216"
                                            border.color: isChecked ? themeContext.geminiCyan : "#3f3f46"
                                            border.width: 1
                                            Row {
                                                id: cbInner
                                                anchors.centerIn: parent; spacing: 4
                                                Rectangle {
                                                    width: 10; height: 10; radius: 2
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    color: cbItem.isChecked ? themeContext.geminiCyan : "#09090b"
                                                    border.color: cbItem.isChecked ? themeContext.geminiCyan : "#52525b"
                                                    border.width: 1
                                                    Text {
                                                        visible: cbItem.isChecked
                                                        anchors.centerIn: parent
                                                        text: "✓"; color: "#09090b"; font.pixelSize: 8; font.bold: true
                                                    }
                                                }
                                                Text {
                                                    text: cbItem.modelData.label
                                                    color: cbItem.isChecked ? "#e0f2fe" : "#a1a1aa"
                                                    font.family: "monospace"; font.pixelSize: 9; font.bold: true
                                                    anchors.verticalCenter: parent.verticalCenter
                                                }
                                            }
                                            MouseArea {
                                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    if (!rootContext) return;
                                                    if (modelData.id === "shift") rootContext.ptmComboShift = !rootContext.ptmComboShift;
                                                    else if (modelData.id === "ctrl") rootContext.ptmComboCtrl = !rootContext.ptmComboCtrl;
                                                    else rootContext.ptmComboAlt = !rootContext.ptmComboAlt;
                                                    if (soundContext) soundContext.play(themeContext.soundClick);
                                                }
                                            }
                                        }
                                    }
                                }

                                Text {
                                    anchors.left: ptmComboChecksRow.right; anchors.leftMargin: 6
                                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                    horizontalAlignment: Text.AlignRight
                                    elide: Text.ElideRight
                                    readonly property string prefix: rootContext ? rootContext.ptmComboPrefix() : ""
                                    readonly property string kDisp: tab3.ptmKeyDisplay(rootContext ? rootContext.ptmKey : "v")
                                    readonly property bool isTog: !!(rootContext && rootContext.ptmToggleMode)
                                    text: prefix !== ""
                                        ? (prefix + kDisp + (isTog ? " 按住 · " : " 鎖定 · ") + kDisp + (isTog ? " 鎖定" : " 按住"))
                                        : (isTog ? "未勾選 (單鍵切換)" : "未勾選 (單鍵按住)")
                                    color: prefix !== "" ? themeContext.geminiGold : "#52525b"
                                    font.family: "monospace"; font.pixelSize: 8; font.bold: prefix !== ""
                                }
                            }

                            Rectangle {
                                visible: tab3.ptmKeyPickerOpen
                                width: parent.width
                                implicitHeight: ptmPickerCol.implicitHeight + 12
                                radius: 6; color: "#121216"; border.color: "#2e2e36"; border.width: 1

                                Column {
                                    id: ptmPickerCol
                                    anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                    anchors.margins: 6
                                    spacing: 6

                                    Flow {
                                        width: parent.width; spacing: 4
                                        Repeater {
                                            model: [
                                                { "k": "space", "label": "SPACE" },
                                                { "k": "v", "label": "V" },
                                                { "k": "capslock", "label": "CAPS" },
                                                { "k": "grave", "label": "`" },
                                                { "k": "b", "label": "B" },
                                                { "k": "f4", "label": "F4" },
                                                { "k": "f8", "label": "F8" },
                                                { "k": "ralt", "label": "RALT" },
                                                { "k": "rctrl", "label": "RCTRL" },
                                                { "k": "lsuper", "label": "SUPER" },
                                                { "k": "mouse4", "label": "側鍵4" },
                                                { "k": "mouse5", "label": "側鍵5" },
                                                { "k": "mousemiddle", "label": "中鍵" }
                                            ]
                                            Rectangle {
                                                required property var modelData
                                                readonly property bool activeKey: rootContext && rootContext.ptmKey === modelData.k
                                                width: presetTxt.implicitWidth + 12; height: 20; radius: 5
                                                color: activeKey ? "#064e3b" : "#1f1f24"
                                                border.color: activeKey ? "#34d399" : "#3f3f46"
                                                border.width: 1
                                                Text {
                                                    id: presetTxt
                                                    anchors.centerIn: parent
                                                    text: modelData.label
                                                    color: activeKey ? "#6ee7b7" : "#d4d4d8"
                                                    font.family: "monospace"; font.pixelSize: 9; font.bold: true
                                                }
                                                MouseArea {
                                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                    onClicked: {
                                                        if (rootContext) rootContext.setPtmKey(modelData.k);
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    Row {
                                        width: parent.width; height: 24; spacing: 6
                                        Rectangle {
                                            width: parent.width - 52; height: 24; radius: 5
                                            color: "#09090b"; border.color: ptmCustomInput.activeFocus ? themeContext.geminiCyan : "#3f3f46"; border.width: 1
                                            TextInput {
                                                id: ptmCustomInput
                                                anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8
                                                verticalAlignment: TextInput.AlignVCenter
                                                color: "#f4f4f5"; font.family: "monospace"; font.pixelSize: 10
                                                clip: true; selectByMouse: true
                                                Text {
                                                    visible: ptmCustomInput.text.length === 0
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: "自定義: a-z, f1-f12, super, capslock, mouse4..."
                                                    color: "#52525b"; font.pixelSize: 9
                                                }
                                                onAccepted: {
                                                    if (rootContext && rootContext.setPtmKey(ptmCustomInput.text)) {
                                                        ptmCustomInput.text = "";
                                                    }
                                                }
                                            }
                                        }
                                        Rectangle {
                                            width: 46; height: 24; radius: 5
                                            color: "#065f46"; border.color: "#34d399"; border.width: 1
                                            Text { anchors.centerIn: parent; text: "確定"; color: "#ecfdf5"; font.pixelSize: 9; font.bold: true }
                                            MouseArea {
                                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    if (rootContext && rootContext.setPtmKey(ptmCustomInput.text)) {
                                                        ptmCustomInput.text = "";
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    Item {
                                        width: parent.width; height: 20
                                        Text {
                                            anchors.left: parent.left; anchors.right: ptmTestBtn.left; anchors.rightMargin: 6
                                            anchors.verticalCenter: parent.verticalCenter
                                            elide: Text.ElideRight
                                            font.family: "monospace"; font.pixelSize: 8
                                            color: (rootContext && rootContext.ptmLastError) ? "#fda4af" : "#71717a"
                                            text: (rootContext && rootContext.ptmLastError)
                                                ? ("ERR: " + rootContext.ptmLastError)
                                                : ((rootContext && rootContext.ptmBackendInfo) ? rootContext.ptmBackendInfo : "等待啟動 Push-to-Mute...")
                                        }
                                        Rectangle {
                                            id: ptmTestBtn
                                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                            width: 62; height: 18; radius: 4
                                            color: "#27272a"; border.color: "#52525b"; border.width: 1
                                            Text { anchors.centerIn: parent; text: "測試靜音"; color: "#fda4af"; font.pixelSize: 8; font.bold: true }
                                            MouseArea {
                                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                onClicked: if (rootContext) rootContext.testPtmAudioMute()
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Stage 1: Wi-Fi 雷達列表 (原版左下角完整行為)
                Rectangle {
                    visible: tab3.stageMode === 1
                    width: parent.width; height: 92; radius: 8; color: "#18181b"; border.color: themeContext.geminiGold; border.width: 1; clip: true

                    Row {
                        visible: tab3.wifiScanning
                        anchors.centerIn: parent; spacing: 8
                        Text { text: "⏳"; font.pixelSize: 12 }
                        Text { text: "正在雷達掃描周邊 Wi-Fi..."; color: themeContext.geminiGold; font.pixelSize: 10; font.bold: true }
                    }

                    Item {
                        visible: !tab3.wifiScanning && wifiListModel.count === 0
                        anchors.fill: parent
                        Row {
                            anchors.centerIn: parent; spacing: 8
                            Text { text: "📡"; font.pixelSize: 12 }
                            Text { text: "未發現可用熱點 (點擊重新探測)"; color: "#71717a"; font.pixelSize: 10 }
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                tab3.wifiScanning = true;
                                scanWifiProc.running = false;
                                scanWifiProc.running = true;
                            }
                        }
                    }

                    Column {
                        visible: !tab3.wifiScanning && wifiListModel.count > 0
                        anchors.fill: parent; anchors.margins: 4; spacing: 2
                        Repeater {
                            model: wifiListModel
                            delegate: Rectangle {
                                width: parent.width; height: 18; radius: 3
                                color: model.inUse ? "#1e1b4b" : (wifiItemArea.containsMouse ? "#27272a" : "transparent")
                                Row {
                                    anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 6; spacing: 6
                                    Text { text: "📶"; font.pixelSize: 8 }
                                    Text {
                                        text: model.ssid
                                        color: model.inUse ? themeContext.geminiGold : "#ffffff"
                                        font.pixelSize: 9; font.bold: model.inUse; elide: Text.ElideRight; width: 240
                                    }
                                    Text { text: model.security ? "🔒" : ""; font.pixelSize: 8 }
                                    Text { text: model.signal + "%"; color: "#71717a"; font.pixelSize: 8; font.family: "monospace" }
                                }
                                MouseArea {
                                    id: wifiItemArea
                                    anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        cmdRunner.run("nmcli connection up '" + model.ssid + "' 2>/dev/null || nmcli dev wifi connect '" + model.ssid + "'");
                                        tab3.stageMode = 0;
                                    }
                                }
                            }
                        }
                    }
                }

                // Stage 2: 藍牙樞紐 (原版左下角完整行為)
                Rectangle {
                    visible: tab3.stageMode === 2
                    width: parent.width; height: 112; radius: 8; color: "#18181b"; border.color: themeContext.geminiPurple; border.width: 1; clip: true
                    Column {
                        anchors.fill: parent; anchors.margins: 6; spacing: 4
                        Item {
                            width: parent.width; height: 16
                            Row {
                                anchors.horizontalCenter: parent.horizontalCenter; spacing: 12
                                Row {
                                    spacing: 4
                                    Text { text: (tab3.btState !== "OFF") ? "⚡" : "💤"; font.pixelSize: 9 }
                                    Text {
                                        text: (tab3.btState !== "OFF") ? "射頻開" : "射頻關"
                                        color: (tab3.btState !== "OFF") ? themeContext.geminiPurple : "#71717a"
                                        font.pixelSize: 9; font.bold: true
                                    }
                                    Rectangle {
                                        width: 24; height: 13; radius: 6
                                        color: (tab3.btState !== "OFF") ? themeContext.geminiPurple : "#3f3f46"
                                        Rectangle {
                                            width: 9; height: 9; radius: 4; color: "#ffffff"
                                            anchors.verticalCenter: parent.verticalCenter
                                            x: (tab3.btState !== "OFF") ? (parent.width - width - 2) : 2
                                            Behavior on x { NumberAnimation { duration: 75 } }
                                        }
                                        MouseArea {
                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                if (tab3.btState !== "OFF") {
                                                    tab3.btState = "OFF";
                                                    tab3.btName = "已關閉";
                                                    tab3.btDiscoverable = false;
                                                    tab3.btPairable = false;
                                                    cmdRunner.run("bluetoothctl power off");
                                                } else {
                                                    tab3.btState = "ON";
                                                    tab3.btName = "未連線";
                                                    cmdRunner.run("bluetoothctl power on");
                                                }
                                            }
                                        }
                                    }
                                }
                                Row {
                                    spacing: 4
                                    visible: tab3.btState !== "OFF"
                                    Text { text: tab3.btDiscoverable ? "📡" : "🙈"; font.pixelSize: 9 }
                                    Text {
                                        text: tab3.btDiscoverable ? "廣播開" : "廣播隱"
                                        color: tab3.btDiscoverable ? themeContext.geminiCyan : "#71717a"
                                        font.pixelSize: 9; font.bold: true
                                    }
                                    Rectangle {
                                        width: 24; height: 13; radius: 6
                                        color: tab3.btDiscoverable ? themeContext.geminiCyan : "#3f3f46"
                                        Rectangle {
                                            width: 9; height: 9; radius: 4; color: "#ffffff"
                                            anchors.verticalCenter: parent.verticalCenter
                                            x: tab3.btDiscoverable ? (parent.width - width - 2) : 2
                                            Behavior on x { NumberAnimation { duration: 75 } }
                                        }
                                        MouseArea {
                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                tab3.btDiscoverable = !tab3.btDiscoverable;
                                                cmdRunner.run(tab3.btDiscoverable ? "bluetoothctl discoverable on" : "bluetoothctl discoverable off");
                                            }
                                        }
                                    }
                                }
                                Row {
                                    spacing: 4
                                    visible: tab3.btState !== "OFF"
                                    Text { text: tab3.btPairable ? "🤝" : "🔒"; font.pixelSize: 9 }
                                    Text {
                                        text: tab3.btPairable ? "配對允" : "配對拒"
                                        color: tab3.btPairable ? themeContext.geminiGold : "#71717a"
                                        font.pixelSize: 9; font.bold: true
                                    }
                                    Rectangle {
                                        width: 24; height: 13; radius: 6
                                        color: tab3.btPairable ? themeContext.geminiGold : "#3f3f46"
                                        Rectangle {
                                            width: 9; height: 9; radius: 4; color: "#ffffff"
                                            anchors.verticalCenter: parent.verticalCenter
                                            x: tab3.btPairable ? (parent.width - width - 2) : 2
                                            Behavior on x { NumberAnimation { duration: 75 } }
                                        }
                                        MouseArea {
                                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                            onClicked: {
                                                tab3.btPairable = !tab3.btPairable;
                                                if (tab3.btPairable) {
                                                    tab3.btDiscoverable = true;
                                                    cmdRunner.run("pgrep -f bt_agent.sh >/dev/null || nohup ~/.config/quickshell/bt_agent.sh >/dev/null 2>&1 &");
                                                } else {
                                                    cmdRunner.run("pkill -f bt_agent.sh; rm -f /tmp/bt_ctl_fifo; bluetoothctl discoverable off; bluetoothctl pairable off");
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle { width: parent.width - 12; height: 1; color: "#27272a"; anchors.horizontalCenter: parent.horizontalCenter }

                        Item {
                            width: parent.width; height: parent.height - 24; clip: true
                            Text {
                                anchors.centerIn: parent
                                visible: tab3.btState === "OFF"
                                text: "💤 藍牙硬件已休眠，開啟射頻後方可探測"
                                color: "#71717a"; font.pixelSize: 9
                            }
                            Column {
                                anchors.centerIn: parent; spacing: 3
                                visible: tab3.btState !== "OFF" && btListModel.count === 0
                                Text {
                                    text: tab3.btScanning ? "📡 正在探測周邊設備..." : "🎧 暫無配對設備"
                                    color: tab3.btScanning ? themeContext.geminiCyan : "#a1a1aa"
                                    font.pixelSize: 9; anchors.horizontalCenter: parent.horizontalCenter
                                }
                                Rectangle {
                                    width: 110; height: 20; radius: 10; color: "#27272a"; border.width: 1; border.color: themeContext.geminiPurple
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    Row {
                                        anchors.centerIn: parent; spacing: 4
                                        Text { text: tab3.btScanning ? "⏳" : "🔍"; font.pixelSize: 8 }
                                        Text { text: tab3.btScanning ? "探測中..." : "掃描新設備"; color: "#f3e8ff"; font.pixelSize: 8; font.bold: true }
                                    }
                                    MouseArea {
                                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            tab3.btScanning = true;
                                            startScanBtProc.running = false;
                                            startScanBtProc.running = true;
                                        }
                                    }
                                }
                            }
                            Column {
                                anchors.fill: parent; spacing: 2
                                visible: tab3.btState !== "OFF" && btListModel.count > 0
                                Repeater {
                                    model: btListModel
                                    delegate: Rectangle {
                                        width: parent.width - 12; height: 20; radius: 3; anchors.horizontalCenter: parent.horizontalCenter
                                        color: (tab3.btName === model.name) ? "#2e1065" : (btItemArea.containsMouse ? "#27272a" : "transparent")
                                        Row {
                                            anchors.verticalCenter: parent.verticalCenter; anchors.left: parent.left; anchors.leftMargin: 6; spacing: 6
                                            Text { text: "🎧"; font.pixelSize: 8 }
                                            Text {
                                                text: model.name
                                                color: (tab3.btName === model.name) ? themeContext.geminiCyan : "#ffffff"
                                                font.pixelSize: 9; font.bold: true; elide: Text.ElideRight; width: 240
                                            }
                                        }
                                        MouseArea {
                                            id: btItemArea
                                            anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                            onClicked: tab3.connectBt(model.mac)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // 通信雙子星 (Wi-Fi & 藍牙)
                Row {
                    width: parent.width; spacing: 8
                    readonly property real halfW: (width - spacing) / 2
                    Rectangle {
                        width: parent.halfW; height: 34; radius: 8
                        color: (tab3.stageMode === 1) ? "#27272a" : "#18181b"
                        border.width: 1; border.color: (tab3.stageMode === 1) ? themeContext.geminiGold : "#27272a"
                        Row {
                            anchors.centerIn: parent; spacing: 6
                            Text { text: "📶"; font.pixelSize: 11 }
                            Text {
                                text: rootContext ? rootContext.currentWifi : "未連接"
                                color: (rootContext && rootContext.currentWifi !== "未連接") ? "#f4f4f5" : "#71717a"
                                font.pixelSize: 10; font.bold: true; elide: Text.ElideRight; width: 120
                            }
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (tab3.stageMode === 1) {
                                    tab3.stageMode = 0;
                                } else {
                                    tab3.stageMode = 1;
                                    tab3.wifiScanning = true;
                                    scanWifiProc.running = false;
                                    scanWifiProc.running = true;
                                }
                            }
                        }
                    }

                    Rectangle {
                        width: parent.halfW; height: 34; radius: 8
                        color: (tab3.stageMode === 2) ? "#27272a" : "#18181b"
                        border.width: 1; border.color: (tab3.stageMode === 2) ? themeContext.geminiPurple : "#27272a"
                        Row {
                            anchors.centerIn: parent; spacing: 6
                            Text {
                                text: (tab3.btState === "CONN") ? "🎧" : "ᛒ"
                                font.pixelSize: 11
                                color: (tab3.btState === "CONN") ? themeContext.geminiCyan : ((tab3.btState === "ON") ? "#e4e4e7" : "#71717a")
                            }
                            Text {
                                text: tab3.btName
                                color: (tab3.btState === "CONN") ? "#ffffff" : ((tab3.btState === "ON") ? "#e4e4e7" : "#71717a")
                                font.pixelSize: 10; font.bold: true; elide: Text.ElideRight; width: 120
                            }
                        }
                        MouseArea {
                            anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (tab3.stageMode === 2) {
                                    tab3.stageMode = 0;
                                } else {
                                    tab3.stageMode = 2;
                                    scanBtProc.running = false;
                                    scanBtProc.running = true;
                                    btStatusProc.running = false;
                                    btStatusProc.running = true;
                                }
                            }
                        }
                    }
                }

                // 工作區矩陣 + ✦ 魔術區
                Rectangle {
                    width: parent.width; height: 62; radius: 10; color: "#18181b"; border.color: "#27272a"; border.width: 1
                    Column {
                        anchors.centerIn: parent; spacing: 6
                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter; spacing: 10
                            Text { text: "WORKSPACES"; color: "#71717a"; font.pixelSize: 9; font.bold: true; anchors.verticalCenter: parent.verticalCenter }
                            Rectangle {
                                width: 64; height: 18; radius: 9; color: "#2e1065"; border.color: themeContext.geminiPurple; border.width: 1
                                Row {
                                    anchors.centerIn: parent; spacing: 3
                                    Text { text: "✦"; color: themeContext.geminiPurple; font.pixelSize: 9 }
                                    Text { text: "魔術區"; color: "#f3e8ff"; font.pixelSize: 9; font.bold: true }
                                }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: Hyprland.dispatch("togglespecialworkspace magic")
                                }
                            }
                        }
                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter; spacing: 6
                            Repeater {
                                model: [1, 2, 3, 4, 5]
                                Rectangle {
                                    required property int modelData
                                    readonly property bool focused: rootContext && rootContext.activeWorkspace === modelData
                                    width: focused ? 26 : 18; height: 18; radius: 9
                                    color: focused ? themeContext.geminiGold : "#27272a"
                                    Behavior on width { NumberAnimation { duration: 75 } }
                                    Text { anchors.centerIn: parent; text: String(modelData); color: focused ? "#18181b" : "#a1a1aa"; font.pixelSize: 9; font.bold: true }
                                    MouseArea {
                                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (rootContext && rootContext.onSelectWorkspace) {
                                                rootContext.onSelectWorkspace(modelData);
                                            } else {
                                                Hyprland.dispatch("workspace " + modelData);
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // 五鍵電源管理條
                Row {
                    width: parent.width; spacing: 6
                    readonly property real btnW: (width - spacing * 4) / 5
                    Repeater {
                        model: [
                            { label: "💤 睡眠", cmd: "systemctl suspend", danger: false },
                            { label: "🔒 鎖屏", cmd: "hyprlock", danger: false },
                            { label: "🚪 登出", cmd: "hyprctl dispatch exit", danger: false },
                            { label: "🔄 重啟", cmd: "systemctl reboot", danger: false },
                            { label: "⏻ 關機", cmd: "systemctl poweroff", danger: true }
                        ]
                        Rectangle {
                            required property var modelData
                            width: parent.btnW; height: 28; radius: 6
                            color: modelData.danger ? "#2a121b" : "#18181b"
                            border.color: modelData.danger ? "#7f1d1d" : "#27272a"; border.width: 1
                            Text {
                                anchors.centerIn: parent; text: modelData.label
                                color: modelData.danger ? "#fda4af" : "#d4d4d8"; font.pixelSize: 9; font.bold: true
                            }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: if (scriptRunner) scriptRunner.run(modelData.cmd)
                            }
                        }
                    }
                }
            }
        }

        // ============================================================
        // 右列：邊緣光學與感官控制 (原右下角完整保留) + HYPRLAND TELEMETRY
        // ============================================================
        Column {
            id: rightCol
            width: parent.colW
            spacing: 12

            // 原右下角：邊緣光學與感官控制
            Rectangle {
                width: parent.width; implicitHeight: opticalCol.implicitHeight + 26; radius: 12
                color: "#e6141418"
                border.color: themeContext ? themeContext.geminiCoral : "#fb7185"; border.width: 1

                component AlarmStepBtn: Rectangle {
                    id: aStepBtn
                    property string sym: "+"
                    property int dir: 1
                    property int activeGear: 0
                    property real holdStartMs: 0
                    property real lastTickMs: 0
                    property real accum: 0

                    width: 22; height: 22; radius: 5
                    color: aStepMa.pressed ? "#52525b" : (aStepMa.containsMouse ? "#3f3f46" : "#27272a")
                    border.color: aStepMa.pressed ? themeContext.alarmColor : "#3f3f46"; border.width: 1
                    Text {
                        anchors.centerIn: parent; text: aStepBtn.sym
                        color: aStepBtn.dir > 0 ? themeContext.geminiGold : "#ffffff"
                        font.bold: true; font.pixelSize: 12
                    }
                    Timer {
                        id: aHoldTimer
                        interval: 10; repeat: true
                        onTriggered: {
                            var now = Date.now();
                            var dt = now - aStepBtn.lastTickMs;
                            aStepBtn.lastTickMs = now;
                            var held = now - aStepBtn.holdStartMs;
                            var rate = held < 10000 ? 1 : (held < 20000 ? 10 : 100);
                            aStepBtn.activeGear = rate;
                            aStepBtn.accum += (dt / 1000.0) * rate;
                            var steps = Math.floor(aStepBtn.accum);
                            if (steps >= 1) {
                                aStepBtn.accum -= steps;
                                if (rootContext) rootContext.stepAlarmMinutes(aStepBtn.dir * steps);
                            }
                        }
                    }
                    MouseArea {
                        id: aStepMa
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onPressed: {
                            if (rootContext) rootContext.stepAlarmMinutes(aStepBtn.dir);
                            if (soundContext) soundContext.play(themeContext.soundClick);
                            var t = Date.now();
                            aStepBtn.holdStartMs = t;
                            aStepBtn.lastTickMs = t;
                            aStepBtn.accum = 0;
                            aStepBtn.activeGear = 1;
                            aHoldTimer.start();
                        }
                        onReleased: { aHoldTimer.stop(); aStepBtn.activeGear = 0; }
                        onCanceled: { aHoldTimer.stop(); aStepBtn.activeGear = 0; }
                    }
                }

                Column {
                    id: opticalCol
                    anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                    anchors.margins: 14; spacing: 9
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "⬡ 边缘光学与感官控制"
                        color: themeContext ? themeContext.geminiCoral : "#fb7185"
                        font.pixelSize: 12; font.bold: true
                    }

                    // ⚡ 极光爆发翻倍
                    Item {
                        width: parent.width; height: 24
                        Text {
                            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                            text: "⚡ 极光爆发翻倍"
                            color: (rootContext && rootContext.boostGlow) ? themeContext.geminiGold : "#d4d4d8"
                            font.pixelSize: 12; font.bold: true
                        }
                        Rectangle {
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            width: 44; height: 24; radius: 12
                            color: (rootContext && rootContext.boostGlow) ? themeContext.geminiGold : "#3f3f46"
                            Rectangle {
                                width: 20; height: 20; radius: 10; color: "#ffffff"; y: 2
                                x: (rootContext && rootContext.boostGlow) ? 22 : 2
                                Behavior on x { NumberAnimation { duration: 80 } }
                            }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (rootContext) rootContext.boostGlow = !rootContext.boostGlow;
                                    if (soundContext) soundContext.play(themeContext.soundClick);
                                }
                            }
                        }
                    }

                    // 🔔 整点轻声微音
                    Item {
                        width: parent.width; height: 24
                        Text { anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; text: "🔔 整点轻声微音"; color: "#d4d4d8"; font.pixelSize: 12; font.bold: true }
                        Rectangle {
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            width: 44; height: 24; radius: 12
                            color: (rootContext && rootContext.chimeEnabled) ? "#34c759" : "#3f3f46"
                            Rectangle {
                                width: 20; height: 20; radius: 10; color: "#ffffff"; y: 2
                                x: (rootContext && rootContext.chimeEnabled) ? 22 : 2
                                Behavior on x { NumberAnimation { duration: 80 } }
                            }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (rootContext) rootContext.chimeEnabled = !rootContext.chimeEnabled;
                                    if (soundContext) soundContext.play(themeContext.soundClick);
                                }
                            }
                        }
                    }

                    // 📍 航标闹钟开关
                    Item {
                        width: parent.width; height: 24
                        Text { anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; text: "📍 航标闹钟开关"; color: themeContext.alarmColor; font.pixelSize: 12; font.bold: true }
                        Rectangle {
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            width: 44; height: 24; radius: 12
                            color: (rootContext && rootContext.alarmEnabled) ? themeContext.alarmColor : "#3f3f46"
                            Rectangle {
                                width: 20; height: 20; radius: 10; color: "#ffffff"; y: 2
                                x: (rootContext && rootContext.alarmEnabled) ? 22 : 2
                                Behavior on x { NumberAnimation { duration: 80 } }
                            }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    if (rootContext) rootContext.alarmEnabled = !rootContext.alarmEnabled;
                                    if (soundContext) soundContext.play(themeContext.soundClick);
                                }
                            }
                        }
                    }

                    // 目標時間 4 位數字格式 (0730) + 1/s -> 10/s -> 100/s 長按加速步進器
                    Item {
                        width: parent.width; height: 24
                        Text {
                            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                            text: "目標時間:"
                            color: "#94a3b8"; font.pixelSize: 11
                        }

                        Row {
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 6

                            Rectangle {
                                readonly property int gear: Math.max(alarmMinusBtn.activeGear, alarmPlusBtn.activeGear)
                                visible: gear > 1
                                width: gearTxt.implicitWidth + 10; height: 18; radius: 9
                                anchors.verticalCenter: parent.verticalCenter
                                color: gear >= 100 ? "#4c0519" : "#172554"
                                border.color: gear >= 100 ? "#fb7185" : themeContext.geminiCyan; border.width: 1
                                Text {
                                    id: gearTxt; anchors.centerIn: parent
                                    text: "⚡" + parent.gear + "/s"
                                    color: gear >= 100 ? "#fda4af" : "#7dd3fc"
                                    font.family: "monospace"; font.pixelSize: 8; font.bold: true
                                }
                            }

                            AlarmStepBtn {
                                id: alarmMinusBtn
                                sym: "-"; dir: -1
                                anchors.verticalCenter: parent.verticalCenter
                            }

                            Rectangle {
                                width: 58; height: 22; radius: 5
                                color: "#09090b"
                                border.color: alarmHhmmInput.activeFocus ? themeContext.alarmColor : "#3f3f46"; border.width: 1
                                anchors.verticalCenter: parent.verticalCenter

                                TextInput {
                                    id: alarmHhmmInput
                                    anchors.fill: parent
                                    verticalAlignment: TextInput.AlignVCenter
                                    horizontalAlignment: TextInput.AlignHCenter
                                    font.family: "monospace"; font.pixelSize: 12; font.bold: true
                                    color: themeContext.alarmColor
                                    selectByMouse: true
                                    maximumLength: 4
                                    validator: RegularExpressionValidator { regularExpression: /[0-9]{0,4}/ }
                                    readonly property string formattedHHMM: {
                                        var h = rootContext ? rootContext.alarmHour : 7;
                                        var m = rootContext ? rootContext.alarmMinute : 30;
                                        return (h < 10 ? "0" : "") + h + (m < 10 ? "0" : "") + m;
                                    }
                                    Component.onCompleted: text = formattedHHMM
                                    Binding {
                                        target: alarmHhmmInput
                                        property: "text"
                                        value: alarmHhmmInput.formattedHHMM
                                        when: !alarmHhmmInput.activeFocus
                                    }
                                    onActiveFocusChanged: {
                                        if (activeFocus) {
                                            text = formattedHHMM;
                                            selectAll();
                                        }
                                    }
                                    function commitHHMM() {
                                        var d = String(text || "").replace(/[^0-9]/g, "");
                                        if (d.length >= 3 && rootContext) {
                                            var padded = d.length === 3 ? ("0" + d) : d.slice(0, 4);
                                            var hh = Math.min(23, parseInt(padded.slice(0, 2), 10) || 0);
                                            var mm = Math.min(59, parseInt(padded.slice(2, 4), 10) || 0);
                                            rootContext.setAlarmTimeHHMM(hh, mm);
                                            if (soundContext) soundContext.play(themeContext.soundClick);
                                        }
                                        text = formattedHHMM;
                                    }
                                    onEditingFinished: commitHHMM()
                                    Keys.onReturnPressed: { commitHHMM(); focus = false; }
                                    Keys.onEnterPressed: { commitHHMM(); focus = false; }
                                }
                            }

                            AlarmStepBtn {
                                id: alarmPlusBtn
                                sym: "+"; dir: 1
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }
                    }

                    // 自定義鬧鐘音頻文件設置
                    Item {
                        width: parent.width; height: 24
                        Text {
                            id: alarmAudioLbl
                            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                            text: "鬧鐘音頻:"
                            color: "#94a3b8"; font.pixelSize: 11
                        }

                        Row {
                            anchors.left: alarmAudioLbl.right; anchors.leftMargin: 8
                            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                            spacing: 4

                            Rectangle {
                                width: parent.width - (alarmPickBtn.width + alarmPlayBtn.width + (alarmClearBtn.visible ? alarmClearBtn.width + 4 : 0) + 8)
                                height: 22; radius: 5
                                color: "#09090b"
                                border.color: alarmAudioInput.activeFocus ? themeContext.alarmColor : "#3f3f46"; border.width: 1
                                clip: true

                                TextInput {
                                    id: alarmAudioInput
                                    anchors.fill: parent; anchors.leftMargin: 6; anchors.rightMargin: 6
                                    verticalAlignment: TextInput.AlignVCenter
                                    font.family: "monospace"; font.pixelSize: 9
                                    color: (rootContext && rootContext.alarmSoundFile) ? "#e4e4e7" : "#71717a"
                                    selectByMouse: true
                                    readonly property string savedPath: rootContext ? rootContext.alarmSoundFile : ""
                                    Component.onCompleted: text = savedPath
                                    Binding {
                                        target: alarmAudioInput
                                        property: "text"
                                        value: alarmAudioInput.savedPath
                                        when: !alarmAudioInput.activeFocus
                                    }
                                    onActiveFocusChanged: {
                                        if (activeFocus) text = savedPath;
                                    }
                                    function commitPath() {
                                        if (rootContext) rootContext.alarmSoundFile = String(text || "").trim();
                                    }
                                    onTextChanged: if (activeFocus) commitPath()
                                    onEditingFinished: commitPath()
                                    Keys.onReturnPressed: { commitPath(); focus = false; }
                                    Keys.onEnterPressed: { commitPath(); focus = false; }

                                    Text {
                                        visible: !alarmAudioInput.activeFocus && alarmAudioInput.savedPath === ""
                                        anchors.fill: parent
                                        verticalAlignment: Text.AlignVCenter
                                        text: "可貼上絕對路徑或點 📂 選檔 (預設 bell)"
                                        color: "#71717a"; font.pixelSize: 9; elide: Text.ElideRight
                                    }
                                }
                            }

                            Rectangle {
                                id: alarmPickBtn
                                readonly property bool browserOn: !!(rootContext && rootContext.alarmBrowserOpen)
                                width: 34; height: 22; radius: 5
                                color: browserOn ? "#312e81" : "#1e1b4b"
                                border.color: browserOn ? "#fde047" : themeContext.alarmColor; border.width: 1
                                Text { anchors.centerIn: parent; text: "📂"; font.pixelSize: 10 }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: if (rootContext) rootContext.pickAlarmSoundFile()
                                }
                            }

                            Rectangle {
                                id: alarmPlayBtn
                                readonly property bool isPlaying: !!(rootContext && rootContext.alarmAudioPlaying)
                                width: 24; height: 22; radius: 5
                                color: isPlaying ? "#4c0519" : "#27272a"
                                border.color: isPlaying ? "#fb7185" : "#3f3f46"; border.width: 1
                                Text {
                                    anchors.centerIn: parent
                                    text: parent.isPlaying ? "■" : "▶"
                                    color: parent.isPlaying ? "#fda4af" : themeContext.geminiGold
                                    font.pixelSize: 9; font.bold: true
                                }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (!rootContext) return;
                                        alarmAudioInput.commitPath();
                                        if (rootContext.alarmAudioPlaying) rootContext.stopAlarmSound();
                                        else rootContext.playAlarmSound();
                                    }
                                }
                            }

                            Rectangle {
                                id: alarmClearBtn
                                visible: !!(rootContext && rootContext.alarmSoundFile !== "")
                                width: 20; height: 22; radius: 5
                                color: "#27272a"; border.color: "#3f3f46"; border.width: 1
                                Text { anchors.centerIn: parent; text: "✕"; color: "#a1a1aa"; font.pixelSize: 9; font.bold: true }
                                MouseArea {
                                    anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        if (rootContext) {
                                            rootContext.stopAlarmSound();
                                            rootContext.alarmSoundFile = "";
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // 📂 內建鬧鐘音頻文件瀏覽器 (無須 zenity / kdialog / tkinter 即可直接選擇音頻)
                    Rectangle {
                        id: alarmBrowserDrawer
                        visible: !!(rootContext && rootContext.alarmBrowserOpen)
                        width: parent.width
                        height: visible ? (browserHeaderCol.implicitHeight + 178) : 0
                        radius: 8
                        color: "#09090b"
                        border.color: themeContext ? themeContext.alarmColor : "#f59e0b"
                        border.width: 1
                        clip: true

                        Column {
                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 6

                            Column {
                                id: browserHeaderCol
                                width: parent.width
                                spacing: 5

                                Item {
                                    width: parent.width; height: 20
                                    Text {
                                        anchors.left: parent.left; anchors.right: browserCloseRow.left; anchors.rightMargin: 6; anchors.verticalCenter: parent.verticalCenter
                                        text: "📂 " + ((rootContext && rootContext.alarmBrowserDir) ? rootContext.alarmBrowserDir : "~")
                                        color: "#e4e4e7"; font.family: "monospace"; font.pixelSize: 9; elide: Text.ElideMiddle
                                    }
                                    Row {
                                        id: browserCloseRow
                                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; spacing: 4
                                        Rectangle {
                                            width: showAllTxt.implicitWidth + 10; height: 18; radius: 4
                                            color: (rootContext && rootContext.alarmBrowserShowAll) ? "#1e3a8a" : "#27272a"
                                            border.color: (rootContext && rootContext.alarmBrowserShowAll) ? "#60a5fa" : "#3f3f46"; border.width: 1
                                            Text {
                                                id: showAllTxt; anchors.centerIn: parent
                                                text: (rootContext && rootContext.alarmBrowserShowAll) ? "全部檔案" : "僅音頻"
                                                color: (rootContext && rootContext.alarmBrowserShowAll) ? "#93c5fd" : "#a1a1aa"
                                                font.pixelSize: 8; font.bold: true
                                            }
                                            MouseArea {
                                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                onClicked: {
                                                    if (!rootContext) return;
                                                    rootContext.alarmBrowserShowAll = !rootContext.alarmBrowserShowAll;
                                                    rootContext.browseAlarmDir(rootContext.alarmBrowserDir);
                                                }
                                            }
                                        }
                                        Rectangle {
                                            width: 18; height: 18; radius: 4; color: "#27272a"
                                            Text { anchors.centerIn: parent; text: "✕"; color: "#fda4af"; font.pixelSize: 9; font.bold: true }
                                            MouseArea {
                                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                onClicked: if (rootContext) rootContext.closeAlarmFileBrowser()
                                            }
                                        }
                                    }
                                }

                                Row {
                                    width: parent.width; spacing: 4
                                    Repeater {
                                        model: [
                                            { label: "⬆ 上層", path: rootContext ? rootContext.alarmBrowserParent : "/" },
                                            { label: "🏠 Home", path: rootContext ? rootContext.alarmBrowserHome : "~" },
                                            { label: "🎵 Music", path: rootContext ? rootContext.alarmBrowserMusic : "~/Music" },
                                            { label: "⬇ Downloads", path: rootContext ? rootContext.alarmBrowserDownloads : "~/Downloads" }
                                        ]
                                        Rectangle {
                                            required property var modelData
                                            width: navLbl.implicitWidth + 10; height: 18; radius: 4
                                            color: "#18181b"; border.color: "#3f3f46"; border.width: 1
                                            Text { id: navLbl; anchors.centerIn: parent; text: modelData.label; color: "#cbd5e1"; font.pixelSize: 8; font.bold: true }
                                            MouseArea {
                                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                                onClicked: if (rootContext) rootContext.browseAlarmDir(modelData.path)
                                            }
                                        }
                                    }
                                }
                            }

                            ListView {
                                id: alarmBrowserList
                                width: parent.width
                                height: parent.height - browserHeaderCol.implicitHeight - 6
                                clip: true
                                spacing: 3
                                model: rootContext ? rootContext.alarmBrowserEntries : []

                                delegate: Rectangle {
                                    required property var modelData
                                    width: alarmBrowserList.width
                                    height: 22
                                    radius: 4
                                    readonly property bool isCurrent: !!(rootContext && !modelData.isDir && rootContext.alarmSoundFile === modelData.path)
                                    color: isCurrent ? "#312e81" : (entryMa.containsMouse ? "#27272a" : "#141418")
                                    border.color: isCurrent ? themeContext.alarmColor : "#27272a"
                                    border.width: 1

                                    Row {
                                        anchors.fill: parent; anchors.leftMargin: 6; anchors.rightMargin: 6; spacing: 6
                                        Text {
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: modelData.isDir ? "📁" : "🎵"
                                            font.pixelSize: 10
                                        }
                                        Text {
                                            width: parent.width - 24
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: String(modelData.name || "")
                                            color: modelData.isDir ? "#fde68a" : (isCurrent ? "#ffffff" : "#e4e4e7")
                                            font.family: "monospace"; font.pixelSize: 9; elide: Text.ElideMiddle
                                        }
                                    }

                                    MouseArea {
                                        id: entryMa
                                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            if (!rootContext) return;
                                            if (modelData.isDir) {
                                                rootContext.browseAlarmDir(modelData.path);
                                            } else {
                                                rootContext.alarmSoundFile = String(modelData.path || "");
                                                rootContext.closeAlarmFileBrowser();
                                            }
                                        }
                                    }
                                }

                                Text {
                                    anchors.centerIn: parent
                                    visible: alarmBrowserList.count === 0
                                    text: (rootContext && rootContext.alarmBrowserLoading) ? "載入目錄中..." : "此目錄無匹配音頻文件（可點右上角「僅音頻」切換顯示全部）"
                                    color: "#71717a"; font.pixelSize: 9
                                }
                            }
                        }
                    }
                }
            }

            // HYPRLAND TELEMETRY
            Rectangle {
                width: parent.width; height: 244; radius: 12
                color: "#e6141418"; border.color: "#3f3f46"; border.width: 1

                Column {
                    anchors.fill: parent; anchors.margins: 12; spacing: 8

                    Item {
                        width: parent.width; height: 20
                        Text {
                            anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter
                            text: "HYPRLAND TELEMETRY"
                            color: themeContext ? themeContext.geminiRose : "#f43f5e"
                            font.pixelSize: 10; font.bold: true; font.letterSpacing: 1
                        }
                    }

                    Rectangle {
                        width: parent.width; height: 36; radius: 10
                        color: "#3f1d38"; border.color: themeContext.geminiRose; border.width: 1
                        Row {
                            anchors.centerIn: parent; spacing: 10
                            Text { text: rootContext ? rootContext.liveClass : "Desktop"; color: "#ffffff"; font.family: "monospace"; font.pixelSize: 11; font.bold: true }
                            Text { text: rootContext ? rootContext.liveAddr : "0x0"; color: themeContext.geminiGold; font.family: "monospace"; font.pixelSize: 9 }
                            Text { text: rootContext ? rootContext.liveTitle : "Wayland"; color: "#a1a1aa"; font.pixelSize: 10; width: 150; elide: Text.ElideRight }
                        }
                    }

                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "RECENT ACTIONS & HANDLES (CLICK TO EXTRACT YDO/CLASS)"
                        color: "#71717a"; font.pixelSize: 8; font.bold: true; font.letterSpacing: 0.5
                    }

                    ListView {
                        width: parent.width; height: parent.height - 102; clip: true; spacing: 4
                        model: handleHistory
                        delegate: Rectangle {
                            required property var modelData
                            required property int index
                            readonly property bool isClick: modelData.actType === "CLICK"
                            width: ListView.view.width; height: 26; radius: 6
                            color: isClick ? "#172554" : (index === 0 ? "#18181b" : "#141416")
                            border.color: isClick ? themeContext.geminiBlue : (index === 0 ? themeContext.geminiRose : "#27272a"); border.width: 1

                            Row {
                                anchors.fill: parent; anchors.leftMargin: 8; anchors.rightMargin: 8; spacing: 6
                                Text { text: modelData.actTime; color: "#71717a"; font.family: "monospace"; font.pixelSize: 9; anchors.verticalCenter: parent.verticalCenter }
                                Rectangle {
                                    width: 44; height: 16; radius: 4; color: isClick ? "#1e3a8a" : "#4c0519"; anchors.verticalCenter: parent.verticalCenter
                                    Text { anchors.centerIn: parent; text: isClick ? "🖱️ 點擊" : "🎯 焦點"; color: isClick ? "#93c5fd" : "#fda4af"; font.pixelSize: 8; font.bold: true }
                                }
                                Text {
                                    text: isClick ? (modelData.clickX + ", " + modelData.clickY) : modelData.winClass
                                    color: isClick ? themeContext.geminiGold : (index === 0 ? "#ffffff" : themeContext.geminiCyan)
                                    font.family: "monospace"; font.pixelSize: 9; font.bold: true; width: 88; elide: Text.ElideRight
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                                Text { text: modelData.winAddr; color: themeContext.geminiGold; font.family: "monospace"; font.pixelSize: 8; width: 64; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
                                Text { text: modelData.winTitle; color: "#a1a1aa"; font.pixelSize: 9; width: 120; elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter }
                            }

                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    var payload = isClick ? ("ydotool mousemove -a " + modelData.clickX + " " + modelData.clickY + " && ydotool click 0xC0") : modelData.winClass;
                                    if (scriptRunner) scriptRunner.run("printf '%s' " + JSON.stringify(payload) + " | wl-copy 2>/dev/null || true");
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
