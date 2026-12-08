// sea-shell — Native Tok v2 In-Game Mini Performance HUD (Super+Alt+H).
// Click-through corner telemetry pill: CPU %, CPU °C, GPU %, GPU °C, Power W, RAM, Battery + live sparkline.
// Zero overhead when hidden (polling Timer runs ONLY while visible).
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick

Scope {
    id: gh
    property bool shown: false
    property int cpuPct: 0
    property int cpuTemp: 0
    property int gpuPct: 0
    property int gpuTemp: 0
    property int gpuW: 0
    property string ramText: ""
    property string batText: ""
    property var history: []

    function toggle() { gh.shown = !gh.shown; }
    function open() { gh.shown = true; }
    function close() { gh.shown = false; }

    Timer {
        interval: 1200
        repeat: true
        running: gh.shown
        triggeredOnStart: true
        onTriggered: if (!pollProc.running) pollProc.running = true
    }

    Process {
        id: pollProc
        command: ["python3", "-c",
            "import json,pathlib,subprocess,time\n" +
            "def cpu_t():\n" +
            "    for h in pathlib.Path('/sys/class/hwmon').glob('hwmon*'):\n" +
            "        try:\n" +
            "            if (h/'name').read_text().strip() in ('coretemp','k10temp','zenpower'):\n" +
            "                vals=[int(p.read_text())//1000 for p in h.glob('temp*_input')]\n" +
            "                if vals: return max(vals)\n" +
            "        except Exception: pass\n" +
            "    return 0\n" +
            "def mem():\n" +
            "    d={}\n" +
            "    for ln in pathlib.Path('/proc/meminfo').read_text().splitlines():\n" +
            "        p=ln.split()\n" +
            "        if len(p)>=2: d[p[0].rstrip(':')]=int(p[1])\n" +
            "    used=(d.get('MemTotal',0)-d.get('MemAvailable',0))/1048576\n" +
            "    return f'{used:.1f}G'\n" +
            "def load():\n" +
            "    def rd():\n" +
            "        a=[int(x) for x in pathlib.Path('/proc/stat').read_text().splitlines()[0].split()[1:8]]\n" +
            "        return a[3]+a[4], sum(a)\n" +
            "    i1,t1=rd(); time.sleep(0.12); i2,t2=rd()\n" +
            "    return max(0,min(100,round(100*(1-(i2-i1)/max(1,t2-t1)))))\n" +
            "gpu_p=gpu_t=gpu_w=0\n" +
            "try:\n" +
            "    r=subprocess.run(['nvidia-smi','--query-gpu=utilization.gpu,temperature.gpu,power.draw','--format=csv,noheader,nounits'],capture_output=True,text=True,timeout=1)\n" +
            "    if r.returncode==0 and r.stdout.strip():\n" +
            "        a=[x.strip() for x in r.stdout.strip().splitlines()[0].split(',')]\n" +
            "        gpu_p=int(float(a[0])); gpu_t=int(float(a[1])); gpu_w=int(round(float(a[2])))\n" +
            "except Exception: pass\n" +
            "bat=''\n" +
            "for b in pathlib.Path('/sys/class/power_supply').glob('BAT*'):\n" +
            "    try: bat=(b/'capacity').read_text().strip()+'%'; break\n" +
            "    except Exception: pass\n" +
            "print(json.dumps({'cpu':load(),'ct':cpu_t(),'gpu':gpu_p,'gt':gpu_t,'gw':gpu_w,'ram':mem(),'bat':bat}))\n"
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(text.trim() || "{}");
                    gh.cpuPct = j.cpu || 0;
                    gh.cpuTemp = j.ct || 0;
                    gh.gpuPct = j.gpu || 0;
                    gh.gpuTemp = j.gt || 0;
                    gh.gpuW = j.gw || 0;
                    gh.ramText = j.ram || "";
                    gh.batText = j.bat || "";
                    var h = gh.history.slice();
                    h.push(Math.max(gh.cpuPct, gh.gpuPct));
                    if (h.length > 24) h.shift();
                    gh.history = h;
                    spark.requestPaint();
                } catch (e) {}
            }
        }
    }

    PanelWindow {
        id: win
        readonly property real ui: Tok.uiFor(win.screen)
        visible: gh.shown
        anchors { top: true; left: true }
        margins { top: 44; left: 14 }
        implicitWidth: Math.round((pill.implicitWidth + 4) * ui)
        implicitHeight: Math.round((pill.implicitHeight + 4) * ui)
        mask: Region {}   // 100% click-through so gameplay input is never intercepted
        color: "transparent"
        WlrLayershell.namespace: "sea-shell:gamehud"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        Binding { target: win.contentItem; property: "scale"; value: win.ui }

        Rectangle {
            id: pill
            implicitWidth: row.implicitWidth + 24
            implicitHeight: 34
            radius: 17
            color: Tok.alpha(Tok.surface, 0.88)
            border.width: 1; border.color: Tok.hairline

            Row {
                id: row
                anchors.centerIn: parent
                spacing: 10

                Row {
                    spacing: 4; anchors.verticalCenter: parent.verticalCenter
                    IndText { text: "CPU"; sz: 10; color: Tok.ink3; font.weight: Font.Bold }
                    IndText { text: gh.cpuPct + "%"; sz: 11; mono: true; font.weight: Font.DemiBold; color: gh.cpuPct >= 85 ? Tok.crit : Tok.accent }
                    IndText { visible: gh.cpuTemp > 0; text: gh.cpuTemp + "°"; sz: 11; mono: true; color: gh.cpuTemp >= 90 ? Tok.crit : Tok.ink2 }
                }
                Rectangle { width: 1; height: 14; color: Tok.hairline; anchors.verticalCenter: parent.verticalCenter }
                Row {
                    spacing: 4; anchors.verticalCenter: parent.verticalCenter
                    IndText { text: "GPU"; sz: 10; color: Tok.ink3; font.weight: Font.Bold }
                    IndText { text: gh.gpuPct + "%"; sz: 11; mono: true; font.weight: Font.DemiBold; color: Tok.seaTone }
                    IndText { visible: gh.gpuTemp > 0; text: gh.gpuTemp + "°"; sz: 11; mono: true; color: gh.gpuTemp >= 85 ? Tok.crit : Tok.ink2 }
                    IndText { visible: gh.gpuW > 0; text: gh.gpuW + "W"; sz: 10; mono: true; color: Tok.ink3 }
                }
                Rectangle { width: 1; height: 14; color: Tok.hairline; anchors.verticalCenter: parent.verticalCenter }
                Row {
                    spacing: 4; anchors.verticalCenter: parent.verticalCenter
                    IndText { text: "RAM"; sz: 10; color: Tok.ink3; font.weight: Font.Bold }
                    IndText { text: gh.ramText || "—"; sz: 11; mono: true; color: Tok.ink2 }
                }
                Canvas {
                    id: spark
                    width: 44; height: 16
                    anchors.verticalCenter: parent.verticalCenter
                    onPaint: {
                        var c = getContext("2d");
                        c.clearRect(0, 0, width, height);
                        var pts = gh.history;
                        if (!pts || pts.length < 2) return;
                        c.beginPath();
                        for (var i = 0; i < pts.length; i++) {
                            var x = (i / Math.max(1, pts.length - 1)) * width;
                            var y = height - 2 - (Math.min(100, Math.max(0, pts[i])) / 100) * (height - 4);
                            if (i === 0) c.moveTo(x, y); else c.lineTo(x, y);
                        }
                        c.lineWidth = 1.6;
                        c.strokeStyle = Tok.accent;
                        c.stroke();
                    }
                }
            }
        }
    }
}
