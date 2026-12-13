import Toybox.Activity;
import Toybox.ActivityMonitor;
import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.WatchUi;

// The watch face: time/date, glucose with trend/delta/age, a time-proportional
// graph, optional loop line (IOB/COB/TBR) and a row of optional data fields
// (steps, floors, heart rate, battery, notifications). Every row item can be
// turned off in the face settings; hidden items close up and the rest spread
// out. ShowFloors defaults to off (e.g. on vivoactive 6).
class FaceView extends WatchUi.WatchFace {
    private var _sleeping as Boolean = false;
    private var _checkedMinute as Number = -1;
    private var _drawnMinute as Number = -1;
    private var _drawnReadingT as Number = -1;

    private const DOW = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
    private const MON = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];

    function initialize() {
        WatchFace.initialize();
    }

    function onLayout(dc as Dc) as Void {
        // Layout is computed from the screen size in onUpdate; nothing cached.
    }

    function onEnterSleep() as Void {
        _sleeping = true;
        WatchUi.requestUpdate();
    }

    function onExitSleep() as Void {
        _sleeping = false;
        (Application.getApp() as JugFaceApp).fetchIfStale();
        _drawnMinute = -1;
        WatchUi.requestUpdate();
    }

    function onUpdate(dc as Dc) as Void {
        if (dc has :setAntiAlias) {
            dc.setAntiAlias(true);
        }
        var now = Time.now();
        var minute = now.value().toNumber() / 60;
        if (minute != _checkedMinute) {
            _checkedMinute = minute;
            (Application.getApp() as JugFaceApp).ensureScheduled();
            JugPush.maybeResendStart(minute * 60);
        }
        var state = SugarModel.loadState();
        var readingT = (state["t"] instanceof Number) ? state["t"] : -1;
        if (minute == _drawnMinute && readingT == _drawnReadingT && !_sleeping) {
            return;
        }
        if (_sleeping && minute == _drawnMinute && readingT == _drawnReadingT) {
            return;
        }
        _drawnMinute = minute;
        _drawnReadingT = readingT;
        draw(dc, state, now);
    }

    private function draw(dc as Dc, state as Dictionary, now as Time.Moment) as Void {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();

        var lowPower = _sleeping || SugarConfig.getBool("LowPowerMode", false);
        var nowSec = now.value().toNumber();
        var settings = System.getDeviceSettings();
        var timeFont = (w >= 360) ? Graphics.FONT_LARGE : Graphics.FONT_MEDIUM;

        var t = state["t"];
        var hasData = (t instanceof Number) && (state["sgv"] instanceof Number);
        var ageSec = hasData ? (nowSec - t) : 0;
        var staleAfter = ((state["src"] != null) && state["src"] == SugarConfig.SRC_JUG_PUSH) ? 180 : 900;
        var stale = !hasData || ageSec > staleAfter;
        var mgdl = hasData ? state["sgv"].toNumber() : 0;
        var mmol = displayMmol(state);
        var colorize = SugarConfig.getBool("ColorizeBg", true);
        var glucoseColor = stale ? Graphics.COLOR_DK_GRAY
            : (colorize ? rangeColor(mgdl) : Graphics.COLOR_WHITE);

        if (lowPower) {
            drawTime(dc, cx, h * 0.34, timeFont, settings, Graphics.COLOR_WHITE);
            var lpFont = (w >= 300) ? Graphics.FONT_NUMBER_TALL : Graphics.FONT_MEDIUM;
            centered(dc, cx, h * 0.60, lpFont, hasData ? fmtValue(mgdl, mmol) : "--", glucoseColor);
            dc.setColor(glucoseColor, Graphics.COLOR_BLACK);
            dc.setPenWidth(3);
            dc.drawLine(Math.round(w * 0.30).toNumber(), Math.round(h * 0.72).toNumber(), Math.round(w * 0.70).toNumber(), Math.round(h * 0.72).toNumber());
            dc.setPenWidth(1);
            if (hasData && SugarConfig.getBool("ShowAge", true)) {
                centered(dc, cx, h * 0.78, Graphics.FONT_TINY, fmtAge(ageSec), Graphics.COLOR_DK_GRAY);
            }
            return;
        }

        var timeY = h * 0.15;
        drawTime(dc, cx, timeY, timeFont, settings, Graphics.COLOR_WHITE);
        var cursorY = timeY + dc.getFontHeight(timeFont) * 0.62;
        if (SugarConfig.getBool("ShowDate", true)) {
            var info = Gregorian.info(now, Gregorian.FORMAT_SHORT);
            var dow = info.day_of_week;
            var mon = info.month;
            var dateStr = "";
            if (dow instanceof String) {
                dateStr = dateStr + dow + " ";
            } else if (dow instanceof Number && dow >= 1 && dow <= 7) {
                dateStr = dateStr + DOW[dow - 1] + " ";
            }
            dateStr = dateStr + info.day.toString() + " ";
            if (mon instanceof String) {
                dateStr = dateStr + mon;
            } else if (mon instanceof Number && mon >= 1 && mon <= 12) {
                dateStr = dateStr + MON[mon - 1];
            }
            centered(dc, cx, cursorY + 6, Graphics.FONT_TINY, dateStr, Graphics.COLOR_LT_GRAY);
            cursorY = cursorY + dc.getFontHeight(Graphics.FONT_TINY) + 10;
        }

        // Glucose value with trend arrow beside it.
        var glucoseFont = (w >= 300) ? Graphics.FONT_NUMBER_TALL : Graphics.FONT_MEDIUM;
        var valueStr = hasData ? fmtValue(mgdl, mmol) : "--";
        var glucoseY = cursorY + dc.getFontHeight(glucoseFont) * 0.42;
        centered(dc, cx, glucoseY, glucoseFont, valueStr, glucoseColor);
        if (hasData) {
            var halfW = dc.getTextWidthInPixels(valueStr, glucoseFont) / 2;
            var dirIdx = trendIndex(state, mgdl);
            if (dirIdx != 99) {
                var arrowSize = dc.getFontHeight(glucoseFont) * 0.30;
                drawTrendArrow(dc, cx + halfW + arrowSize * 0.9 + 4, glucoseY, arrowSize, dirIdx, glucoseColor);
                if (dirIdx.abs() >= 2) {
                    drawTrendArrow(dc, cx + halfW + arrowSize * 2.1 + 6, glucoseY, arrowSize * 0.8, dirIdx, glucoseColor);
                }
            }
        }
        cursorY = glucoseY + dc.getFontHeight(glucoseFont) * 0.52;

        // Sub-line: delta, age, unit.
        var parts = [];
        if (hasData && SugarConfig.getBool("ShowDelta", true) && state["delta"] instanceof Number) {
            parts.add(fmtDelta(state["delta"].toNumber(), mmol));
        }
        if (hasData && SugarConfig.getBool("ShowAge", true)) {
            parts.add(fmtAge(ageSec));
        }
        parts.add(mmol ? "mmol/L" : "mg/dL");
        centered(dc, cx, cursorY + 6, Graphics.FONT_SMALL, joinStrings(parts, "  "), stale ? Graphics.COLOR_RED : Graphics.COLOR_LT_GRAY);
        cursorY = cursorY + dc.getFontHeight(Graphics.FONT_SMALL) + 12;

        var errText = stale ? errorText() : "";
        if (errText.length() > 0) {
            centered(dc, cx, cursorY + 4, Graphics.FONT_TINY, errText, Graphics.COLOR_RED);
            cursorY = cursorY + dc.getFontHeight(Graphics.FONT_TINY) + 8;
        }

        if (SugarConfig.getBool("ShowGraph", true) && (state["hist"] instanceof Array)) {
            cursorY = drawGraph(dc, state, nowSec, cursorY + 4, h * 0.78);
        }

        if (SugarConfig.getBool("ShowLoop", true)) {
            var loopStr = loopLine(state);
            if (loopStr.length() > 0) {
                centered(dc, cx, h * 0.815, Graphics.FONT_TINY, loopStr, Graphics.COLOR_LT_GRAY);
            }
        }

        drawFields(dc, w, h, cx);
    }

    private function drawTime(dc as Dc, cx, cy, font, settings, color) as Void {
        var now = Gregorian.info(Time.now(), Gregorian.FORMAT_SHORT);
        var hours = now.hour;
        var suffix = "";
        if (!settings.is24Hour) {
            suffix = (hours >= 12) ? " PM" : " AM";
            hours = hours % 12;
            if (hours == 0) {
                hours = 12;
            }
        }
        var text = hours.format("%d") + ":" + now.min.format("%02d") + suffix;
        centered(dc, cx, cy, font, text, color);
    }

    private function drawGraph(dc as Dc, state as Dictionary, nowSec as Number, topY, bottomY) as Number {
        var w = dc.getWidth();
        var hist = state["hist"] as Array;
        var windowSec = SugarConfig.graphHours() * 3600;
        var fromT = nowSec - windowSec;
        var pts = [];
        var minV = null;
        var maxV = null;
        for (var i = 0; i < hist.size(); i++) {
            var p = hist[i] as Array;
            var pt = p[0].toNumber();
            if (pt < fromT) {
                continue;
            }
            var pv = p[1].toNumber();
            pts.add(p);
            minV = (minV == null || pv < minV) ? pv : minV;
            maxV = (maxV == null || pv > maxV) ? pv : maxV;
        }
        var gh = bottomY - topY;
        if (pts.size() < 2 || gh <= 4) {
            return bottomY;
        }
        var lo = SugarConfig.lowMgdl();
        var hi = SugarConfig.highMgdl();
        if (minV > lo) { minV = lo; }
        if (maxV < hi) { maxV = hi; }
        var pad = (maxV - minV) * 0.15 + 5;
        minV = (minV - pad).toNumber();
        maxV = (maxV + pad).toNumber();
        var gx0 = w * 0.15;
        var gx1 = w * 0.85;
        var gapMax = windowSec / 20;
        if (gapMax < 120) { gapMax = 120; }

        dashedLine(dc, gx0, yFor(lo, minV, maxV, topY, bottomY), gx1, 0x006400);
        dashedLine(dc, gx0, yFor(hi, minV, maxV, topY, bottomY), gx1, 0x006400);

        var latestColor = rangeColor(state["sgv"].toNumber());
        var colorize = SugarConfig.getBool("ColorizeBg", true);
        dc.setPenWidth(2);
        for (var i = 1; i < pts.size(); i++) {
            var p0 = pts[i - 1] as Array;
            var p1 = pts[i] as Array;
            if (p1[0].toNumber() - p0[0].toNumber() > gapMax) {
                continue;
            }
            var segColor = colorize ? rangeColor(p1[1].toNumber()) : latestColor;
            dc.setColor(segColor, Graphics.COLOR_BLACK);
            dc.drawLine(xFor(p0[0].toNumber(), fromT, windowSec, gx0, gx1), yFor(p0[1].toNumber(), minV, maxV, topY, bottomY),
                        xFor(p1[0].toNumber(), fromT, windowSec, gx0, gx1), yFor(p1[1].toNumber(), minV, maxV, topY, bottomY));
        }
        dc.setPenWidth(1);
        var last = pts[pts.size() - 1] as Array;
        dc.setColor(latestColor, Graphics.COLOR_BLACK);
        dc.fillCircle(xFor(last[0].toNumber(), fromT, windowSec, gx0, gx1), yFor(last[1].toNumber(), minV, maxV, topY, bottomY), 3);
        return bottomY;
    }

    private function xFor(t, fromT, windowSec, gx0, gx1) as Number {
        return Math.round(gx0 + (t - fromT).toFloat() / windowSec * (gx1 - gx0)).toNumber();
    }

    private function yFor(v, minV, maxV, topY, bottomY) as Number {
        if (maxV == minV) {
            return Math.round((topY + bottomY) / 2).toNumber();
        }
        return Math.round(bottomY - (v - minV).toFloat() / (maxV - minV) * (bottomY - topY)).toNumber();
    }

    private function dashedLine(dc as Dc, x0, y, x1, color) as Void {
        dc.setColor(color, Graphics.COLOR_BLACK);
        dc.setPenWidth(1);
        var xi = x0.toNumber();
        var yi = Math.round(y).toNumber();
        var xe = x1.toNumber();
        while (xi + 5 <= xe) {
            dc.drawLine(xi, yi, xi + 5, yi);
            xi = xi + 9;
        }
    }

    // Filled trend arrow. dirIdx -3..3 (Nightscout), y grows downward.
    private function drawTrendArrow(dc as Dc, cx, cy, size, dirIdx, color) as Void {
        var deg = 0.0;
        if (dirIdx == 1) { deg = -40.0; }
        else if (dirIdx == 2) { deg = -70.0; }
        else if (dirIdx == 3) { deg = -90.0; }
        else if (dirIdx == -1) { deg = 40.0; }
        else if (dirIdx == -2) { deg = 70.0; }
        else if (dirIdx == -3) { deg = 90.0; }
        var rad = deg * Math.PI / 180.0;
        var ux = Math.cos(rad);
        var uy = Math.sin(rad);
        var tipX = cx + ux * size;
        var tipY = cy + uy * size;
        var baseX = cx - ux * size * 0.55;
        var baseY = cy - uy * size * 0.55;
        var perpX = -uy * size * 0.45;
        var perpY = ux * size * 0.45;
        dc.setColor(color, Graphics.COLOR_BLACK);
        dc.fillPolygon([
            [Math.round(tipX).toNumber(), Math.round(tipY).toNumber()],
            [Math.round(baseX + perpX).toNumber(), Math.round(baseY + perpY).toNumber()],
            [Math.round(baseX).toNumber(), Math.round(baseY).toNumber()],
            [Math.round(baseX - perpX).toNumber(), Math.round(baseY - perpY).toNumber()]
        ]);
    }

    private function drawFields(dc as Dc, w as Number, h as Number, cx as Number) as Void {
        var fields = [];
        if (SugarConfig.getBool("ShowSteps", true)) {
            fields.add(["STEPS", stepsText()]);
        }
        if (SugarConfig.getBool("ShowFloors", false)) {
            fields.add(["FLOORS", floorsText()]);
        }
        if (SugarConfig.getBool("ShowHeartRate", true)) {
            fields.add(["HR", heartRateText()]);
        }
        if (SugarConfig.getBool("ShowBattery", true)) {
            fields.add(["BATT", System.getSystemStats().battery.format("%d") + "%"]);
        }
        if (SugarConfig.getBool("ShowNotifications", true)) {
            var ds = System.getDeviceSettings();
            var n = (ds has :notificationCount) ? ds.notificationCount : 0;
            var a = (ds has :alarmCount) ? ds.alarmCount : 0;
            if (a > 0) {
                fields.add(["NOTIF", n.format("%d") + "/" + a.format("%d")]);
            } else {
                fields.add(["NOTIF", n.format("%d")]);
            }
        }
        if (fields.size() == 0) {
            return;
        }
        var labelY = h * 0.865;
        var valueY = h * 0.925;
        var x0 = w * 0.18;
        var x1 = w * 0.82;
        var slot = (x1 - x0) / fields.size();
        for (var i = 0; i < fields.size(); i++) {
            var fx = x0 + slot * (i + 0.5);
            var f = fields[i] as Array;
            centered(dc, fx, labelY, Graphics.FONT_TINY, f[0] as String, Graphics.COLOR_DK_GRAY);
            centered(dc, fx, valueY, Graphics.FONT_SMALL, f[1] as String, Graphics.COLOR_WHITE);
        }
        if (SugarConfig.getBool("ShowSteps", true)) {
            var info = ActivityMonitor.getInfo();
            var steps = info.steps;
            var goal = info.stepGoal;
            if (steps != null && goal != null && goal > 0) {
                var frac = steps.toFloat() / goal;
                if (frac > 1) { frac = 1; }
                var barW = Math.round(w * 0.44).toNumber();
                var barY = Math.round(h * 0.965).toNumber();
                dc.setColor(Graphics.COLOR_DK_GRAY, Graphics.COLOR_BLACK);
                dc.fillRectangle(cx - barW / 2, barY, barW, 3);
                dc.setColor(Graphics.COLOR_GREEN, Graphics.COLOR_BLACK);
                dc.fillRectangle(cx - barW / 2, barY, barW * frac, 3);
            }
        }
    }

    // ---- value helpers ----------------------------------------------------------

    private function trendIndex(state as Dictionary, mgdl as Number) as Number {
        var d = state["dirIdx"];
        if (d instanceof Number && d >= -3 && d <= 3) {
            return d;
        }
        var delta = state["delta"];
        if (delta instanceof Number) {
            return SugarModel.directionFromRate(delta.toFloat() / 5.0);
        }
        var rate = state["rate"];
        if (rate instanceof Number || rate instanceof Float) {
            return SugarModel.directionFromRate(rate.toFloat());
        }
        return 99;
    }

    private function displayMmol(state as Dictionary) as Boolean {
        var mode = SugarConfig.unitsMode();
        if (mode == SugarConfig.UNITS_MMOL) { return true; }
        if (mode == SugarConfig.UNITS_MGDL) { return false; }
        var hint = state["dispMmol"];
        return (hint instanceof Boolean) ? hint : false;
    }

    private function fmtValue(mgdl as Number, mmol as Boolean) as String {
        if (mmol) {
            return "%.1f".format([mgdl.toFloat() / SugarConfig.MMOL]);
        }
        return mgdl.toString();
    }

    private function fmtDelta(deltaMgdl as Number, mmol as Boolean) as String {
        var sign = (deltaMgdl >= 0) ? "+" : "-";
        var a = deltaMgdl.abs();
        if (mmol) {
            return sign + "%.1f".format([a.toFloat() / SugarConfig.MMOL]);
        }
        return sign + a.toString();
    }

    private function fmtAge(ageSec as Number) as String {
        if (ageSec < 60) {
            return "now";
        }
        var mins = ageSec / 60;
        if (mins < 60) {
            return mins.toString() + "m";
        }
        return (mins / 60) + "h";
    }

    private function rangeColor(mgdl as Number) as Number {
        if (mgdl < SugarConfig.lowMgdl()) {
            return Graphics.COLOR_RED;
        }
        if (mgdl <= SugarConfig.highMgdl()) {
            return Graphics.COLOR_GREEN;
        }
        if (mgdl <= 250) {
            return 0xFFAA00;
        }
        return Graphics.COLOR_ORANGE;
    }

    private function loopLine(state as Dictionary) as String {
        var parts = [];
        if (state["iob"] != null) {
            parts.add("IOB " + state["iob"].toFloat().format("%.1f"));
        }
        if (state["cob"] != null) {
            parts.add("COB " + state["cob"].toFloat().format("%.0f") + "g");
        }
        if (state["tbr"] != null) {
            parts.add("TBR " + state["tbr"].toFloat().format("%.2f"));
        }
        return joinStrings(parts, " | ");
    }

    private function errorText() as String {
        var err = Application.Storage.getValue(SugarConfig.ERROR_KEY);
        if (!(err instanceof Array) || err.size() == 0) {
            return "";
        }
        var kind = err[0].toNumber();
        if (kind == SugarConfig.ERR_NO_URL) { return "Set Nightscout URL"; }
        if (kind == SugarConfig.ERR_NO_READINGS) { return "No readings"; }
        if (kind == SugarConfig.ERR_PHONE) { return "Phone not connected"; }
        if (kind == SugarConfig.ERR_TIMEOUT) { return "Timed out"; }
        if (kind == SugarConfig.ERR_TOO_LARGE) { return "Data too large"; }
        if (kind == SugarConfig.ERR_TOKEN) { return "Token refused"; }
        if (kind == SugarConfig.ERR_NOT_FOUND) { return "Check source settings"; }
        return "Error " + err[1].toNumber().toString();
    }

    private function stepsText() as String {
        var steps = ActivityMonitor.getInfo().steps;
        if (steps == null) {
            return "--";
        }
        return grouped(steps);
    }

    private function floorsText() as String {
        var info = ActivityMonitor.getInfo();
        var floors = (info has :floorsClimbed) ? info.floorsClimbed : null;
        return (floors == null) ? "--" : floors.toString();
    }

    private function heartRateText() as String {
        var info = Activity.getActivityInfo();
        if (info != null && info.currentHeartRate != null) {
            return info.currentHeartRate.toString();
        }
        var sample = ActivityMonitor.getHeartRateHistory(1, true).next();
        var hr = (sample != null) ? sample.heartRate : null;
        if (hr != null && hr != ActivityMonitor.INVALID_HR_SAMPLE) {
            return hr.toString();
        }
        return "--";
    }

    private function grouped(n as Number) as String {
        var s = n.abs().toString();
        var out = "";
        var count = 0;
        for (var i = s.length() - 1; i >= 0; i--) {
            out = s.substring(i, i + 1) + out;
            count = count + 1;
            if (count % 3 == 0 && i > 0) {
                out = "," + out;
            }
        }
        return (n < 0 ? "-" : "") + out;
    }

    private function joinStrings(parts as Array, sep as String) as String {
        var out = "";
        for (var i = 0; i < parts.size(); i++) {
            if (i > 0) {
                out = out + sep;
            }
            out = out + parts[i];
        }
        return out;
    }

    private function centered(dc as Dc, x, y, font, text as String, color) as Void {
        dc.setColor(color, Graphics.COLOR_BLACK);
        dc.drawText(Math.round(x).toNumber(), Math.round(y).toNumber(), font, text, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }
}
