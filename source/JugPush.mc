import Toybox.Application;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.WatchUi;

// JugglucoNG push receiver (Kerfstok wire protocol).
//
// JugglucoNG, like Juggluco, can talk to a Garmin Connect IQ app through the
// Connect IQ Mobile SDK: the phone sends application messages to the app id
// configured in JugglucoNG (Settings > Watch > Garmin / Kerfstok > ID) and the
// watch app replies the same way. Messages are lists whose first element is a
// kind code. The constants and shapes below mirror nums/consts + nums/AllData
// in ctqvva/JugglucoNG (GPL-3.0); the receiver itself is original code.
//
// Live readings arrive as [GLUCOSE, [sensorId, epochSeconds, value, rate,
// alarmCode, mmolFlag]] each time the sensor produces a reading, which for
// 1-minute sensors (e.g. Libre 3) means once a minute with no polling limit.
// History arrives as [PUTNUMS, base, begin, end, [[time, value, label], ...]]
// chunks (base 0 is glucose) and must be acknowledged with GOTNUMS, or the
// phone stops sending. Values are in the phone display unit; the mmol flag in
// GLUCOSE (or PUTPRECISION labels flow) says which one.
(:background)
module JugPush {
    const HEART = 100;
    const LABELS = 200;
    const CLEAR_NUMS = 201;
    const PUTNUMS = 202;
    const PUTLABELS = 203;
    const MORENUMS = 205;
    const GOTNUMS = 206;
    const SHOW = 207;
    const STRING = 208;
    const INFO = 210;
    const NOMORENUMS = 211;
    const DELETE_NUMS = 212;
    const HAVENUMS = 213;
    const GLUCOSE = 214;
    const START = 215;
    const STOP = 216;
    const DELETED = 217;
    const PUTPRECISION = 218;
    const RECEIVEDPRECISION = 219;
    const RECEIVEDLABELS = 220;
    const GLUNITS = 221;
    const SHORTCUTS = 222;
    const RECEIVEDCUTS = 223;
    const SENDERROR = 225;
    const SETENDNUM = 226;
    const GETENDNUM = 227;
    const DIDSETENDNUM = 228;
    const GOTGLUCOSE = 229;
    const COLORBLACK = 230;
    const STOPALARM = 231;
    const GOTSTOPALARM = 232;
    const NUMS = 0;

    const START_RESEND_SECONDS = 90;

    // Entry point for every phone message. The payload may be one message list
    // or a list of message lists, depending on the transport path, so accept both.
    function handle(data) as Void {
        if (!(data instanceof Array) || data.size() == 0) {
            return;
        }
        if ((data as Array)[0] instanceof Array) {
            for (var i = 0; i < data.size(); i++) {
                handleOne(data[i]);
            }
        } else {
            handleOne(data);
        }
    }

    function handleOne(m) as Void {
        if (!(m instanceof Array) || m.size() == 0 || !(m[0] instanceof Number)) {
            return;
        }
        var kind = m[0].toNumber();
        switch (kind) {
            case GLUCOSE:
                onGlucose(m);
                break;
            case PUTNUMS:
                onPutNums(m);
                break;
            case PUTLABELS:
                reply([RECEIVEDLABELS]);
                break;
            case PUTPRECISION:
                reply([RECEIVEDPRECISION]);
                break;
            case SETENDNUM:
                onSetEndNum(m);
                break;
            case GETENDNUM:
                if (m.size() >= 2) {
                    var base = m[1].toNumber();
                    reply([SETENDNUM, base, ourLast(base)]);
                }
                break;
            case NUMS:
                // Phone asks for watch-side numbers from an index. We keep no
                // watch-entered numbers, so answer with our last index.
                if (m.size() >= 2) {
                    reply([NOMORENUMS, m[1].toNumber(), ourLast(m[1].toNumber())]);
                }
                break;
            case DELETE_NUMS:
                if (m.size() >= 3) {
                    var end = (m.size() >= 4) ? m[3].toNumber() : m[2].toNumber();
                    reply([DELETED, m[1].toNumber(), m[2].toNumber(), end]);
                }
                break;
            case START:
                // Presence check from the phone: ask it to start glucose sync.
                sendStart();
                break;
            case SHORTCUTS:
                reply([RECEIVEDCUTS]);
                break;
            case COLORBLACK:
                if (m.size() >= 2) {
                    var jug = SugarModel.loadJug();
                    jug["dark"] = (m[1].toNumber() == 1);
                    SugarModel.saveJug(jug);
                }
                break;
            case GLUNITS:
                if (m.size() >= 2) {
                    var jug2 = SugarModel.loadJug();
                    jug2["mmol"] = (m[1].toNumber() == 1);
                    SugarModel.saveJug(jug2);
                }
                break;
            case STOPALARM:
                reply([GOTSTOPALARM]);
                break;
            default:
                break;
        }
    }

