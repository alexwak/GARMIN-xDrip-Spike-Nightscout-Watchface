import Toybox.Application;
import Toybox.Lang;
import Toybox.Math;
import Toybox.Time;

// Stored reading state and the pure helpers shared by the face, the polling
// service and the JugglucoNG push receiver. Interior glucose is always mg/dL;
// each point is [epochSeconds, mgdl], the history is oldest first.
//
// State dictionary keys:
//   "t" epoch s of latest reading, "sgv" mg/dL, "delta" mg/dL over ~5 min,
//   "rate" mg/dL per minute, "dirIdx" -3..3, "hist" points, "cad" seconds,
//   "src" DataSource value, "dispMmol" source display unit is mmol/L,
//   "iob"/"cob"/"tbr" Float or null, "alarm" int, "recv" receipt epoch s.
(:background)
module SugarModel {
    function nowSec() as Number {
        return Time.now().value().toNumber();
    }

    function loadState() as Dictionary {
        var s = Application.Storage.getValue(SugarConfig.STORAGE_KEY);
        return (s instanceof Dictionary) ? s : {};
    }

    function saveState(state as Dictionary) as Void {
        Application.Storage.setValue(SugarConfig.STORAGE_KEY, state);
    }

    function clearError() as Void {
        Application.Storage.deleteValue(SugarConfig.ERROR_KEY);
    }

    function loadJug() as Dictionary {
        var j = Application.Storage.getValue(SugarConfig.JUG_KEY);
        return (j instanceof Dictionary) ? j : {};
    }

    function saveJug(jug as Dictionary) as Void {
        Application.Storage.setValue(SugarConfig.JUG_KEY, jug);
    }

    // Merge [t, mgdl] points into a history array, newest wins per timestamp,
    // sorted oldest first, pruned to the retention window and point cap.
    function mergePoints(hist as Array, points as Array, now as Number) as Array {
        var merged = hist;
        for (var i = 0; i < points.size(); i++) {
            var p = points[i];
            if (!(p instanceof Array) || p.size() < 2 || p[0] == null || p[1] == null) {
                continue;
            }
            var t = p[0].toNumber();
            var v = p[1].toNumber();
            var replaced = false;
            for (var k = 0; k < merged.size(); k++) {
                if ((merged[k] as Array)[0].toNumber() == t) {
                    merged[k] = [t, v];
                    replaced = true;
                    break;
                }
            }
            if (!replaced) {
                merged.add([t, v]);
            }
        }
        // Insertion sort by timestamp (a few hundred points at most).
        for (var a = 1; a < merged.size(); a++) {
            var cur = merged[a];
            var b = a - 1;
            while (b >= 0 && (merged[b] as Array)[0].toNumber() > (cur as Array)[0].toNumber()) {
                merged[b + 1] = merged[b];
                b--;
            }
            merged[b + 1] = cur;
        }
        var cutoff = now - SugarConfig.HIST_KEEP_SECONDS;
        var out = [];
        for (var i = 0; i < merged.size(); i++) {
            if ((merged[i] as Array)[0].toNumber() >= cutoff) {
                out.add(merged[i]);
            }
        }
        while (out.size() > SugarConfig.HIST_MAX_POINTS) {
            out = out.slice(1, out.size());
        }
        return out;
    }

    // Value of the point nearest to targetSec within toleranceSec, or null.
    function valueNear(hist as Array, targetSec as Number, toleranceSec as Number) as Number? {
        var best = null;
        var bestDiff = toleranceSec + 1;
        for (var i = 0; i < hist.size(); i++) {
            var p = hist[i] as Array;
            var diff = (p[0].toNumber() - targetSec).abs();
            if (diff < bestDiff) {
                bestDiff = diff;
                best = p[1].toNumber();
            }
        }
        return best;
    }

    // Change over roughly 5 minutes ending at the latest point, in mg/dL.
    function deltaOverFive(hist as Array, cadenceSec as Number) as Number? {
        if (hist.size() == 0) {
            return null;
        }
        var last = hist[hist.size() - 1] as Array;
        var tol = cadenceSec;
        if (tol < 90) { tol = 90; }
        if (tol > 180) { tol = 180; }
        var prev = valueNear(hist, last[0].toNumber() - 300, tol);
        return (prev == null) ? null : last[1].toNumber() - prev;
    }

    // Nightscout-style trend index from a rate in mg/dL per minute.
    function directionFromRate(rateMgdlMin as Float) as Number {
        if (rateMgdlMin <= -3) { return -3; }
        if (rateMgdlMin <= -2) { return -2; }
        if (rateMgdlMin <= -1) { return -1; }
        if (rateMgdlMin < 1) { return 0; }
        if (rateMgdlMin < 2) { return 1; }
        if (rateMgdlMin < 3) { return 2; }
        return 3;
    }

    // Nightscout direction name to trend index; 99 when unknown.
    function directionIndex(name as String) as Number {
        if (name.equals("DoubleDown")) { return -3; }
        if (name.equals("SingleDown")) { return -2; }
        if (name.equals("FortyFiveDown")) { return -1; }
        if (name.equals("Flat")) { return 0; }
        if (name.equals("FortyFiveUp")) { return 1; }
        if (name.equals("SingleUp")) { return 2; }
        if (name.equals("DoubleUp")) { return 3; }
        return 99;
    }

    // Median gap between consecutive points of an oldest-first array.
    function medianCadence(hist as Array) as Number? {
        if (hist.size() < 2) {
            return null;
        }
        var gaps = [];
        for (var i = 1; i < hist.size(); i++) {
            var g = (hist[i] as Array)[0].toNumber() - (hist[i - 1] as Array)[0].toNumber();
            if (g > 0) {
                gaps.add(g);
            }
        }
        if (gaps.size() == 0) {
            return null;
        }
        gaps.sort();
        return gaps[gaps.size() / 2];
    }

    function roundMgdl(v as Float) as Number {
        return Math.round(v).toNumber();
    }
}
