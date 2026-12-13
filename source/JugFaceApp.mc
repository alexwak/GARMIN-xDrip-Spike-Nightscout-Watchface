import Toybox.Application;
import Toybox.Background;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.Time;
import Toybox.WatchUi;

// App entry point. The background service polls at most every 5 minutes;
// for 5-minute feeds each run is aligned to just after the next reading
// (plus the DelaySec setting). For JugglucoNG push the live value comes from
// phone messages (see JugPush) and this polling is only a fallback/backfill.
// With StrictFiveMin enabled the alignment is skipped and runs simply repeat
// every 5 minutes as fast as Connect IQ allows.
(:background)
class JugFaceApp extends Application.AppBase {
    function initialize() {
        AppBase.initialize();
    }

    function onStart(state as Dictionary?) as Void {
        registerPhoneMessages();
        if (SugarConfig.source() == SugarConfig.SRC_JUG_PUSH) {
            JugPush.sendStart();
        }
    }

    function onStop(state as Dictionary?) as Void {
    }

    function getInitialView() {
        scheduleFetch(storedReadingTime());
        return [new FaceView()];
    }

    function getServiceDelegate() {
        return [new SugarServiceDelegate()];
    }

    // Called in the foreground with whatever the background service passed to
    // Background.exit().
    function onBackgroundData(data) as Void {
        var readingTime = null;
        if (data instanceof Dictionary) {
            var err = data["err"];
            if (err == null && data["t"] != null) {
                mergePollResult(data);
                readingTime = data["t"];
            } else if (err != null) {
                var state = SugarModel.loadState();
                var t = state["t"];
                // Keep an error only when we have nothing fresh to show; a
                // JugglucoNG push feed may simply have its web server off.
                if (!(t instanceof Number) || SugarModel.nowSec() - t > 600) {
                    Application.Storage.setValue(SugarConfig.ERROR_KEY, err);
                }
            }
        }
        scheduleFetch(readingTime);
        WatchUi.requestUpdate();
    }

    function mergePollResult(data as Dictionary) as Void {
        var now = SugarModel.nowSec();
        var state = SugarModel.loadState();
        var hist = (state["hist"] instanceof Array) ? state["hist"] as Array : [];
        var fresh = data["histNew"];
        if (fresh instanceof Array && fresh.size() > 0) {
            hist = SugarModel.mergePoints(hist, fresh, now);
        }
        state["hist"] = hist;
        var t = data["t"].toNumber();
        var stateT = (state["t"] instanceof Number) ? state["t"] : 0;
        // A push reading received after this poll started wins over the poll.
        if (t >= stateT) {
            state["t"] = t;
            state["sgv"] = data["sgv"].toNumber();
            state["src"] = data["src"];
            if (data["dispMmol"] instanceof Boolean) {
                state["dispMmol"] = data["dispMmol"];
            }
            if (data["dirIdx"] != null) {
                state["dirIdx"] = data["dirIdx"];
            }
            if (data["delta"] instanceof Number) {
                state["delta"] = data["delta"];
            } else {
                var cad0 = data["cad"];
                var d = SugarModel.deltaOverFive(hist, (cad0 instanceof Number) ? cad0 : 300);
                if (d != null) {
                    state["delta"] = d;
                }
            }
        }
        if (data["cad"] instanceof Number) {
            state["cad"] = data["cad"];
        }
        // Loop fields overwrite only when the source provided them.
        if (data["iob"] != null) { state["iob"] = data["iob"]; }
        if (data["cob"] != null) { state["cob"] = data["cob"]; }
        if (data["tbr"] != null) { state["tbr"] = data["tbr"]; }
        state["recv"] = now;
        SugarModel.saveState(state);
        SugarModel.clearError();
    }

    function onSettingsChanged() as Void {
        SugarModel.clearError();
        scheduleFetch(storedReadingTime());
        if (SugarConfig.source() == SugarConfig.SRC_JUG_PUSH) {
            JugPush.sendStart();
        }
        WatchUi.requestUpdate();
    }

    // ---- background scheduling -------------------------------------------------

    function scheduleFetch(readingTime) as Void {
        if (!(Toybox has :Background)) {
            return;
        }
        if (!(readingTime instanceof Number) || SugarConfig.strictFiveMin()) {
            Background.registerForTemporalEvent(new Time.Duration(300));
            return;
        }
        var cad = storedCadence();
        var next = earliestRun();
        if (cad >= 240) {
            var aligned = readingTime + cad + SugarConfig.delaySec();
            while (aligned + 60 < next) {
                aligned = aligned + cad;
            }
            if (aligned > next) {
                next = aligned;
            }
        }
        Background.registerForTemporalEvent(new Time.Moment(next));
    }

    // A run that never reports back would leave nothing scheduled; the face
    // calls this once a minute to restart the chain.
    function ensureScheduled() as Void {
        if (!(Toybox has :Background)) {
            return;
        }
        var registered = Background.getTemporalEventRegisteredTime();
        if (registered instanceof Time.Moment && registered.value() > Time.now().value() - 60) {
            return;
        }
        scheduleFetch(storedReadingTime());
    }

    // On wrist raise / wake: if the reading is older than the 5-minute slot,
    // bring the next run to the earliest allowed time.
    function fetchIfStale() as Void {
        if (!(Toybox has :Background)) {
            return;
        }
        var t = storedReadingTime();
        var now = SugarModel.nowSec();
        if (t instanceof Number && now - t <= 300) {
            return;
        }
        var next = earliestRun();
        var registered = Background.getTemporalEventRegisteredTime();
        if (registered instanceof Time.Moment && registered.value() >= now && registered.value() <= next) {
            return;
        }
        Background.registerForTemporalEvent(new Time.Moment(next));
    }

    // Connect IQ rejects a time less than 5 minutes after the last run.
    private function earliestRun() as Number {
        var earliest = Time.now().value().toNumber() + 5;
        var last = Background.getLastTemporalEventTime();
        if (last != null) {
            var minNext = last.value().toNumber() + 301;
            if (minNext > earliest) {
                earliest = minNext;
            }
        }
        return earliest;
    }

    private function storedCadence() as Number {
        var s = SugarModel.loadState();
        var cad = s["cad"];
        return (cad instanceof Number && cad > 0) ? cad : 300;
    }

    private function storedReadingTime() {
        var s = SugarModel.loadState();
        return s["t"];
    }

    // ---- JugglucoNG push messages ----------------------------------------------

    private function registerPhoneMessages() as Void {
        if (Communications has :registerForPhoneAppMessages) {
            Communications.registerForPhoneAppMessages(method(:onPhoneMessage));
        } else if (Communications has :setMailboxListener) {
            Communications.setMailboxListener(method(:onMailbox));
        }
    }

    function onPhoneMessage(msg) as Void {
        JugPush.handle(msg.data);
    }

    function onMailbox(iter) as Void {
        var m = iter.next();
        while (m != null) {
            JugPush.handle(m.data);
            m = iter.next();
        }
    }
}
