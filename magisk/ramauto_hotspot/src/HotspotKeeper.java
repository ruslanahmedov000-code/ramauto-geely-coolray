package ru.ramauto;

import java.io.BufferedReader;
import java.io.File;
import java.io.FileReader;
import java.io.FileWriter;
import java.lang.reflect.Method;
import java.text.SimpleDateFormat;
import java.util.Date;

/**
 * Turns on the head unit's Wi-Fi hotspot (saved config: name, password, 5 GHz)
 * after boot and after the car wakes from sleep, so RamAuto can start wireless
 * CarPlay without the driver opening the hotspot settings.
 *
 * Run as root: CLASSPATH=hotspot.dex app_process /system/bin ru.ramauto.HotspotKeeper <modeFile> <log> [once]
 * mode file: "always" (default) | "no_wifi" (skip while the unit is on a Wi-Fi network) | "off"
 * It never turns the hotspot off.
 */
public final class HotspotKeeper {
    // WifiManager.WIFI_AP_STATE_*
    static final int AP_DISABLING = 10, AP_DISABLED = 11, AP_ENABLING = 12, AP_ENABLED = 13, AP_FAILED = 14;
    static final long PERIOD_MS = 5000;
    static final long WAKE_GAP_MS = 30000;   // clock jumped this much between checks -> unit was asleep
    static final long ENABLE_TIMEOUT_MS = 30000;

    static String modePath = "/data/adb/ramauto_hotspot/mode";
    static String logPath = "/data/adb/ramauto_hotspot/hotspot.log";

    /** Wi-Fi service access, abstracted so the logic can be tested off-device. */
    interface Wifi {
        int apState() throws Throwable;
        boolean startAp() throws Throwable;
        boolean stationConnected();
    }

    static final class RealWifi implements Wifi {
        private final Object svc;
        RealWifi() throws Throwable {
            Class<?> sm = Class.forName("android.os.ServiceManager");
            Class<?> ibinder = Class.forName("android.os.IBinder");
            Object binder = sm.getMethod("getService", String.class).invoke(null, "wifi");
            if (binder == null) throw new IllegalStateException("wifi service not available yet");
            Class<?> stub = Class.forName("android.net.wifi.IWifiManager$Stub");
            svc = stub.getMethod("asInterface", ibinder).invoke(null, binder);
        }
        public int apState() throws Throwable {
            return ((Integer) svc.getClass().getMethod("getWifiApEnabledState").invoke(svc)).intValue();
        }
        public boolean startAp() throws Throwable {
            Class<?> cfg = Class.forName("android.net.wifi.WifiConfiguration");
            Method m = svc.getClass().getMethod("startSoftAp", cfg);
            Object r = m.invoke(svc, new Object[] { null }); // null = use the saved hotspot settings
            return r instanceof Boolean ? ((Boolean) r).booleanValue() : true;
        }
        public boolean stationConnected() {
            try {
                for (Method m : svc.getClass().getMethods()) {
                    if (!m.getName().equals("getConnectionInfo")) continue;
                    Object info = m.getParameterTypes().length == 1
                            ? m.invoke(svc, "com.android.shell") : m.invoke(svc);
                    if (info == null) return false;
                    int netId = ((Integer) info.getClass().getMethod("getNetworkId").invoke(info)).intValue();
                    return netId != -1;
                }
            } catch (Throwable ignored) { }
            return false;
        }
    }

    static String readMode(String path) {
        BufferedReader r = null;
        try {
            File f = new File(path);
            if (!f.exists()) return "always";
            r = new BufferedReader(new FileReader(f));
            String line = r.readLine();
            if (line == null) return "always";
            line = line.trim().toLowerCase();
            if (line.equals("off") || line.equals("no_wifi") || line.equals("always")) return line;
            return "always";
        } catch (Throwable t) {
            return "always";
        } finally {
            if (r != null) try { r.close(); } catch (Throwable ignored) { }
        }
    }

    static synchronized void log(String msg) {
        try {
            File f = new File(logPath);
            if (f.length() > 64 * 1024) f.delete();
            FileWriter w = new FileWriter(f, true);
            w.write(new SimpleDateFormat("yyyy-MM-dd HH:mm:ss").format(new Date()) + " " + msg + "\n");
            w.close();
        } catch (Throwable ignored) { }
    }

