import QtQuick
import QtQuick.Layouts
import QtQuick.Effects
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.ksysguard.sensors as Sensors

PlasmoidItem {
    id: root

    // --- Configurare rapida ---
    property string gpuPrefixOverride: ""    // Gol = auto-detectare RTX 5070; sau "gpu/gpu0" / "gpu/gpu1"
    property string netPrefix: "network/all" // "network/all" sau o interfata specifica (ex. "network/enp5s0")
    property real cpuThrottleTemp: 100       // Prag thermal throttling CPU (°C)
    property real gpuThrottleTemp: 85        // Prag thermal throttling GPU (°C)
    property real ramMaxGiB: 32              // Maxim afisat pe bara RAM (GiB)
    property real vramMaxGiB: 12             // Maxim afisat pe bara VRAM (GiB)
    property real blurStrength: 0.85         // Intensitate blur (0.0 - 1.0)
    property int blurRadius: 32              // Raza blur (16 - 64)
    property color accentColor: "#C81E2B"
    property color lineSolidColor: "#E62433"
    property color lineDashedColor: "#F05A67"
    property color textPrimary: "#F0F3F7"
    property color textMuted: "#B8C1CD"
    property int historyPoints: 60
    property int sampleIntervalMs: 1000
    property int barSegments: 20
    // --------------------------

    preferredRepresentation: fullRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    Layout.minimumWidth: 160
    Layout.minimumHeight: 120

    // Auto-detectare index GPU (GB205 / RTX 5070)
    Sensors.Sensor { id: gpuProbe0; sensorId: "gpu/gpu0/usage" }
    Sensors.Sensor { id: gpuProbe1; sensorId: "gpu/gpu1/usage" }
    Sensors.Sensor { id: gpuProbe2; sensorId: "gpu/gpu2/usage" }

    readonly property string gpuPrefix: {
        if (gpuPrefixOverride !== "") return gpuPrefixOverride
        var probes = [
            { p: gpuProbe0, id: "gpu/gpu0" },
            { p: gpuProbe1, id: "gpu/gpu1" },
            { p: gpuProbe2, id: "gpu/gpu2" }
        ]
        for (var i = 0; i < probes.length; i++) {
            var n = probes[i].p.name ? String(probes[i].p.name).toUpperCase() : ""
            if (n.indexOf("5070") !== -1 || n.indexOf("GB205") !== -1 || n.indexOf("NVIDIA") !== -1) {
                return probes[i].id
            }
        }
        for (var j = 0; j < probes.length; j++) {
            if (probes[j].p.status === Sensors.Sensor.Ready) {
                return probes[j].id
            }
        }
        return "gpu/gpu0"
    }

    // Senzori activi
    Sensors.Sensor { id: cpuUsageSensor; sensorId: "cpu/all/usage" }
    Sensors.Sensor { id: gpuUsageSensor; sensorId: root.gpuPrefix + "/usage" }
    Sensors.Sensor { id: cpuTempSensor; sensorId: "cpu/all/averageTemperature" }
    Sensors.Sensor { id: gpuTempSensor; sensorId: root.gpuPrefix + "/temperature" }
    Sensors.Sensor { id: ramUsedSensor; sensorId: "memory/physical/used" }
    Sensors.Sensor { id: vramUsedSensor; sensorId: root.gpuPrefix + "/usedVram" }
    Sensors.Sensor { id: uptimeSensor; sensorId: "os/system/uptime" }
    Sensors.Sensor { id: netDownSensor; sensorId: root.netPrefix + "/download" }
    Sensors.Sensor { id: netUpSensor; sensorId: root.netPrefix + "/upload" }

    function numVal(s) {
        if (!s || s.status === Sensors.Sensor.Error || s.value === undefined || s.value === null) return NaN
        var v = Number(s.value)
        return isFinite(v) ? v : NaN
    }

    function formatUptime(sec) {
        if (!isFinite(sec) || sec < 0) return "--"
        var total = Math.floor(sec)
        var days = Math.floor(total / 86400)
        var hrs = Math.floor((total % 86400) / 3600)
        var mins = Math.floor((total % 3600) / 60)
        var hh = (hrs < 10 ? "0" : "") + hrs
        var mm = (mins < 10 ? "0" : "") + mins
        return days > 0 ? (days + "d " + hh + "h " + mm + "m") : (hh + "h " + mm + "m")
    }

    function formatNetRate(bps) {
        if (!isFinite(bps) || bps < 0) return "--"
        if (bps >= 1000000000) return (bps / 1000000000).toFixed(2) + " GB/s"
        if (bps >= 1000000) return (bps / 1000000).toFixed(1) + " MB/s"
        if (bps >= 100000) return Math.round(bps / 1000) + " KB/s"
        return (bps / 1000).toFixed(1) + " KB/s"
    }

    readonly property real bytesPerGiB: 1073741824.0

    readonly property real cpuUsageVal: numVal(cpuUsageSensor)
    readonly property real gpuUsageVal: numVal(gpuUsageSensor)
    readonly property real cpuTempVal: numVal(cpuTempSensor)
    readonly property real gpuTempVal: numVal(gpuTempSensor)
    readonly property real ramUsedBytes: numVal(ramUsedSensor)
    readonly property real vramUsedBytes: numVal(vramUsedSensor)
    readonly property real ramUsedGiB: isFinite(ramUsedBytes) ? (ramUsedBytes / bytesPerGiB) : NaN
    readonly property real vramUsedGiB: isFinite(vramUsedBytes) ? (vramUsedBytes / bytesPerGiB) : NaN
    readonly property real uptimeVal: numVal(uptimeSensor)
    readonly property real netDownVal: numVal(netDownSensor)
    readonly property real netUpVal: numVal(netUpSensor)

    readonly property bool sensorsReady: isFinite(cpuUsageVal) || isFinite(gpuUsageVal)

    property var cpuUsageHist: []
    property var gpuUsageHist: []
    property int dataVersion: 0

    function pushSample(arr, val) {
        var safeVal = isFinite(val) ? Math.max(0, Math.min(100, val)) : 0
        var next = arr.slice()
        if (next.length === 0) {
            for (var i = 0; i < root.historyPoints; i++) next.push(safeVal)
        } else {
            next.shift()
            next.push(safeVal)
        }
        return next
    }

    function recordSnapshot() {
        if (!sensorsReady) return
        var cUse = isFinite(cpuUsageVal) ? cpuUsageVal : 0
        var gUse = isFinite(gpuUsageVal) ? gpuUsageVal : 0

        cpuUsageHist = pushSample(cpuUsageHist, cUse)
        gpuUsageHist = pushSample(gpuUsageHist, gUse)
        dataVersion += 1
    }

    onSensorsReadyChanged: {
        if (sensorsReady && cpuUsageHist.length === 0) recordSnapshot()
    }

    Timer {
        id: sampleTimer
        interval: root.sampleIntervalMs
        running: true
        repeat: true
        onTriggered: root.recordSnapshot()
    }

    // Sageata vectoriala groasa pentru trafic retea
    component NetArrow: Canvas {
        id: arrowCanvas
        property bool pointingDown: true
        property color arrowColor: root.textMuted
        property real uiScale: 1.0

        implicitWidth: Math.max(3, Math.round(9 * uiScale))
        implicitHeight: Math.max(4, Math.round(10 * uiScale))
        Layout.preferredWidth: implicitWidth
        Layout.preferredHeight: implicitHeight
        Layout.alignment: Qt.AlignVCenter

        onPointingDownChanged: requestPaint()
        onArrowColorChanged: requestPaint()
        onUiScaleChanged: requestPaint()
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()

        onPaint: {
            var ctx = getContext("2d")
            ctx.reset()
            var w = width
            var h = height
            if (w <= 2 || h <= 2) return

            ctx.strokeStyle = arrowColor
            ctx.lineWidth = Math.max(1.0, 2.2 * uiScale)
            ctx.lineCap = "round"
            ctx.lineJoin = "round"

            var cx = w * 0.5
            var padY = h * 0.18
            var head = Math.min(w * 0.32, h * 0.30)

            ctx.beginPath()
            if (pointingDown) {
                ctx.moveTo(cx, padY)
                ctx.lineTo(cx, h - padY)
                ctx.moveTo(cx - head, h - padY - head)
                ctx.lineTo(cx, h - padY)
                ctx.lineTo(cx + head, h - padY - head)
            } else {
                ctx.moveTo(cx, h - padY)
                ctx.lineTo(cx, padY)
                ctx.moveTo(cx - head, padY + head)
                ctx.lineTo(cx, padY)
                ctx.lineTo(cx + head, padY + head)
            }
            ctx.stroke()
        }
    }

    // Bara segmentata cu celule rotunjite tip LED
    component SegmentedBar: ColumnLayout {
        id: segRoot
        property real value: 0
        property real maxValue: 100
        property string leftLabel: ""
        property string valueText: "--"
        property string maxLabel: ""
        property bool isThermal: false
        property real uiScale: 1.0

        spacing: Math.max(1, Math.round(3 * uiScale))

        onValueChanged: segCanvas.requestPaint()
        onMaxValueChanged: segCanvas.requestPaint()
        onUiScaleChanged: segCanvas.requestPaint()

        RowLayout {
            Layout.fillWidth: true
            spacing: Math.max(2, Math.round(6 * segRoot.uiScale))

            Text {
                text: segRoot.leftLabel
                color: root.textMuted
                font.family: "Noto Sans"
                font.pixelSize: Math.max(1, Math.round(8.4 * segRoot.uiScale))
                font.weight: Font.Bold
                font.letterSpacing: 0.8 * segRoot.uiScale
                Layout.alignment: Qt.AlignBaseline
            }

            Text {
                text: segRoot.valueText
                color: root.textPrimary
                font.family: "Noto Sans"
                font.pixelSize: Math.max(1, Math.round(10.8 * segRoot.uiScale))
                font.weight: Font.Bold
                font.letterSpacing: 0.3 * segRoot.uiScale
                Layout.alignment: Qt.AlignBaseline
            }

            Item { Layout.fillWidth: true }

            Text {
                text: segRoot.maxLabel
                color: "#98A4B3"
                font.family: "monospace"
                font.pixelSize: Math.max(1, Math.round(8.0 * segRoot.uiScale))
                font.weight: Font.Bold
                Layout.alignment: Qt.AlignBaseline
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.preferredHeight: Math.max(4, Math.round(11 * segRoot.uiScale))

            Rectangle {
                anchors.fill: parent
                color: "#3407090E"
                border.color: "#20FFFFFF"
                border.width: Math.max(1, Math.round(1 * segRoot.uiScale))
                radius: Math.max(1, Math.round(3.5 * segRoot.uiScale))
            }

            Canvas {
                id: segCanvas
                anchors.fill: parent
                anchors.margins: Math.max(1, Math.round(2 * segRoot.uiScale))
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()

                function pathRoundRect(ctx, x, y, w, h, r) {
                    var rad = Math.min(r, w * 0.5, h * 0.5)
                    ctx.beginPath()
                    ctx.moveTo(x + rad, y)
                    ctx.lineTo(x + w - rad, y)
                    ctx.quadraticCurveTo(x + w, y, x + w, y + rad)
                    ctx.lineTo(x + w, y + h - rad)
                    ctx.quadraticCurveTo(x + w, y + h, x + w - rad, y + h)
                    ctx.lineTo(x + rad, y + h)
                    ctx.quadraticCurveTo(x, y + h, x, y + h - rad)
                    ctx.lineTo(x, y + rad)
                    ctx.quadraticCurveTo(x, y, x + rad, y)
                    ctx.closePath()
                }

                onPaint: {
                    var ctx = getContext("2d")
                    ctx.reset()
                    var w = width
                    var h = height
                    if (w <= 4 || h <= 2) return

                    var s = segRoot.uiScale
                    var segments = root.barSegments
                    var gap = Math.max(1.0, 3.0 * s)
                    var segW = (w - gap * (segments - 1)) / segments
                    if (segW < 1.0) return

                    var radius = Math.min(h * 0.45, Math.max(1.0, 2.6 * s))
                    var ratio = (isFinite(segRoot.value) && segRoot.maxValue > 0)
                                ? Math.max(0, Math.min(1, segRoot.value / segRoot.maxValue))
                                : 0
                    var filled = ratio > 0 ? Math.max(1, Math.round(ratio * segments)) : 0
                    var strokeW = Math.max(0.5, 0.8 * s)
                    var inset = strokeW * 0.5

                    for (var i = 0; i < segments; i++) {
                        var x = i * (segW + gap)
                        if (i < filled) {
                            var t = filled > 1 ? (i / (filled - 1)) : 0
                            var r, g, b
                            var intensity = Math.min(1, t * 0.75 + ratio * 0.25)
                            r = Math.round(188 + (242 - 188) * intensity)
                            g = Math.round(22 + (42 - 22) * intensity)
                            b = Math.round(36 + (54 - 36) * intensity)
                            pathRoundRect(ctx, x, 0, segW, h, radius)
                            ctx.fillStyle = "rgb(" + r + "," + g + "," + b + ")"
                            ctx.fill()
                        } else {
                            pathRoundRect(ctx, x + inset, inset, Math.max(0.5, segW - strokeW), Math.max(0.5, h - strokeW), radius)
                            ctx.fillStyle = "rgba(255, 255, 255, 0.045)"
                            ctx.fill()
                            ctx.strokeStyle = "rgba(255, 255, 255, 0.11)"
                            ctx.lineWidth = strokeW
                            ctx.stroke()
                        }
                    }
                }
            }
        }
    }

    // Grafic dual CPU / GPU
    component DualGraph: Item {
        id: graphRoot
        property var solidData: []
        property var dashedData: []
        property int dataVersion: 0
        property real uiScale: 1.0

        onDataVersionChanged: graphCanvas.requestPaint()
        onUiScaleChanged: graphCanvas.requestPaint()
        onWidthChanged: graphCanvas.requestPaint()
        onHeightChanged: graphCanvas.requestPaint()

        Rectangle {
            anchors.fill: parent
            color: "#4A06080D"
            border.color: "#28FFFFFF"
            border.width: Math.max(1, Math.round(1 * graphRoot.uiScale))
            radius: Math.max(1, Math.round(3 * graphRoot.uiScale))
        }

        Canvas {
            id: graphCanvas
            anchors.fill: parent
            anchors.margins: Math.max(1, Math.round(1 * graphRoot.uiScale))

            function traceCurve(ctx, series, w, h, padY) {
                if (!series || series.length < 2) return false
                var n = series.length
                var usableH = Math.max(2, h - 2 * padY)
                var pts = []
                for (var i = 0; i < n; i++) {
                    var x = (i / (n - 1)) * w
                    var v = Math.max(0, Math.min(100, series[i]))
                    var y = h - padY - (v / 100.0) * usableH
                    pts.push({ x: x, y: y })
                }
                ctx.beginPath()
                ctx.moveTo(pts[0].x, pts[0].y)
                for (var j = 1; j < pts.length - 1; j++) {
                    var midX = (pts[j].x + pts[j + 1].x) * 0.5
                    var midY = (pts[j].y + pts[j + 1].y) * 0.5
                    ctx.quadraticCurveTo(pts[j].x, pts[j].y, midX, midY)
                }
                var last = pts[pts.length - 1]
                ctx.lineTo(last.x, last.y)
                return true
            }

            onPaint: {
                var ctx = getContext("2d")
                ctx.reset()
                var w = width
                var h = height
                if (w <= 2 || h <= 2) return

                var s = graphRoot.uiScale
                var padY = Math.max(1.5, 4 * s)

                ctx.strokeStyle = "rgba(255, 255, 255, 0.06)"
                ctx.lineWidth = Math.max(0.6, 1.0 * s)
                var rows = 3
                for (var r = 1; r < rows; r++) {
                    var gy = Math.round((h / rows) * r) + 0.5
                    ctx.beginPath()
                    ctx.moveTo(0, gy)
                    ctx.lineTo(w, gy)
                    ctx.stroke()
                }
                var cols = 13
                for (var c = 1; c < cols; c++) {
                    var gx = Math.round((w / cols) * c) + 0.5
                    ctx.beginPath()
                    ctx.moveTo(gx, 0)
                    ctx.lineTo(gx, h)
                    ctx.stroke()
                }

                if (traceCurve(ctx, graphRoot.solidData, w, h, padY)) {
                    ctx.lineTo(w, h)
                    ctx.lineTo(0, h)
                    ctx.closePath()
                    var grad = ctx.createLinearGradient(0, 0, 0, h)
                    grad.addColorStop(0.0, "rgba(230, 36, 51, 0.36)")
                    grad.addColorStop(1.0, "rgba(200, 30, 43, 0.02)")
                    ctx.fillStyle = grad
                    ctx.fill()

                    traceCurve(ctx, graphRoot.solidData, w, h, padY)
                    ctx.strokeStyle = "rgba(230, 36, 51, 0.24)"
                    ctx.lineWidth = Math.max(1.2, 3.4 * s)
                    ctx.lineJoin = "round"
                    ctx.lineCap = "round"
                    ctx.stroke()

                    traceCurve(ctx, graphRoot.solidData, w, h, padY)
                    ctx.strokeStyle = root.lineSolidColor
                    ctx.lineWidth = Math.max(1.0, 1.9 * s)
                    ctx.lineJoin = "round"
                    ctx.lineCap = "round"
                    ctx.stroke()
                }

                if (graphRoot.dashedData && graphRoot.dashedData.length >= 2) {
                    ctx.save()
                    ctx.setLineDash([Math.max(1.5, 4.2 * s), Math.max(1.0, 2.8 * s)])
                    if (traceCurve(ctx, graphRoot.dashedData, w, h, padY)) {
                        ctx.strokeStyle = root.lineDashedColor
                        ctx.lineWidth = Math.max(0.9, 1.6 * s)
                        ctx.lineJoin = "round"
                        ctx.lineCap = "round"
                        ctx.stroke()
                    }
                    ctx.restore()
                }
            }
        }
    }

    fullRepresentation: Item {
        id: cardRoot
        implicitWidth: 540
        implicitHeight: 400
        Layout.minimumWidth: 160
        Layout.minimumHeight: 120

        readonly property real baseW: 460.0
        readonly property real baseH: 340.0
        readonly property real uiScale: Math.max(0.25, Math.min(width / baseW, height / baseH))

        // Captura tapet pentru efectul de blur
        property Item wallpaperTarget: null
        property rect blurSourceRect: Qt.rect(0, 0, 0, 0)
        property real blurOffsetX: 0
        property real blurOffsetY: 0
        readonly property int blurPad: Math.max(12, Math.round(32 * uiScale))

        function findWallpaperItem() {
            var ancestors = []
            var cur = cardRoot
            while (cur) {
                ancestors.push(cur)
                try {
                    if (cur.wallpaper && cur.wallpaper.width !== undefined && cur.wallpaper.width > 0 && cur.wallpaper.height > 0 && ancestors.indexOf(cur.wallpaper) === -1) {
                        return cur.wallpaper
                    }
                } catch (e) {}
                cur = cur.parent
            }
            for (var i = ancestors.length - 1; i >= 0; i--) {
                var node = ancestors[i]
                if (!node || !node.children) continue
                for (var j = 0; j < node.children.length; j++) {
                    var ch = node.children[j]
                    if (!ch || ancestors.indexOf(ch) !== -1) continue
                    if (ch.width <= 0 || ch.height <= 0) continue
                    var name = String(ch)
                    if (name.indexOf("Wallpaper") !== -1 || ch.z <= -100) {
                        return ch
                    }
                }
            }
            return null
        }

        function updateBlurCrop() {
            if (!wallpaperTarget || !wallpaperTarget.visible || wallpaperTarget.width <= 0 || wallpaperTarget.height <= 0) {
                wallpaperTarget = findWallpaperItem()
            }
            if (!wallpaperTarget || blurClip.width <= 0 || blurClip.height <= 0) return

            var tl = blurClip.mapToItem(wallpaperTarget, 0, 0)
            var br = blurClip.mapToItem(wallpaperTarget, blurClip.width, blurClip.height)
            var wpW = wallpaperTarget.width
            var wpH = wallpaperTarget.height
            var pad = blurPad

            var cx1 = Math.max(0, Math.floor(tl.x - pad))
            var cy1 = Math.max(0, Math.floor(tl.y - pad))
            var cx2 = Math.min(wpW, Math.ceil(br.x + pad))
            var cy2 = Math.min(wpH, Math.ceil(br.y + pad))
            var cw = Math.max(0, cx2 - cx1)
            var ch = Math.max(0, cy2 - cy1)

            if (cw <= 0 || ch <= 0) return

            var ox = cx1 - tl.x
            var oy = cy1 - tl.y
            if (Math.abs(blurSourceRect.x - cx1) > 0.5 ||
                Math.abs(blurSourceRect.y - cy1) > 0.5 ||
                Math.abs(blurSourceRect.width - cw) > 0.5 ||
                Math.abs(blurSourceRect.height - ch) > 0.5 ||
                Math.abs(blurOffsetX - ox) > 0.5 ||
                Math.abs(blurOffsetY - oy) > 0.5) {
                blurSourceRect = Qt.rect(cx1, cy1, cw, ch)
                blurOffsetX = ox
                blurOffsetY = oy
            }
        }

        Component.onCompleted: Qt.callLater(updateBlurCrop)
        onWidthChanged: updateBlurCrop()
        onHeightChanged: updateBlurCrop()

        Timer {
            interval: 250
            running: true
            repeat: true
            onTriggered: cardRoot.updateBlurCrop()
        }

        // Container proportional centrat (pastreaza raportul 460:340 si pozitiile relative)
        Item {
            id: cardFrame
            width: Math.max(1, Math.round(cardRoot.baseW * cardRoot.uiScale))
            height: Math.max(1, Math.round(cardRoot.baseH * cardRoot.uiScale))
            anchors.centerIn: parent

            onXChanged: cardRoot.updateBlurCrop()
            onYChanged: cardRoot.updateBlurCrop()
            onWidthChanged: cardRoot.updateBlurCrop()
            onHeightChanged: cardRoot.updateBlurCrop()

            // Panou principal (blur + strat sticla + reflexie superioara + continut)
            Item {
                id: bgRect
                anchors.fill: parent
                anchors.margins: Math.max(2, Math.round(5 * cardRoot.uiScale))
                clip: true

                // Strat 1: Blur pe zona din tapet aflata in spatele cardului
                Item {
                    id: blurClip
                    anchors.fill: parent
                    anchors.margins: Math.max(1, Math.round(1 * cardRoot.uiScale))
                    clip: true
                    onWidthChanged: cardRoot.updateBlurCrop()
                    onHeightChanged: cardRoot.updateBlurCrop()

                    ShaderEffectSource {
                        id: bgSource
                        visible: false
                        live: true
                        hideSource: false
                        sourceItem: (cardRoot.blurSourceRect.width > 0 && cardRoot.blurSourceRect.height > 0) ? cardRoot.wallpaperTarget : null
                        sourceRect: cardRoot.blurSourceRect
                        x: cardRoot.blurOffsetX
                        y: cardRoot.blurOffsetY
                        width: cardRoot.blurSourceRect.width
                        height: cardRoot.blurSourceRect.height
                    }

                    MultiEffect {
                        id: bgBlur
                        visible: bgSource.sourceItem !== null
                        source: bgSource
                        x: bgSource.x
                        y: bgSource.y
                        width: bgSource.width
                        height: bgSource.height
                        blurEnabled: true
                        blur: root.blurStrength
                        blurMax: Math.max(8, Math.min(64, Math.round(root.blurRadius * cardRoot.uiScale)))
                        autoPaddingEnabled: false
                    }
                }

                // Strat 2: Tenta semitransparenta de sticla, bordura si reflexie superioara
                Rectangle {
                    anchors.fill: parent
                    color: "#8A080B10"
                    border.color: "#36FFFFFF"
                    border.width: Math.max(1, Math.round(1 * cardRoot.uiScale))
                    radius: Math.max(2, Math.round(5 * cardRoot.uiScale))

                    Rectangle {
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: parent.radius
                        anchors.rightMargin: parent.radius
                        anchors.topMargin: Math.max(1, Math.round(1 * cardRoot.uiScale))
                        height: Math.max(1, Math.round(1 * cardRoot.uiScale))
                        color: "#22FFFFFF"
                    }
                }

                // Strat 3: Continutul widgetului
                ColumnLayout {
                    id: contentCol
                    anchors.fill: parent
                    anchors.leftMargin: Math.max(4, Math.round(14 * cardRoot.uiScale))
                    anchors.rightMargin: Math.max(4, Math.round(14 * cardRoot.uiScale))
                    anchors.topMargin: Math.max(4, Math.round(11 * cardRoot.uiScale))
                    anchors.bottomMargin: Math.max(4, Math.round(10 * cardRoot.uiScale))
                    spacing: Math.max(2, Math.round(6 * cardRoot.uiScale))

                    // Header
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Math.max(3, Math.round(10 * cardRoot.uiScale))

                        Canvas {
                            id: chipIcon
                            Layout.preferredWidth: Math.max(8, Math.round(24 * cardRoot.uiScale))
                            Layout.preferredHeight: Layout.preferredWidth
                            Layout.alignment: Qt.AlignVCenter
                            onWidthChanged: requestPaint()
                            onHeightChanged: requestPaint()

                            onPaint: {
                                var ctx = getContext("2d")
                                ctx.reset()
                                var s = Math.min(width, height) / 28.0
                                ctx.scale(s, s)
                                ctx.strokeStyle = root.lineSolidColor
                                ctx.lineWidth = 1.9
                                ctx.lineCap = "round"
                                ctx.lineJoin = "round"

                                ctx.strokeRect(7, 7, 14, 14)
                                ctx.lineWidth = 1.5
                                ctx.strokeRect(11, 11, 6, 6)

                                ctx.lineWidth = 1.6
                                var pos = [10, 14, 18]
                                for (var i = 0; i < pos.length; i++) {
                                    var p = pos[i]
                                    ctx.beginPath(); ctx.moveTo(p, 7); ctx.lineTo(p, 3.2); ctx.stroke()
                                    ctx.beginPath(); ctx.moveTo(p, 21); ctx.lineTo(p, 24.8); ctx.stroke()
                                    ctx.beginPath(); ctx.moveTo(7, p); ctx.lineTo(3.2, p); ctx.stroke()
                                    ctx.beginPath(); ctx.moveTo(21, p); ctx.lineTo(24.8, p); ctx.stroke()
                                }
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Math.max(2, Math.round(7 * cardRoot.uiScale))

                            Text {
                                text: "System Monitor"
                                color: root.textPrimary
                                font.family: "Noto Sans"
                                font.pixelSize: Math.max(1, Math.round(14 * cardRoot.uiScale))
                                font.weight: Font.Bold
                                font.letterSpacing: 0.5 * cardRoot.uiScale
                                Layout.alignment: Qt.AlignVCenter
                            }

                            Item {
                                Layout.preferredWidth: Math.max(3, Math.round(9 * cardRoot.uiScale))
                                Layout.preferredHeight: Layout.preferredWidth
                                Layout.alignment: Qt.AlignVCenter

                                Rectangle {
                                    anchors.centerIn: parent
                                    width: parent.width
                                    height: parent.height
                                    radius: width * 0.5
                                    color: "#44E62433"
                                    visible: root.sensorsReady
                                }

                                Rectangle {
                                    anchors.centerIn: parent
                                    width: Math.max(2, Math.round(5.5 * cardRoot.uiScale))
                                    height: width
                                    radius: width * 0.5
                                    color: root.sensorsReady ? "#F03543" : "#7A8390"
                                }
                            }

                            Text {
                                text: "Live"
                                color: root.textPrimary
                                font.family: "Noto Sans"
                                font.pixelSize: Math.max(1, Math.round(14 * cardRoot.uiScale))
                                font.weight: Font.Bold
                                font.letterSpacing: 0.5 * cardRoot.uiScale
                                Layout.alignment: Qt.AlignVCenter
                            }

                            Item { Layout.fillWidth: true }
                        }
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.max(1, Math.round(1 * cardRoot.uiScale))
                        color: "#1EFFFFFF"
                    }

                    // 1. CPU & GPU (USAGE stanga, CPU / GPU aliniate dreapta)
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: Math.max(1, Math.round(4 * cardRoot.uiScale))

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Math.max(2, Math.round(6 * cardRoot.uiScale))

                            Text {
                                text: "Usage"
                                color: root.textPrimary
                                font.family: "Noto Sans"
                                font.pixelSize: Math.max(1, Math.round(8.0 * cardRoot.uiScale))
                                font.weight: Font.Bold
                                font.letterSpacing: 0.35 * cardRoot.uiScale
                                Layout.alignment: Qt.AlignVCenter
                            }

                            Item { Layout.fillWidth: true }

                            Rectangle {
                                Layout.preferredWidth: Math.max(4, Math.round(12 * cardRoot.uiScale))
                                Layout.preferredHeight: Math.max(1, Math.round(2 * cardRoot.uiScale))
                                Layout.alignment: Qt.AlignVCenter
                                color: root.lineSolidColor
                                radius: Math.max(1, Math.round(1 * cardRoot.uiScale))
                            }

                            Text {
                                text: "CPU"
                                color: root.textMuted
                                font.family: "Noto Sans"
                                font.pixelSize: Math.max(1, Math.round(8.4 * cardRoot.uiScale))
                                font.weight: Font.Bold
                                font.letterSpacing: 0.8 * cardRoot.uiScale
                                Layout.alignment: Qt.AlignVCenter
                            }

                            Text {
                                text: isFinite(root.cpuUsageVal) ? root.cpuUsageVal.toFixed(1) + "%" : "--"
                                color: root.textPrimary
                                font.family: "Noto Sans"
                                font.pixelSize: Math.max(1, Math.round(10.8 * cardRoot.uiScale))
                                font.weight: Font.Bold
                                Layout.alignment: Qt.AlignVCenter
                            }

                            Item { Layout.preferredWidth: Math.max(3, Math.round(10 * cardRoot.uiScale)) }

                            Row {
                                spacing: Math.max(1, Math.round(2 * cardRoot.uiScale))
                                Layout.alignment: Qt.AlignVCenter
                                Rectangle {
                                    width: Math.max(2, Math.round(5 * cardRoot.uiScale))
                                    height: Math.max(1, Math.round(2 * cardRoot.uiScale))
                                    color: root.lineDashedColor
                                    radius: Math.max(1, Math.round(1 * cardRoot.uiScale))
                                }
                                Rectangle {
                                    width: Math.max(2, Math.round(5 * cardRoot.uiScale))
                                    height: Math.max(1, Math.round(2 * cardRoot.uiScale))
                                    color: root.lineDashedColor
                                    radius: Math.max(1, Math.round(1 * cardRoot.uiScale))
                                }
                            }

                            Text {
                                text: "GPU"
                                color: root.textMuted
                                font.family: "Noto Sans"
                                font.pixelSize: Math.max(1, Math.round(8.4 * cardRoot.uiScale))
                                font.weight: Font.Bold
                                font.letterSpacing: 0.8 * cardRoot.uiScale
                                Layout.alignment: Qt.AlignVCenter
                            }

                            Text {
                                text: isFinite(root.gpuUsageVal) ? Math.round(root.gpuUsageVal) + "%" : "--"
                                color: root.textPrimary
                                font.family: "Noto Sans"
                                font.pixelSize: Math.max(1, Math.round(10.8 * cardRoot.uiScale))
                                font.weight: Font.Bold
                                Layout.alignment: Qt.AlignVCenter
                            }
                        }

                        DualGraph {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Layout.minimumHeight: 0
                            solidData: root.cpuUsageHist
                            dashedData: root.gpuUsageHist
                            dataVersion: root.dataVersion
                            uiScale: cardRoot.uiScale
                        }
                    }

                    // 2. Temperaturi
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Math.max(1, Math.round(4 * cardRoot.uiScale))

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: Math.max(1, Math.round(1 * cardRoot.uiScale))
                            color: "#18FFFFFF"
                        }

                        Text {
                            text: "Temperature"
                            color: root.textPrimary
                            font.family: "Noto Sans"
                            font.pixelSize: Math.max(1, Math.round(8.0 * cardRoot.uiScale))
                            font.weight: Font.Bold
                            font.letterSpacing: 0.35 * cardRoot.uiScale
                        }

                        SegmentedBar {
                            Layout.fillWidth: true
                            value: isFinite(root.cpuTempVal) ? root.cpuTempVal : 0
                            maxValue: root.cpuThrottleTemp
                            leftLabel: "CPU"
                            valueText: isFinite(root.cpuTempVal) ? root.cpuTempVal.toFixed(1) + " °C" : "--"
                            maxLabel: Math.round(root.cpuThrottleTemp) + " °C"
                            isThermal: true
                            uiScale: cardRoot.uiScale
                        }

                        SegmentedBar {
                            Layout.fillWidth: true
                            value: isFinite(root.gpuTempVal) ? root.gpuTempVal : 0
                            maxValue: root.gpuThrottleTemp
                            leftLabel: "GPU"
                            valueText: isFinite(root.gpuTempVal) ? Math.round(root.gpuTempVal) + " °C" : "--"
                            maxLabel: Math.round(root.gpuThrottleTemp) + " °C"
                            isThermal: true
                            uiScale: cardRoot.uiScale
                        }
                    }

                    // 3. Memorie
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Math.max(1, Math.round(4 * cardRoot.uiScale))

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: Math.max(1, Math.round(1 * cardRoot.uiScale))
                            color: "#18FFFFFF"
                        }

                        Text {
                            text: "Memory"
                            color: root.textPrimary
                            font.family: "Noto Sans"
                            font.pixelSize: Math.max(1, Math.round(8.0 * cardRoot.uiScale))
                            font.weight: Font.Bold
                            font.letterSpacing: 0.35 * cardRoot.uiScale
                        }

                        SegmentedBar {
                            Layout.fillWidth: true
                            value: isFinite(root.ramUsedGiB) ? root.ramUsedGiB : 0
                            maxValue: root.ramMaxGiB
                            leftLabel: "RAM"
                            valueText: isFinite(root.ramUsedGiB) ? root.ramUsedGiB.toFixed(1) + " GiB" : "--"
                            maxLabel: Math.round(root.ramMaxGiB) + " GiB"
                            isThermal: false
                            uiScale: cardRoot.uiScale
                        }

                        SegmentedBar {
                            Layout.fillWidth: true
                            value: isFinite(root.vramUsedGiB) ? root.vramUsedGiB : 0
                            maxValue: root.vramMaxGiB
                            leftLabel: "VRAM"
                            valueText: isFinite(root.vramUsedGiB) ? root.vramUsedGiB.toFixed(1) + " GiB" : "--"
                            maxLabel: Math.round(root.vramMaxGiB) + " GiB"
                            isThermal: false
                            uiScale: cardRoot.uiScale
                        }
                    }

                    // Footer
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Math.max(2, Math.round(6 * cardRoot.uiScale))

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: Math.max(1, Math.round(1 * cardRoot.uiScale))
                            color: "#18FFFFFF"
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Math.max(2, Math.round(6 * cardRoot.uiScale))

                            Text {
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                text: "Uptime: " + root.formatUptime(root.uptimeVal)
                                color: root.textMuted
                                font.family: "Noto Sans"
                                font.pixelSize: Math.max(1, Math.round(8.5 * cardRoot.uiScale))
                                font.weight: Font.Bold
                                font.letterSpacing: 0.35 * cardRoot.uiScale
                                elide: Text.ElideRight
                            }

                            RowLayout {
                                Layout.alignment: Qt.AlignVCenter
                                spacing: Math.max(1, Math.round(4 * cardRoot.uiScale))

                                NetArrow {
                                    pointingDown: true
                                    uiScale: cardRoot.uiScale
                                }

                                Text {
                                    Layout.alignment: Qt.AlignVCenter
                                    text: root.formatNetRate(root.netDownVal)
                                    color: root.textMuted
                                    font.family: "monospace"
                                    font.pixelSize: Math.max(1, Math.round(8.5 * cardRoot.uiScale))
                                    font.weight: Font.Bold
                                }

                                Item { Layout.preferredWidth: Math.max(2, Math.round(4 * cardRoot.uiScale)) }

                                NetArrow {
                                    pointingDown: false
                                    uiScale: cardRoot.uiScale
                                }

                                Text {
                                    Layout.alignment: Qt.AlignVCenter
                                    text: root.formatNetRate(root.netUpVal)
                                    color: root.textMuted
                                    font.family: "monospace"
                                    font.pixelSize: Math.max(1, Math.round(8.5 * cardRoot.uiScale))
                                    font.weight: Font.Bold
                                }
                            }
                        }
                    }
                }
            }

            // Colturi rosii simple ancorate direct pe cardFrame
            Item {
                anchors.fill: parent
                property int len: Math.max(5, Math.round(16 * cardRoot.uiScale))
                property int thick: Math.max(2, Math.round(2.4 * cardRoot.uiScale))
                property int glowPad: Math.max(1, Math.round(1.6 * cardRoot.uiScale))
                property color cornerColor: "#E62433"
                property color glowColor: "#4CE62433"

                // Stanga-sus
                Rectangle { x: 0; y: 0; width: parent.len + parent.glowPad * 2; height: parent.thick + parent.glowPad * 2; radius: parent.glowPad; color: parent.glowColor }
                Rectangle { x: 0; y: 0; width: parent.thick + parent.glowPad * 2; height: parent.len + parent.glowPad * 2; radius: parent.glowPad; color: parent.glowColor }
                Rectangle { x: parent.glowPad; y: parent.glowPad; width: parent.len; height: parent.thick; color: parent.cornerColor }
                Rectangle { x: parent.glowPad; y: parent.glowPad; width: parent.thick; height: parent.len; color: parent.cornerColor }

                // Dreapta-sus
                Rectangle { x: parent.width - parent.len - parent.glowPad * 2; y: 0; width: parent.len + parent.glowPad * 2; height: parent.thick + parent.glowPad * 2; radius: parent.glowPad; color: parent.glowColor }
                Rectangle { x: parent.width - parent.thick - parent.glowPad * 2; y: 0; width: parent.thick + parent.glowPad * 2; height: parent.len + parent.glowPad * 2; radius: parent.glowPad; color: parent.glowColor }
                Rectangle { x: parent.width - parent.len - parent.glowPad; y: parent.glowPad; width: parent.len; height: parent.thick; color: parent.cornerColor }
                Rectangle { x: parent.width - parent.thick - parent.glowPad; y: parent.glowPad; width: parent.thick; height: parent.len; color: parent.cornerColor }

                // Stanga-jos
                Rectangle { x: 0; y: parent.height - parent.thick - parent.glowPad * 2; width: parent.len + parent.glowPad * 2; height: parent.thick + parent.glowPad * 2; radius: parent.glowPad; color: parent.glowColor }
                Rectangle { x: 0; y: parent.height - parent.len - parent.glowPad * 2; width: parent.thick + parent.glowPad * 2; height: parent.len + parent.glowPad * 2; radius: parent.glowPad; color: parent.glowColor }
                Rectangle { x: parent.glowPad; y: parent.height - parent.thick - parent.glowPad; width: parent.len; height: parent.thick; color: parent.cornerColor }
                Rectangle { x: parent.glowPad; y: parent.height - parent.len - parent.glowPad; width: parent.thick; height: parent.len; color: parent.cornerColor }

                // Dreapta-jos
                Rectangle { x: parent.width - parent.len - parent.glowPad * 2; y: parent.height - parent.thick - parent.glowPad * 2; width: parent.len + parent.glowPad * 2; height: parent.thick + parent.glowPad * 2; radius: parent.glowPad; color: parent.glowColor }
                Rectangle { x: parent.width - parent.thick - parent.glowPad * 2; y: parent.height - parent.len - parent.glowPad * 2; width: parent.thick + parent.glowPad * 2; height: parent.len + parent.glowPad * 2; radius: parent.glowPad; color: parent.glowColor }
                Rectangle { x: parent.width - parent.len - parent.glowPad; y: parent.height - parent.thick - parent.glowPad; width: parent.len; height: parent.thick; color: parent.cornerColor }
                Rectangle { x: parent.width - parent.thick - parent.glowPad; y: parent.height - parent.len - parent.glowPad; width: parent.thick; height: parent.len; color: parent.cornerColor }
            }
        }
    }
}