    // [214, [sensorId, epochSeconds, value, ratePerMinute, alarmOrLowCode, mmolFlag]]
    function onGlucose(m as Array) as Void {
        if (m.size() < 2 || !(m[1] instanceof Array)) {
            return;
        }
        var p = m[1] as Array;
        if (p.size() < 6) {
            return;
        }
        var tim = p[1].toNumber();
        var glu = p[2].toFloat();
        var rate = p[3].toFloat();
        var off = p[4].toNumber();
        var mmol = (p[5].toNumber() == 1);
        var mgdl = SugarModel.roundMgdl(mmol ? glu * SugarConfig.MMOL : glu);
        var rateMgdl = mmol ? rate * SugarConfig.MMOL : rate;

        var jug = SugarModel.loadJug();
        jug["mmol"] = mmol;
        jug["lastPushRecv"] = SugarModel.nowSec();
        SugarModel.saveJug(jug);

        var now = SugarModel.nowSec();
        var state = SugarModel.loadState();
        var hist = (state["hist"] instanceof Array) ? state["hist"] as Array : [];
        hist = SugarModel.mergePoints(hist, [[tim, mgdl]], now);
        state["hist"] = hist;
        state["t"] = tim;
        state["sgv"] = mgdl;
        state["src"] = SugarConfig.SRC_JUG_PUSH;
        state["rate"] = rateMgdl;
        state["dirIdx"] = SugarModel.directionFromRate(rateMgdl);
        state["alarm"] = off & 15;
        state["dispMmol"] = mmol;
        state["recv"] = now;
        var cad = SugarModel.medianCadence(hist);
        if (cad != null) {
            state["cad"] = cad;
        }
        var delta = SugarModel.deltaOverFive(hist, (cad == null) ? 300 : cad);
        if (delta instanceof Number) {
            state["delta"] = delta;
        } else {
            state.remove("delta");
        }
        SugarModel.saveState(state);
        SugarModel.clearError();
        reply([GOTGLUCOSE]);
        WatchUi.requestUpdate();
    }

    // [202, base, begin, end, [[epochSeconds32, value, label, meal?], ...]]
    function onPutNums(m as Array) as Void {
        if (m.size() < 5) {
            return;
        }
        var base = m[1].toNumber();
        var begin = m[2].toNumber();
        var end = m[3].toNumber();
        var ar = m[4];
        var jug = SugarModel.loadJug();
        jug["lastBase" + base.toString()] = end;
        if (base == 0 && ar instanceof Array) {
            var knownMmol = jug["mmol"];
            var points = [];
            for (var i = 0; i < ar.size(); i++) {
                var e = ar[i];
                if (!(e instanceof Array) || e.size() < 2) {
                    continue;
                }
                var t = e[0].toNumber();
                if (t < 0) {
                    t = t + 4294967296;
                }
                points.add([t, convertValue(e[1].toFloat(), knownMmol)]);
            }
            if (points.size() > 0) {
                var now = SugarModel.nowSec();
                var state = SugarModel.loadState();
                var hist = (state["hist"] instanceof Array) ? state["hist"] as Array : [];
                hist = SugarModel.mergePoints(hist, points, now);
                state["hist"] = hist;
                var newest = hist[hist.size() - 1] as Array;
                var stateT = (state["t"] instanceof Number) ? state["t"] : 0;
                if (newest[0].toNumber() >= stateT) {
                    state["t"] = newest[0].toNumber();
                    state["sgv"] = newest[1].toNumber();
                    if (state["src"] == null) {
                        state["src"] = SugarConfig.SRC_JUG_PUSH;
                    }
                }
                SugarModel.saveState(state);
                SugarModel.clearError();
                WatchUi.requestUpdate();
            }
        }
        SugarModel.saveJug(jug);
        reply([GOTNUMS, base, begin, end]);
    }

    function onSetEndNum(m as Array) as Void {
        if (m.size() < 3) {
            return;
        }
        var jug = SugarModel.loadJug();
        jug["phoneEnd" + m[1].toNumber().toString()] = m[2].toNumber();
        SugarModel.saveJug(jug);
        reply([DIDSETENDNUM, m[1].toNumber(), m[2].toNumber()]);
    }

    function ourLast(base as Number) as Number {
        var jug = SugarModel.loadJug();
        var v = jug["lastBase" + base.toString()];
        return (v instanceof Number) ? v : 0;
    }

    // Phone display-unit value to mg/dL. Trust the mmol flag from GLUCOSE when
    // known; otherwise glucose above 30 can only be mg/dL.
    function convertValue(val as Float, knownMmol) as Number {
        if (knownMmol instanceof Boolean) {
            return SugarModel.roundMgdl(knownMmol ? val * SugarConfig.MMOL : val);
        }
        if (val > 30) {
            return SugarModel.roundMgdl(val);
        }
        return SugarModel.roundMgdl(val * SugarConfig.MMOL);
    }

    function reply(payload as Array) as Void {
        sendToPhone(payload);
    }

    function sendToPhone(payload as Array) as Void {
        try {
            Communications.transmit(payload, null, null);
        } catch (ex) {
        }
    }

    // Ask the phone to start sending glucose (its [START] handler runs a sync).
    function sendStart() as Void {
        var jug = SugarModel.loadJug();
        jug["lastStartSent"] = SugarModel.nowSec();
        SugarModel.saveJug(jug);
        sendToPhone([START]);
    }

    // Called once a minute by the face: re-ask when pushes stopped arriving.
    function maybeResendStart(now as Number) as Void {
        if (SugarConfig.source() != SugarConfig.SRC_JUG_PUSH) {
            return;
        }
        var jug = SugarModel.loadJug();
        var lastSent = jug["lastStartSent"];
        if (!(lastSent instanceof Number) || now - lastSent >= START_RESEND_SECONDS) {
            sendStart();
        }
    }

    // Snooze/stop the phone alarm from the watch (sent on tap in the face).
    function sendStopAlarm() as Void {
        sendToPhone([STOPALARM]);
    }
}