    interface Sleeper { void sleep(long ms) throws InterruptedException; }

    /**
     * Makes sure the hotspot is on (once). Returns true if it is on afterwards.
     * reason is only for the log.
     */
    static boolean ensureOn(Wifi wifi, String mode, String reason, Sleeper sleeper) {
        if (mode.equals("off")) { log(reason + ": mode off, not starting"); return false; }
        int st;
        try { st = wifi.apState(); } catch (Throwable t) { log(reason + ": cannot read hotspot state: " + t); return false; }
        if (st == AP_ENABLED) { log(reason + ": hotspot already on"); return true; }
        if (mode.equals("no_wifi") && wifi.stationConnected()) {
            log(reason + ": unit is on a Wi-Fi network (mode no_wifi), not starting");
            return false;
        }
        if (st != AP_ENABLING) {
            try {
                boolean ok = wifi.startAp();
                log(reason + ": start hotspot requested (state " + st + ") -> " + ok);
                if (!ok) return false;
            } catch (Throwable t) {
                Throwable c = t.getCause() != null ? t.getCause() : t;
                log(reason + ": start failed: " + c);
                return false;
            }
        }
        long waited = 0;
        while (waited < ENABLE_TIMEOUT_MS) {
            try { sleeper.sleep(1000); } catch (InterruptedException e) { return false; }
            waited += 1000;
            try {
                st = wifi.apState();
                if (st == AP_ENABLED) { log(reason + ": hotspot ON after " + (waited / 1000) + " s"); return true; }
                if (st == AP_FAILED) { log(reason + ": hotspot failed to start (state 14)"); return false; }
            } catch (Throwable ignored) { }
        }
        log(reason + ": hotspot did not come up within " + (ENABLE_TIMEOUT_MS / 1000) + " s");
        return false;
    }

    /** Wi-Fi service with retries (it may not be registered yet right after boot). */
    static Wifi connect(Sleeper sleeper) throws InterruptedException {
        for (int i = 0; i < 60; i++) {
            try { return new RealWifi(); } catch (Throwable t) {
                if (i == 0 || i == 59) log("wifi service not ready: " + t);
            }
            sleeper.sleep(2000);
        }
        return null;
    }

    /** Time spent in deep sleep since boot (elapsedRealtime - uptimeMillis); -1 if unavailable. */
    static long sleptMs() {
        try {
            Class<?> sc = Class.forName("android.os.SystemClock");
            long el = ((Long) sc.getMethod("elapsedRealtime").invoke(null)).longValue();
            long up = ((Long) sc.getMethod("uptimeMillis").invoke(null)).longValue();
            return el - up;
        } catch (Throwable t) {
            return -1;
        }
    }

    public static void main(String[] args) throws InterruptedException {
        if (args.length > 0) modePath = args[0];
        if (args.length > 1) logPath = args[1];
        boolean once = args.length > 2 && args[2].equals("once");
        Sleeper sleeper = new Sleeper() { public void sleep(long ms) throws InterruptedException { Thread.sleep(ms); } };

        Wifi wifi = connect(sleeper);
        if (wifi == null) { log("giving up: wifi service unavailable"); return; }
        ensureOn(wifi, readMode(modePath), once ? "manual" : "boot", sleeper);
        if (once) return;

        // Wake detection: deep-sleep time grows only while the unit is suspended
        // (car off). Falls back to wall-clock jumps if SystemClock is unavailable.
        long lastSlept = sleptMs();
        long lastWall = System.currentTimeMillis();
        log("watching for wake-ups (sleep counter " + (lastSlept >= 0 ? "ok" : "unavailable, using clock") + ")");
        while (true) {
            Thread.sleep(PERIOD_MS);
            long slept = sleptMs();
            long wall = System.currentTimeMillis();
            long gap = slept >= 0 && lastSlept >= 0 ? slept - lastSlept : (wall - lastWall) - PERIOD_MS;
            if (gap > WAKE_GAP_MS) {
                ensureOn(wifi, readMode(modePath), "wake (slept " + (gap / 1000) + " s)", sleeper);
                slept = sleptMs();
                wall = System.currentTimeMillis();
            }
            lastSlept = slept;
            lastWall = wall;
        }
    }
}
