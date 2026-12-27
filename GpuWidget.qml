import QtQuick
import QtQuick.Layouts
import qs.sdk

Widget {
    id: root

    property bool sineWave: true
    property real lineThickness: 8
    property real updatesPerMinute: 30
    property int utilization: -1
    property int temperature: -1
    property int memoryUsed: -1
    property int memoryTotal: -1
    property real animatedUsage: utilizationRatio
    property real wavePhase: 0
    property bool checking: false
    property string status: ""
    property string loggedError: ""
    property var history: []

    readonly property string face: variant || "default"
    readonly property bool isCircle: face === "circle"
    readonly property bool isGraph: face === "graph"
    readonly property bool hasExec: !!(plugin && plugin.permissions.has("exec"))
    readonly property real utilizationRatio: utilization >= 0 ? Math.max(0, Math.min(1, utilization / 100)) : 0
    readonly property real memoryRatio: memoryTotal > 0 ? Math.max(0, Math.min(1, memoryUsed / memoryTotal)) : 0
    readonly property color accent: plugin ? Qt.lighter(plugin.theme.mauve, 1.35) : "#cba6f7"
    readonly property real average: history.length > 0
        ? history.reduce((total, value) => total + Number(value || 0), 0) / history.length
        : 0
    readonly property real peak: history.length > 0
        ? history.reduce((current, value) => Math.max(current, Number(value || 0)), 0)
        : 0

    minWidth: isCircle ? 90 : 100
    minHeight: isCircle ? 90 : 70
    maxWidth: isCircle ? 600 : 600
    maxHeight: isCircle ? 600 : 400
    minAspect: isCircle ? 0.5 : 0.6
    maxAspect: isCircle ? 2.0 : 3.0

    Behavior on animatedUsage {
        enabled: root.visible && !root.previewMode
        NumberAnimation { duration: 800; easing.type: Easing.OutQuint }
    }

    function s(value) {
        return plugin ? plugin.s(value) : value;
    }

    function formatUsage(value) {
        return value >= 0 ? Math.round(value) + "%" : "—";
    }

    function formatMemory(value) {
        return value >= 0 ? (value / 1024).toFixed(1) + "G" : "—";
    }

    function recordError(message, detail) {
        status = message;
        if (loggedError !== message) {
            if (detail) plugin.log.warn(detail);
            loggedError = message;
        }
    }

    function sample() {
        if (checking || previewMode || !visible) return;
        if (!hasExec) {
            status = "Run commands permission is required.";
            return;
        }

        checking = true;
        const accepted = plugin.exec(
            ["nvidia-smi", "--id=0", "--query-gpu=utilization.gpu,temperature.gpu,memory.used,memory.total",
             "--format=csv,noheader,nounits"],
            function (exitCode, stdout, stderr) {
                root.checking = false;
                if (root.previewMode) return;
                if (exitCode !== 0) {
                    root.utilization = -1;
                    root.temperature = -1;
                    root.memoryUsed = -1;
                    root.memoryTotal = -1;
                    root.history = [];
                    root.recordError("nvidia-smi is unavailable.", "nvidia-smi query failed (exit " + exitCode + "): " + stderr.trim());
                    return;
                }

                const firstLine = stdout.trim().split(/\r?\n/)[0];
                const fields = firstLine.split(",");
                const values = fields.map(field => Number(field.trim()));
                if (values.length < 4 || values.some(value => !Number.isFinite(value)) ||
                    values[0] < 0 || values[0] > 100 || values[1] < 0 || values[2] < 0 || values[3] <= 0) {
                    root.utilization = -1;
                    root.temperature = -1;
                    root.memoryUsed = -1;
                    root.memoryTotal = -1;
                    root.history = [];
                    root.recordError("nvidia-smi returned unavailable GPU data.", "Unexpected nvidia-smi output: " + firstLine);
                    return;
                }

                root.utilization = values[0];
                root.temperature = values[1];
                root.memoryUsed = values[2];
                root.memoryTotal = values[3];
                root.history = root.history.concat([values[0]]).slice(-60);
                root.status = "";
                root.loggedError = "";
            }
        );

        if (!accepted) {
            checking = false;
            status = "Run commands permission is required.";
        }
    }

    function seedPreview() {
        utilization = 42;
        temperature = 54;
        memoryUsed = 3072;
        memoryTotal = 8192;
        status = "";
        let samples = [];
        for (let i = 0; i < 60; i++)
            samples.push(Math.max(0, Math.min(100, 42 + Math.sin(i * 0.22) * 25 + Math.cos(i * 0.47) * 9)));
        history = samples;
    }

    Timer {
        interval: Math.max(1000, Math.round(60000 / Math.max(1, root.updatesPerMinute)))
        running: root.visible && !root.previewMode
        repeat: true
        triggeredOnStart: true
        onTriggered: root.sample()
    }

    Timer {
        interval: 80
        running: root.visible && !root.previewMode &&
            ((root.isCircle && root.sineWave) || !root.isCircle && !root.isGraph)
        repeat: true
        onTriggered: {
            root.wavePhase += 0.18;
        }
    }

    Loader {
        anchors.fill: parent
        sourceComponent: root.isCircle ? circleFace : (root.isGraph ? graphFace : cardFace)
    }

    Component {
        id: cardFace

        PluginCard {
            anchors.fill: parent
            baseColor: plugin.theme.surface0
            clip: true

            Canvas {
                id: fillCanvas
                anchors.fill: parent
                antialiasing: true

                onPaint: {
                    const ctx = getContext("2d");
                    ctx.clearRect(0, 0, width, height);
                    const ratio = Math.max(0, Math.min(1, root.animatedUsage));
                    if (ratio <= 0) return;
                    const baseY = height * (1 - ratio);
                    const amplitude = root.s(5) * Math.sin(ratio * Math.PI);
                    ctx.beginPath();
                    ctx.moveTo(0, height);
                    ctx.lineTo(0, baseY);
                    for (let x = 0; x <= width; x += root.s(3)) {
                        const y = baseY + Math.sin(x / Math.max(1, width) * Math.PI * 2 + root.wavePhase) * amplitude;
                        ctx.lineTo(x, y);
                    }
                    ctx.lineTo(width, height);
                    ctx.closePath();
                    ctx.fillStyle = Qt.alpha(root.accent, 0.32);
                    ctx.fill();
                }

                Connections {
                    target: root
                    function onWavePhaseChanged() { fillCanvas.requestPaint(); }
                    function onAnimatedUsageChanged() { fillCanvas.requestPaint(); }
                }
            }

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: root.s(root.height < root.s(100) || root.width < root.s(140) ? 10 : 12)
                spacing: root.s(6)

                RowLayout {
                    Layout.fillWidth: true
                    spacing: root.s(8)

                    Rectangle {
                        Layout.preferredWidth: root.s(28)
                        Layout.preferredHeight: root.s(28)
                        radius: Math.min(width / 2, root.s(plugin.theme.borderRadius))
                        color: Qt.alpha(plugin.theme.surface1, 0.6)

                        PluginIcon {
                            anchors.centerIn: parent
                            text: "󰢮"
                            color: plugin.theme.subtext0
                            font.pixelSize: root.s(16)
                        }
                    }

                    Item { Layout.fillWidth: true }

                    RowLayout {
                        spacing: root.s(4)

                        PluginText {
                            text: root.temperature >= 0 ? root.temperature + "°" : ""
                            color: plugin.theme.subtext0
                            font.pixelSize: root.s(10)
                            font.weight: Font.DemiBold
                        }

                        PluginText {
                            text: "GPU"
                            color: plugin.theme.subtext0
                            font.pixelSize: root.s(13)
                            font.weight: Font.DemiBold
                        }
                    }
                }

                Item { Layout.fillHeight: true }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: root.s(8)

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: root.s(3)

                        PluginText {
                            Layout.fillWidth: true
                            text: "VRAM  " + root.formatMemory(root.memoryUsed) + " / " + root.formatMemory(root.memoryTotal)
                            color: plugin.theme.subtext0
                            font.pixelSize: root.s(10)
                            elide: Text.ElideRight
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: root.s(4)
                            radius: root.s(2)
                            color: plugin.theme.surface1
                            visible: root.memoryTotal > 0

                            Rectangle {
                                width: parent.width * root.memoryRatio
                                height: parent.height
                                radius: parent.radius
                                color: root.accent
                            }
                        }
                    }

                    PluginText {
                        text: root.formatUsage(root.utilization)
                        font.pixelSize: root.s(root.height < root.s(115) ? 18 : 24)
                        font.weight: Font.Black
                    }
                }

                PluginText {
                    Layout.fillWidth: true
                    visible: root.status !== ""
                    text: root.status
                    color: plugin.theme.peach
                    font.pixelSize: root.s(9)
                    elide: Text.ElideRight
                }
            }
        }
    }

    Component {
        id: circleFace

        PluginCard {
            anchors.fill: parent
            baseColor: plugin.theme.surface0
            clip: true

            Canvas {
                id: gaugeCanvas
                anchors.fill: parent
                antialiasing: true

                function drawProgress(ctx, cx, cy, radius, ratio, strokeWidth, phase) {
                    const start = -Math.PI / 2;
                    const end = start + Math.PI * 2 * Math.max(0, Math.min(1, ratio));
                    const steps = Math.max(2, Math.ceil((end - start) * 24));
                    ctx.beginPath();
                    for (let i = 0; i <= steps; i++) {
                        const angle = start + (end - start) * i / steps;
                        const wobble = root.sineWave ? Math.sin(angle * 5 + phase) * strokeWidth * 0.16 : 0;
                        const r = radius + wobble;
                        const x = cx + Math.cos(angle) * r;
                        const y = cy + Math.sin(angle) * r;
                        if (i === 0) ctx.moveTo(x, y);
                        else ctx.lineTo(x, y);
                    }
                    ctx.strokeStyle = root.accent;
                    ctx.lineWidth = strokeWidth;
                    ctx.lineCap = "round";
                    ctx.stroke();
                }

                onPaint: {
                    const ctx = getContext("2d");
                    ctx.clearRect(0, 0, width, height);
                    const diameter = Math.min(width, height) * 0.86;
                    const stroke = diameter * Math.max(3, Math.min(16, root.lineThickness)) / 130;
                    const cx = width / 2;
                    const cy = height / 2;
                    const radius = diameter * 0.36;

                    ctx.beginPath();
                    ctx.arc(cx, cy, radius, 0, Math.PI * 2);
                    ctx.strokeStyle = plugin.theme.surface1;
                    ctx.lineWidth = stroke;
                    ctx.stroke();
                    drawProgress(ctx, cx, cy, radius, root.animatedUsage, stroke, root.wavePhase);
                }

                Connections {
                    target: root
                    function onUtilizationChanged() { gaugeCanvas.requestPaint(); }
                    function onAnimatedUsageChanged() { gaugeCanvas.requestPaint(); }
                    function onLineThicknessChanged() { gaugeCanvas.requestPaint(); }
                    function onWavePhaseChanged() { gaugeCanvas.requestPaint(); }
                }
            }

            ColumnLayout {
                anchors.centerIn: parent
                spacing: root.s(2)

                PluginIcon {
                    Layout.alignment: Qt.AlignHCenter
                    visible: Math.min(parent.width, parent.height) >= root.s(72)
                    text: "󰢮"
                    color: plugin.theme.subtext0
                    font.pixelSize: root.s(16)
                }

                PluginText {
                    Layout.alignment: Qt.AlignHCenter
                    text: root.formatUsage(root.utilization)
                    font.pixelSize: root.s(Math.min(parent.width, parent.height) < root.s(110) ? 20 : 26)
                    font.weight: Font.Black
                }

                PluginText {
                    Layout.alignment: Qt.AlignHCenter
                    visible: Math.min(parent.width, parent.height) >= root.s(96)
                    text: "GPU"
                    color: plugin.theme.subtext0
                    font.pixelSize: root.s(10)
                    font.weight: Font.DemiBold
                }

                PluginText {
                    Layout.alignment: Qt.AlignHCenter
                    visible: Math.min(parent.width, parent.height) >= root.s(125)
                    text: (root.temperature >= 0 ? root.temperature + "°" : "—") +
                        "  ·  " + root.formatMemory(root.memoryUsed) + "/" + root.formatMemory(root.memoryTotal)
                    color: plugin.theme.subtext0
                    font.pixelSize: root.s(9)
                }

                PluginText {
                    Layout.alignment: Qt.AlignHCenter
                    visible: root.status !== "" && Math.min(parent.width, parent.height) >= root.s(145)
                    text: root.status
                    color: plugin.theme.peach
                    font.pixelSize: root.s(9)
                }
            }
        }
    }

    Component {
        id: graphFace

        PluginCard {
            anchors.fill: parent
            baseColor: plugin.theme.surface0
            clip: true

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: root.s(root.height < root.s(100) || root.width < root.s(140) ? 10 : 12)
                spacing: root.s(5)

                RowLayout {
                    Layout.fillWidth: true

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: root.s(2)

                        PluginText {
                            Layout.fillWidth: true
                            text: "GPU"
                            color: plugin.theme.subtext0
                            font.pixelSize: root.s(13)
                            font.weight: Font.DemiBold
                        }

                        PluginText {
                            Layout.fillWidth: true
                            text: (root.temperature >= 0 ? root.temperature + "°" : "—") +
                                "    VRAM " + root.formatMemory(root.memoryUsed) + "/" + root.formatMemory(root.memoryTotal)
                            color: plugin.theme.subtext0
                            font.pixelSize: root.s(9)
                            elide: Text.ElideRight
                        }
                    }

                    PluginText {
                        text: root.formatUsage(root.utilization)
                        font.pixelSize: root.s(root.height < root.s(115) ? 18 : 22)
                        font.weight: Font.Black
                    }
                }

                Canvas {
                    id: graphCanvas
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    antialiasing: true

                    onPaint: {
                        const ctx = getContext("2d");
                        ctx.clearRect(0, 0, width, height);
                        if (root.history.length < 2) return;
                        ctx.beginPath();
                        for (let i = 0; i < root.history.length; i++) {
                            const x = width * i / Math.max(1, root.history.length - 1);
                            const value = Math.max(0, Math.min(100, Number(root.history[i]) || 0)) / 100;
                            const y = height - value * (height - root.s(4)) - root.s(2);
                            if (i === 0) ctx.moveTo(x, y);
                            else ctx.lineTo(x, y);
                        }
                        ctx.strokeStyle = root.accent;
                        ctx.lineWidth = root.s(2.5);
                        ctx.lineCap = "round";
                        ctx.lineJoin = "round";
                        ctx.stroke();
                    }

                    Connections {
                        target: root
                        function onHistoryChanged() { graphCanvas.requestPaint(); }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    visible: root.height >= root.s(115)
                    spacing: root.s(6)

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.s(22)
                        radius: Math.min(height / 2, root.s(plugin.theme.borderRadius))
                        color: Qt.alpha(plugin.theme.surface1, 0.6)

                        PluginText {
                            anchors.centerIn: parent
                            text: "Avg  " + Math.round(root.average) + "%"
                            color: plugin.theme.subtext0
                            font.pixelSize: root.s(10)
                            font.weight: Font.DemiBold
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: root.s(22)
                        radius: Math.min(height / 2, root.s(plugin.theme.borderRadius))
                        color: Qt.alpha(plugin.theme.surface1, 0.6)

                        PluginText {
                            anchors.centerIn: parent
                            text: "Peak  " + Math.round(root.peak) + "%"
                            color: plugin.theme.subtext0
                            font.pixelSize: root.s(10)
                            font.weight: Font.DemiBold
                        }
                    }
                }

                PluginText {
                    Layout.fillWidth: true
                    visible: root.status !== ""
                    text: root.status
                    color: plugin.theme.peach
                    font.pixelSize: root.s(9)
                    elide: Text.ElideRight
                }
            }
        }
    }

    Component.onCompleted: if (previewMode) seedPreview()
    onPreviewModeChanged: {
        if (previewMode) {
            seedPreview();
        } else {
            history = [];
            utilization = -1;
            temperature = -1;
            memoryUsed = -1;
            memoryTotal = -1;
        }
    }
}
